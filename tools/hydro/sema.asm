// tools/hydro/sema.asm — Semantic analysis, layout=c struct sizing, type & definite-init checker
// Pure portable Sapphire assembly (do portable, frame, contract; never uses abi.s5).

SCOPE_CLOSED = defs.SCOPE_CLOSED
STATE_TYPES = defs.State.types
TYPE_PAGE_SHIFT = defs.TYPE_PAGE_SHIFT
TYPE_PAGE_MASK = defs.TYPE_PAGE_MASK
TYPEDESC_SIZE = defs.TypeDesc.SIZE
TYPEDESC_KIND = defs.TypeDesc.kind
TY_VEC = defs.TY_VEC
TY_ID_F32 = defs.TY_ID_F32
TY_ID_F32X2 = defs.TY_ID_F32X2
TY_ID_I32 = defs.TY_ID_I32
TY_ID_I32X2 = defs.TY_ID_I32X2
TY_ID_U32 = defs.TY_ID_U32
TY_ID_U32X2 = defs.TY_ID_U32X2
TY_ID_U8 = defs.TY_ID_U8
TY_ID_U8X16 = defs.TY_ID_U8X16
TY_ID_U8X32 = defs.TY_ID_U8X32
TY_UINT = defs.TY_UINT
TY_INT = defs.TY_INT
TY_FLOAT = defs.TY_FLOAT
TY_PTR = defs.TY_PTR
TY_CONST_PTR = defs.TY_CONST_PTR
TY_STRUCT = defs.TY_STRUCT
TY_ARRAY = defs.TY_ARRAY
TY_VOID = defs.TY_VOID
TY_ERROR = defs.TY_ERROR
STATE_SYM_HT_CAP = defs.State.sym_ht_cap
SYM_HT_BUCKETS = defs.SYM_HT_BUCKETS

// ---- Contracts ----

contract type_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract set_prim_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract set_vec_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract is_vec_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) != 0 && old(mem32[mem64[mem64[state + STATE_TYPES] + ((abi.arg0 >> TYPE_PAGE_SHIFT) << 3)] + (abi.arg0 & TYPE_PAGE_MASK) * TYPEDESC_SIZE + TYPEDESC_KIND]) == TY_VEC, 1, 0)
end

contract vec_type_for
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
	ensures   (old(abi.arg1) >=u 2 && old(abi.arg1) <=u 4) ==> (abi.ret0 == if(old(abi.arg0) == TY_ID_F32, TY_ID_F32X2 + old(abi.arg1) - 2, if(old(abi.arg0) == TY_ID_I32, TY_ID_I32X2 + old(abi.arg1) - 2, if(old(abi.arg0) == TY_ID_U32, TY_ID_U32X2 + old(abi.arg1) - 2, 0))))
	ensures   (old(abi.arg1) <u 2 || old(abi.arg1) >u 4) ==> (abi.ret0 == if(old(abi.arg0) == TY_ID_U8 && old(abi.arg1) == 16, TY_ID_U8X16, if(old(abi.arg0) == TY_ID_U8 && old(abi.arg1) == 32, TY_ID_U8X32, 0)))
end

contract is_int_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   (old(abi.arg0) != 0) ==> (abi.t1 == old(mem32[mem64[mem64[state + STATE_TYPES] + ((abi.arg0 >> TYPE_PAGE_SHIFT) << 3)] + (abi.arg0 & TYPE_PAGE_MASK) * TYPEDESC_SIZE + TYPEDESC_KIND]))
	ensures   abi.ret0 == if(old(abi.arg0) != 0 && (abi.t1 == TY_UINT || abi.t1 == TY_INT), 1, 0)
end

contract is_float_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   abi.ret0 == if(old(abi.arg0) != 0 && old(mem32[mem64[mem64[state + STATE_TYPES] + ((abi.arg0 >> TYPE_PAGE_SHIFT) << 3)] + (abi.arg0 & TYPE_PAGE_MASK) * TYPEDESC_SIZE + TYPEDESC_KIND]) == TY_FLOAT, 1, 0)
end

contract mark_mod_uses_fp
    inputs    state
    clobbers  abi.t0, abi.t1, flags
    stack_net 0
end

contract clone_ast
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract clone_ast_list
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract is_ptr_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   (old(abi.arg0) != 0) ==> (abi.t1 == old(mem32[mem64[mem64[state + STATE_TYPES] + ((abi.arg0 >> TYPE_PAGE_SHIFT) << 3)] + (abi.arg0 & TYPE_PAGE_MASK) * TYPEDESC_SIZE + TYPEDESC_KIND]))
	ensures   abi.ret0 == if(old(abi.arg0) != 0 && (abi.t1 == TY_PTR || abi.t1 == TY_CONST_PTR), 1, 0)
end

contract is_scalar_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
	ensures   (old(abi.arg0) != 0) ==> (abi.t1 == old(mem32[mem64[mem64[state + STATE_TYPES] + ((abi.arg0 >> TYPE_PAGE_SHIFT) << 3)] + (abi.arg0 & TYPE_PAGE_MASK) * TYPEDESC_SIZE + TYPEDESC_KIND]))
	ensures   abi.ret0 == if(old(abi.arg0) == 0 || abi.t1 == TY_STRUCT || abi.t1 == TY_ARRAY || abi.t1 == TY_VOID || abi.t1 == TY_VEC || abi.t1 == TY_ERROR, 0, 1)
end

contract concretize_untyped
    inputs    abi.arg0, abi.arg1, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end

contract types_compatible
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract hash_ident
	inputs    abi.arg0, abi.arg1
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract sym_ht_mask
	inputs    state
	outputs   abi.ret0
	clobbers  flags
	stack_max 0
	stack_net 0
	ensures   mem64[old(state) + STATE_SYM_HT_CAP] == if(old(mem64[state + STATE_SYM_HT_CAP]) == 0, SYM_HT_BUCKETS, old(mem64[state + STATE_SYM_HT_CAP]))
	ensures   abi.ret0 == mem64[old(state) + STATE_SYM_HT_CAP] - 1
end

contract grow_sym_ht
	inputs    state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 512
	stack_net 0
end

contract type_ht_hash
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end

contract type_ht_insert
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_max 512
	stack_net 0
end

contract open_scope
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 320
    stack_net 0
end

contract close_scope
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract alloc_fn_slot
    inputs    state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract init_types
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1344
    stack_net 0
end

contract alloc_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract intern_ptr_type
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1280
    stack_net 0
end
contract intern_array_type
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract intern_fn_type
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1536
    stack_net 0
end
contract fn_sym_to_type
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract alloc_sym
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract lookup_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract lookup_sym_in_scope
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract lookup_field
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract lookup_method
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract resolve_prim_name
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end
contract resolve_distinct
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract intern_span_type
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract integer_limit
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_fact
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract asm_pin_check
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_net 0
end
contract asm_syscall_check
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_add
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_kill
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_net 0
end
contract unwrap_distinct
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_net 0
end
contract is_span_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_safe
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_scan
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract bounds_scan_list
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract asm_target_mask
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_net 0
end
contract bounds_index
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
    stack_net 0
end
contract resolve_type
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract norm_const_val
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract eval_const_expr
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_net 0
end
contract ambiguous_operand
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.t0, abi.t1, flags
    stack_net 0
end
contract check_expr
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract is_lval_const
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_stmt
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_block
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract collect_types
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end

contract resolve_imports
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract collect_decls
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract layout_structs
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_bodies
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_type_exported
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract register_decl_sym
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_ns_collisions
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract lookup_intrinsic
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_intrinsic_call
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract check_vec_ctor
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
contract layout_one_struct
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract mark_lval_addr_taken
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract flow_ensure_cap
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract flow_set_init
	inputs    abi.arg0, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract flow_is_init
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract flow_snapshot
	inputs    state
	outputs   abi.ret0, abi.ret1
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_net 0
end
contract flow_restore
	inputs    abi.arg0, abi.arg1, state
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract flow_merge_branch
	inputs    abi.arg0, abi.arg1, abi.arg2, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract flow_merge_snap
	inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.t0, abi.t1, flags
	stack_max 0
	stack_net 0
end
contract is_const_true
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
contract block_has_top_break
	inputs    abi.arg0, state
	outputs   abi.ret0
	clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end

// ---- String Constants ----

t_bool:   byte "bool", 0
t_u8:     byte "u8", 0
t_u16:    byte "u16", 0
t_u32:    byte "u32", 0
t_u64:    byte "u64", 0
t_i8:     byte "i8", 0
t_i16:    byte "i16", 0
t_i32:    byte "i32", 0
t_i64:    byte "i64", 0
t_usize:  byte "usize", 0
t_isize:  byte "isize", 0
t_f32:    byte "f32", 0
t_f64:    byte "f64", 0
t_f32x2:  byte "f32x2", 0
t_f32x3:  byte "f32x3", 0
t_f32x4:  byte "f32x4", 0
t_i32x2:  byte "i32x2", 0
t_i32x3:  byte "i32x3", 0
t_i32x4:  byte "i32x4", 0
t_u32x2:  byte "u32x2", 0
t_u32x3:  byte "u32x3", 0
t_u32x4:  byte "u32x4", 0
t_i16x8:  byte "i16x8", 0
t_u16x8:  byte "u16x8", 0
t_i64x2:  byte "i64x2", 0
t_f64x2:  byte "f64x2", 0
t_u8x16:  byte "u8x16", 0
t_u8x32:  byte "u8x32", 0

i_select:              byte "select", 0
i_dot:                 byte "dot", 0
i_min:                 byte "min", 0
i_max:                 byte "max", 0
i_clamp:               byte "clamp", 0
i_cmpeq: byte "cmpeq", 0
i_load16: byte "load_u8x16", 0
i_load32: byte "load_u8x32", 0
i_store16: byte "store_u8x16", 0
i_store32: byte "store_u8x32", 0
i_shuffle:             byte "shuffle", 0
i_tbl:                 byte "tbl", 0
i_movemask:            byte "movemask", 0
i_clear_lowest_bit32:  byte "clear_lowest_bit32", 0
i_clear_lowest_bit64:  byte "clear_lowest_bit64", 0

i_bswap16:             byte "bswap16", 0
i_bswap32:             byte "bswap32", 0
i_bswap64:             byte "bswap64", 0
i_clz32:               byte "clz32", 0
i_clz64:               byte "clz64", 0
i_ctz32:               byte "ctz32", 0
i_ctz64:               byte "ctz64", 0
i_popcnt32:            byte "popcnt32", 0
i_popcnt64:            byte "popcnt64", 0
i_rol32:               byte "rol32", 0
i_rol64:               byte "rol64", 0
i_ror32:               byte "ror32", 0
i_ror64:               byte "ror64", 0
i_mul_wide_u64:        byte "mul_wide_u64", 0
i_mul_wide_i64:        byte "mul_wide_i64", 0
i_divmod_u64:          byte "divmod_u64", 0
i_divmod_i64:          byte "divmod_i64", 0
i_mmio_read8:          byte "mmio_read8", 0
i_mmio_read16:         byte "mmio_read16", 0
i_mmio_read32:         byte "mmio_read32", 0
i_mmio_read64:         byte "mmio_read64", 0
i_mmio_write8:         byte "mmio_write8", 0
i_mmio_write16:        byte "mmio_write16", 0
i_mmio_write32:        byte "mmio_write32", 0
i_mmio_write64:        byte "mmio_write64", 0
i_fence_r:             byte "fence_r", 0
i_fence_w:             byte "fence_w", 0
i_fence_rw:            byte "fence_rw", 0
i_fence_io:            byte "fence_io", 0
i_atomic_load_acq_u32: byte "atomic_load_acq_u32", 0
i_atomic_load_acq_u64: byte "atomic_load_acq_u64", 0
i_atomic_store_rel_u32: byte "atomic_store_rel_u32", 0
i_atomic_store_rel_u64: byte "atomic_store_rel_u64", 0
i_atomic_cas_u32:      byte "atomic_cas_u32", 0
i_atomic_cas_u64:      byte "atomic_cas_u64", 0
i_atomic_fetch_add_u32: byte "atomic_fetch_add_u32", 0
i_atomic_fetch_add_u64: byte "atomic_fetch_add_u64", 0

m_ty_oom:       byte "type table exhausted", 0
m_sym_oom:      byte "symbol table exhausted", 0
m_dup_top:      byte "duplicate top-level declaration", 0
m_dup_field:    byte "duplicate struct field", 0
m_dup_local:    byte "duplicate local or parameter in same scope", 0
m_unk_type:     byte "unknown type name", 0
m_unk_ident:    byte "undeclared identifier", 0
m_unk_field:    byte "unknown struct field", 0
m_not_const:    byte "expression is not a compile-time constant", 0
m_rot_range:    byte "rotate count out of range (expected 0..31 for 32-bit or 0..63 for 64-bit)", 0
m_cassert_fail: byte "const assert failed", 0
m_c_args: byte "C ABI supports at most 7 integer or pointer parameters", 0
m_callback_args: byte "seven-parameter callbacks require a C ABI function", 0
m_too_many_prm: byte "function exceeds maximum of 6 parameters", 0
m_c_ret2:       byte "C ABI function cannot return 2 values", 0
m_agg_sig:      byte "aggregate struct/array cannot be passed or returned by value (use *T or *const T)", 0
m_agg_const:    byte "const declaration requires scalar integer, bool, or enum type", 0
m_agg_asm:      byte "asm portable bindings require scalar/pointer operands (not aggregate struct/array)", 0
m_asm_arg45:    byte "abi.arg4/abi.arg5 are unavailable on win64_x64 and portable targets (use abi.arg0..3)", 0
m_c_float:      byte "export/extern \"c\" functions do not marshal f32/f64 in FP/XMM registers (pass via *f32/*f64 or u32/u64 bits)", 0
m_uninit_use:   byte "use of uninitialized local", 0
m_uninit_noty:  byte "uninitialized local requires explicit type annotation", 0
m_nil_noty:     byte "cannot infer pointer type from untyped nil", 0
m_ty_mismatch:  byte "type mismatch", 0
m_select_cond: byte "select condition must be bool", 0
m_select_type: byte "select operands must have matching scalar, pointer, or enum types", 0
m_readonly:     byte "cannot assign to read-only variable", 0
m_not_lval:     byte "assignment target is not assignable", 0
m_const_write:  byte "cannot write through *const pointer", 0
m_cond_bool:    byte "condition must have type bool", 0
m_loop_ctrl:    byte "break/continue outside loop", 0
m_for_int:      byte "for-range bounds must have matching integer types", 0
m_ret_arity:    byte "return value count does not match function signature", 0
m_bad_deref:    byte "cannot dereference non-pointer type", 0
m_bad_field:    byte "field access requires struct or pointer to struct", 0
m_bad_index:    byte "indexing requires pointer or array base", 0
m_bad_idx_ty:   byte "index expression must be an integer", 0
m_bad_callee:   byte "call target must be a declared function", 0
m_bad_argc:     byte "wrong number of arguments in call", 0
m_bad_unary:    byte "invalid operand type for unary operator", 0
m_bad_binary:   byte "invalid operand types for binary operator", 0
m_ambig_op:     byte "ambiguous operator mix; parenthesize the intended subexpression", 0
m_bad_cast:     byte "invalid type cast", 0
m_bad_offsetof: byte "offsetof requires a struct type", 0
m_unk_member:   byte "unknown imported function", 0
m_link_private: byte "link requires a public symbol", 0
m_c_alias: byte "C alias requires a public export \"c\" function definition", 0
m_unk_module:   byte "unknown imported module", 0
m_destr_call:   byte "2-value local destructuring requires a function call", 0
m_destr_ret2:   byte "called function does not return 2 values", 0
m_bad_enum_ty:  byte "enum underlying type must be an integer type", 0
m_dup_variant:  byte "duplicate enum variant", 0
m_unk_variant:  byte "unknown enum variant", 0
m_ambig_dot:    byte "cannot infer enum type for .Variant", 0
m_bad_match:    byte "match selector must be an integer or enum type", 0
m_dup_when:     byte "duplicate when label in match", 0
m_bad_method_ty: byte "method receiver type must be a declared struct or enum", 0
m_unk_method:   byte "unknown method", 0
m_non_addr_recv: byte "cannot pass non-addressable value to pointer receiver method", 0
m_rec_noty:     byte "struct literal requires known struct type", 0
m_dup_rec_fld:  byte "duplicate field in struct literal", 0
m_priv_export_ty: byte "exported signature references non-exported local type", 0
m_nested_ns:    byte "nested namespace is not allowed", 0
m_ns_collision: byte "namespace member collides with top-level mangled symbol", 0
m_rec_missing:  byte "missing field in struct literal (use '..0' to zero-initialize)", 0
m_rec_redund:   byte "redundant '..0' when all struct fields are initialized", 0
m_cfor_bound:   byte "const for iteration count exceeds maximum of 256", 0
m_bad_swizzle:  byte "invalid vector swizzle", 0
m_bad_byte_vec: byte "unsupported byte-vector operation", 0
m_byte_shift: byte "byte-vector shift requires a constant integer from 1 to 7", 0
m_byte_vec_ret: byte "u8x32 cannot be returned by value (pass a *u8x32 result explicitly)", 0
m_bad_vec_ctor: byte "invalid vector constructor arguments", 0
m_vec_ret2:     byte "2-value return cannot contain 3-lane or 4-lane vector type", 0
m_defer_esc:    byte "cannot return, break, or continue out of a defer block", 0
m_union_multi:  byte "union literal may initialize at most one field", 0
m_bad_pin_ty:   byte "pin declaration requires scalar or pointer type", 0
m_addr_pin:     byte "cannot take address of pinned register", 0
m_addr_reg:     byte "cannot take address of reg local", 0
m_reg_type:     byte "reg local requires a scalar or pointer type", 0
m_reg_budget:   byte "reg local exceeds available callee-saved register budget", 0
m_fnptr_ret2:   byte "cannot take function pointer to 2-return function", 0
m_fnptr_nosig:  byte "cannot take function pointer to external function without Hydro signature", 0
m_fnptr_pin:    byte "cannot take function pointer to function that accesses a pinned register", 0
m_nested_defer: byte "cannot nest defer inside a defer block", 0
m_void_val:     byte "void expression cannot be used as a value", 0
m_const_cycle:  byte "cyclic constant declaration", 0
m_struct_cycle: byte "cyclic by-value struct layout", 0
m_span_bounds: byte "unproved span index; add bounds check or use .ptr[i]", 0
m_span_type: byte "invalid span operand or length", 0
m_span_c: byte "span is not supported in C ABI signatures", 0
m_span_ret2: byte "2-value return cannot contain a span (uses ret0 and ret1)", 0
m_asm_coverage: byte "missing target asm arm coverage", 0
m_int_range: byte "integer literal out of range for target type", 0
m_distinct: byte "distinct types require an explicit cast", 0
m_contract: byte "invalid function contract", 0
m_old_local: byte "old(...) may only reference parameters or entry memory", 0
m_result_param: byte "parameter named 'result' conflicts with 'result' in ensures clause", 0
m_misplaced_loop_spec: byte "invariant/decreases must appear at the start of a loop body", 0
m_unclosed_asm_comment: byte "unterminated block comment in asm", 0
m_empty_asm: byte "empty or comment-only asm block is not allowed", 0
m_secret_param: byte "secret or secret_mem requires a parameter of this function", 0
m_secret_gp: byte "secret or secret_mem requires a parameter passed in a GP argument register", 0
m_secret_ptr: byte "secret_mem requires a pointer parameter", 0
m_asm_pin: byte "asm payload clobbers a pinned register", 0
m_syscalls_none: byte "syscalls none violated: function performs a syscall", 0
s_old: byte "old", 0
s_result: byte "result", 0
s_syscall_ident: byte "syscall", 0
s_svc_ident: byte "svc", 0
s_sys_trap_ident: byte "sys_trap", 0
s_no_uadd_ovf: byte "no_uadd_ovf", 0
s_no_sadd_ovf: byte "no_sadd_ovf", 0
s_no_umul_ovf: byte "no_umul_ovf", 0
s_no_smul_ovf: byte "no_smul_ovf", 0
s_in_range: byte "in_range", 0
s_ptr: byte "ptr", 0
s_len: byte "len", 0
s_max: byte "max", 0
s_min: byte "min", 0
s_span_kw: byte "span", 0
m_bad_arr_len:  byte "array length must be a positive 32-bit constant", 0
m_arr_ovf:      byte "array byte size exceeds 32-bit limit", 0
m_ignore_ret2:  byte "cannot ignore second return value; bind with 'local a, b = ...'", 0
m_bad_addr:     byte "cannot take address of non-addressable expression", 0
m_missing_ret:  byte "missing return statement on all control-flow paths", 0

align 4

// ---- Low-Level Table Helpers ----

type_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t1 += t0
        r0 := t1
        ret
    end

sym_ptr:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t0 >>= defs.SYM_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.syms]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.SYM_PAGE_MASK
        t0 <<= 6
        t1 += t0
        r0 := t1
        ret
    end

// set_prim_type(id: arg0, kind: arg1, size: arg2, align: arg3)
set_prim_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1 = 0
        mem64[t0 + 0] = t1
        mem64[t0 + 8] = t1
        mem64[t0 + 16] = t1
        mem64[t0 + 24] = t1
        mem32[t0 + defs.TypeDesc.kind] = a1:32
        mem32[t0 + defs.TypeDesc.size] = a2:32
        mem32[t0 + defs.TypeDesc.align] = a3:32
        ret
    end

// set_vec_type(id: arg0, size: arg1, elem: arg2, count: arg3)
set_vec_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1 = 0
        mem64[t0 + 0] = t1
        mem64[t0 + 8] = t1
        mem64[t0 + 16] = t1
        mem64[t0 + 24] = t1
        t1 = defs.TY_VEC
        mem32[t0 + defs.TypeDesc.kind] = t1:32
        mem32[t0 + defs.TypeDesc.size] = a1:32
        if a0 >=u defs.TY_ID_I16X8 then
            t1 = 16
        elseif a2 == defs.TY_ID_U8 then
            t1 = 1
        else
            t1 = 4
        end
        mem32[t0 + defs.TypeDesc.align] = t1:32
        mem32[t0 + defs.TypeDesc.elem] = a2:32
        mem32[t0 + defs.TypeDesc.count] = a3:32
        ret
    end

// init_types(): pre-populate TY_ID_VOID..TY_ID_ERROR and cache *const u8
init_types:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0
        frame save abi.lr, align 16
            a0 = defs.TY_ID_VOID
            a1 = defs.TY_VOID
            a2 = 0
            a3 = 1
            invoke set_prim_type
            a0 = defs.TY_ID_BOOL
            a1 = defs.TY_BOOL
            a2 = 1
            a3 = 1
            invoke set_prim_type
            a0 = defs.TY_ID_U8
            a1 = defs.TY_UINT
            a2 = 1
            a3 = 1
            invoke set_prim_type
            a0 = defs.TY_ID_U16
            a1 = defs.TY_UINT
            a2 = 2
            a3 = 2
            invoke set_prim_type
            a0 = defs.TY_ID_U32
            a1 = defs.TY_UINT
            a2 = 4
            a3 = 4
            invoke set_prim_type
            a0 = defs.TY_ID_U64
            a1 = defs.TY_UINT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_I8
            a1 = defs.TY_INT
            a2 = 1
            a3 = 1
            invoke set_prim_type
            a0 = defs.TY_ID_I16
            a1 = defs.TY_INT
            a2 = 2
            a3 = 2
            invoke set_prim_type
            a0 = defs.TY_ID_I32
            a1 = defs.TY_INT
            a2 = 4
            a3 = 4
            invoke set_prim_type
            a0 = defs.TY_ID_I64
            a1 = defs.TY_INT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_USIZE
            a1 = defs.TY_UINT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_ISIZE
            a1 = defs.TY_INT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_F32
            a1 = defs.TY_FLOAT
            a2 = 4
            a3 = 4
            invoke set_prim_type
            a0 = defs.TY_ID_F64
            a1 = defs.TY_FLOAT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_UNTYPED_INT
            a1 = defs.TY_UNTYPED_INT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_NIL
            a1 = defs.TY_NIL
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_UNTYPED_FLOAT
            a1 = defs.TY_UNTYPED_FLOAT
            a2 = 8
            a3 = 8
            invoke set_prim_type
            a0 = defs.TY_ID_F32X2
            a1 = 8
            a2 = defs.TY_ID_F32
            a3 = 2
            invoke set_vec_type
            a0 = defs.TY_ID_F32X3
            a1 = 12
            a2 = defs.TY_ID_F32
            a3 = 3
            invoke set_vec_type
            a0 = defs.TY_ID_F32X4
            a1 = 16
            a2 = defs.TY_ID_F32
            a3 = 4
            invoke set_vec_type
            a0 = defs.TY_ID_I32X2
            a1 = 8
            a2 = defs.TY_ID_I32
            a3 = 2
            invoke set_vec_type
            a0 = defs.TY_ID_I32X3
            a1 = 12
            a2 = defs.TY_ID_I32
            a3 = 3
            invoke set_vec_type
            a0 = defs.TY_ID_I32X4
            a1 = 16
            a2 = defs.TY_ID_I32
            a3 = 4
            invoke set_vec_type
            a0 = defs.TY_ID_U32X2
            a1 = 8
            a2 = defs.TY_ID_U32
            a3 = 2
            invoke set_vec_type
            a0 = defs.TY_ID_U32X3
            a1 = 12
            a2 = defs.TY_ID_U32
            a3 = 3
            invoke set_vec_type
            a0 = defs.TY_ID_U32X4
            a1 = 16
            a2 = defs.TY_ID_U32
            a3 = 4
            invoke set_vec_type
            a0 = defs.TY_ID_U8X16
            a1 = 16
            a2 = defs.TY_ID_U8
            a3 = 16
            invoke set_vec_type
            a0 = defs.TY_ID_U8X32
            a1 = 32
            a2 = defs.TY_ID_U8
            a3 = 32
            invoke set_vec_type
            a0 = defs.TY_ID_I16X8
            a1 = 16
            a2 = defs.TY_ID_I16
            a3 = 8
            invoke set_vec_type
            a0 = defs.TY_ID_U16X8
            a1 = 16
            a2 = defs.TY_ID_U16
            a3 = 8
            invoke set_vec_type
            a0 = defs.TY_ID_I64X2
            a1 = 16
            a2 = defs.TY_ID_I64
            a3 = 2
            invoke set_vec_type
            a0 = defs.TY_ID_F64X2
            a1 = 16
            a2 = defs.TY_ID_F64
            a3 = 2
            invoke set_vec_type
            a0 = defs.TY_ID_ERROR
            a1 = defs.TY_ERROR
            a2 = 0
            a3 = 1
            invoke set_prim_type
            t0 = defs.TY_FIRST_USER
            mem64[state + defs.State.type_cnt] = t0
            t0 = mem64[state + defs.State.sym_cnt]
            if t0 == 0 then
                t0 = 1
                mem64[state + defs.State.sym_cnt] = t0
            end
			t0 = 0
			mem64[state + defs.State.cur_scope] = t0
			mem64[state + defs.State.cur_fn_node] = t0
			mem64[state + defs.State.loop_depth] = t0
			mem64[state + defs.State.flow_init_ptr] = t0
			mem64[state + defs.State.flow_init_cap] = t0
			mem64[state + defs.State.flow_term] = t0
			mem64[state + defs.State.allow_ret2] = t0
			mem64[state + defs.State.type_ht_ptr] = t0
			mem64[state + defs.State.type_ht_cap] = t0
			mem64[state + defs.State.type_ht_cnt] = t0
            // Pre-intern *const u8 for string literals
            a0 = defs.TY_ID_U8
            a1 = 1
            a2 = 0
            invoke intern_ptr_type
            mem64[state + defs.State.ty_const_u8_ptr] = r0
        end
        ret
    end

// is_int_type(tid: arg0) -> bool: ret0
is_int_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1:32 = mem32[t0 + defs.TypeDesc.kind]
        if t1 == defs.TY_UINT then
            r0 = 1
            ret
        end
        if t1 == defs.TY_INT then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_float_type(tid: arg0) -> bool: ret0
is_float_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1:32 = mem32[t0 + defs.TypeDesc.kind]
        if t1 == defs.TY_FLOAT then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_vec_type(tid: arg0) -> bool: ret0
is_vec_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1:32 = mem32[t0 + defs.TypeDesc.kind]
        if t1 == defs.TY_VEC then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// vec_type_for(elem_tid: arg0, lanes: arg1 [2..4]) -> vec_tid: ret0
vec_type_for:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        if a1 <u 2 then
            r0 = 0
            ret
        end
        if a1 >u 4 then
            if a0 == defs.TY_ID_U8 then
                if a1 == 16 then
                    r0 = defs.TY_ID_U8X16
                    ret
                elseif a1 == 32 then
                    r0 = defs.TY_ID_U8X32
                    ret
                end
            end
            r0 = 0
            ret
        end
        t0 := a1
        t0 -= 2
        if a0 == defs.TY_ID_F32 then
            r0 = defs.TY_ID_F32X2
            r0 += t0
            ret
        elseif a0 == defs.TY_ID_I32 then
            r0 = defs.TY_ID_I32X2
            r0 += t0
            ret
        elseif a0 == defs.TY_ID_U32 then
            r0 = defs.TY_ID_U32X2
            r0 += t0
            ret
        end
        r0 = 0
        ret
    end

// mark_mod_uses_fp(): sets NFLG_USES_FP on root NK_MODULE node and SFLG_FP_CLOBBERS on cur_fn_node sym
mark_mod_uses_fp:
    do
        let t0 @ abi.t0, t1 @ abi.t1, s_fn @ abi.s0
        frame save abi.lr, abi.s0, align 16
            t0 = mem64[state + defs.State.root_node]
            if t0 ~= 0 then
                t0 >>= defs.NODE_PAGE_SHIFT
                t0 <<= 3
                t1 = mem64[state + defs.State.nodes]
                t1 = mem64[t1 + t0]
                t0 = mem64[state + defs.State.root_node]
                t0 &= defs.NODE_PAGE_MASK
                t0 <<= 6
                t0 += t1
                t1:32 = mem32[t0 + defs.AstNode.flags]
                t1 |= defs.NFLG_USES_FP
                mem32[t0 + defs.AstNode.flags] = t1:32
            end
            t0 = mem64[state + defs.State.cur_fn_node]
            if t0 ~= 0 then
                t0 >>= defs.NODE_PAGE_SHIFT
                t0 <<= 3
                t1 = mem64[state + defs.State.nodes]
                t1 = mem64[t1 + t0]
                t0 = mem64[state + defs.State.cur_fn_node]
                t0 &= defs.NODE_PAGE_MASK
                t0 <<= 6
                t0 += t1
                s_fn:32 = mem32[t0 + defs.AstNode.d]
                if s_fn ~= 0 then
                    t0 := s_fn
                    t0 >>= defs.SYM_PAGE_SHIFT
                    t0 <<= 3
                    t1 = mem64[state + defs.State.syms]
                    t1 = mem64[t1 + t0]
                    t0 := s_fn
                    t0 &= defs.SYM_PAGE_MASK
                    t0 <<= 6
                    t0 += t1
                    t1:32 = mem32[t0 + defs.Sym.flags]
                    t1 |= defs.SFLG_FP_CLOBBERS
                    mem32[t0 + defs.Sym.flags] = t1:32
                end
            end
        end
        ret
    end

// clone_ast_list(head_id: arg0) -> new_head_id: ret0
clone_ast_list:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_cur @ abi.s0, s_head @ abi.s1, s_tail @ abi.s2, s_nid @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_cur := a0
            s_head = 0
            s_tail = 0
        .lp:
            if s_cur == 0 then
                r0 := s_head
                goto .ret
            end
            a0 := s_cur
            invoke clone_ast
            s_nid := r0
            if s_nid ~= 0 then
                if s_head == 0 then
                    s_head := s_nid
                    s_tail := s_nid
                else
                    a0 := s_tail
                    invoke parser.node_ptr
                    mem32[r0 + defs.AstNode.next] = s_nid:32
                    s_tail := s_nid
                end
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.next]
            goto .lp
        .ret:
        end
        ret
    end

// clone_ast(node_id: arg0) -> new_id: ret0 (deep-clones an unchecked AST subtree)
clone_ast:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_src @ abi.s0, s_dst @ abi.s1, s_nid @ abi.s2, s_kind @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            invoke parser.node_ptr
            s_src := r0
            s_kind:32 = mem32[s_src + defs.AstNode.kind]
            a0 := s_kind
            a1:32 = mem32[s_src + defs.AstNode.line]
            invoke parser.alloc_node
            s_nid := r0
            if s_nid == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_dst := r0
            // Copy all 64 bytes, then clear next/type_id/d
            t0 = mem64[s_src + 0]
            mem64[s_dst + 0] = t0
            t0 = mem64[s_src + 8]
            mem64[s_dst + 8] = t0
            t0 = mem64[s_src + 16]
            mem64[s_dst + 16] = t0
            t0 = mem64[s_src + 24]
            mem64[s_dst + 24] = t0
            t0 = mem64[s_src + 32]
            mem64[s_dst + 32] = t0
            t0 = mem64[s_src + 40]
            mem64[s_dst + 40] = t0
            t0 = mem64[s_src + 48]
            mem64[s_dst + 48] = t0
            t0 = mem64[s_src + 56]
            mem64[s_dst + 56] = t0
            t0 = 0
            mem32[s_dst + defs.AstNode.next] = t0:32
            mem32[s_dst + defs.AstNode.type_id] = t0:32
            mem32[s_dst + defs.AstNode.d] = t0:32

            // Leaf nodes (no child node IDs in a/b/c)
            if s_kind == defs.NK_FLOAT_LIT then
                goto .done
            end
            if s_kind == defs.NK_INT_LIT then
                goto .done
            end
            if s_kind == defs.NK_BOOL_LIT then
                goto .done
            end
            if s_kind == defs.NK_NIL_LIT then
                goto .done
            end
            if s_kind == defs.NK_STR_LIT then
                goto .done
            end
            if s_kind == defs.NK_IDENT then
                goto .done
            end
            if s_kind == defs.NK_ENUM_DOT then
                goto .done
            end
            if s_kind == defs.NK_BREAK then
                goto .done
            end
            if s_kind == defs.NK_CONTINUE then
                goto .done
            end
            if s_kind == defs.NK_RAW_ASM then
                goto .done
            end
            if s_kind == defs.NK_TY_NAME then
                a0:32 = mem32[s_src + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke clone_ast
                    mem32[s_dst + defs.AstNode.a] = r0:32
                end
                goto .done
            end

            // List-bearing nodes
            if s_kind == defs.NK_BLOCK then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.a] = r0:32
                goto .done
            end
            if s_kind == defs.NK_RECORD_LIT then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.a] = r0:32
                goto .done
            end
            if s_kind == defs.NK_CALL then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.b] = r0:32
                goto .done
            end
            if s_kind == defs.NK_METHOD_CALL then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.b] = r0:32
                goto .done
            end
            if s_kind == defs.NK_MATCH then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.b] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.c]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.c] = r0:32
                goto .done
            end
			if s_kind == defs.NK_FN_CONTRACT then
				t0 = mem32[s_src + defs.AstNode.op]
				match t0
				when defs.FNC_SECRET, defs.FNC_SECRET_MEM then
					a0 = mem32[s_src + defs.AstNode.a]
					invoke clone_ast_list
					mem32[s_dst + defs.AstNode.a] = r0:32
					goto .done
				end
			end
            if s_kind == defs.NK_WHEN_ARM then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.b] = r0:32
                goto .done
            end
            if s_kind == defs.NK_ASM_PORTABLE then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.b] = r0:32
                goto .done
            end
            if s_kind == defs.NK_TY_FN then
                a0:32 = mem32[s_src + defs.AstNode.a]
                invoke clone_ast_list
                mem32[s_dst + defs.AstNode.a] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.b]
                invoke clone_ast
                mem32[s_dst + defs.AstNode.b] = r0:32
                a0:32 = mem32[s_src + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke clone_ast
                    mem32[s_dst + defs.AstNode.c] = r0:32
                end
                goto .done
            end

            // Generic nodes with child IDs in a, b, c
            a0:32 = mem32[s_src + defs.AstNode.a]
            if a0 ~= 0 then
                invoke clone_ast
                mem32[s_dst + defs.AstNode.a] = r0:32
            end
            a0:32 = mem32[s_src + defs.AstNode.b]
            if a0 ~= 0 then
                invoke clone_ast
                mem32[s_dst + defs.AstNode.b] = r0:32
            end
            a0:32 = mem32[s_src + defs.AstNode.c]
            if a0 ~= 0 then
                invoke clone_ast
                mem32[s_dst + defs.AstNode.c] = r0:32
            end
        .done:
            r0 := s_nid
        .ret:
        end
        ret
    end

// is_ptr_type(tid: arg0) -> bool: ret0
is_ptr_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1:32 = mem32[t0 + defs.TypeDesc.kind]
        if t1 == defs.TY_PTR then
            r0 = 1
            ret
        end
        if t1 == defs.TY_CONST_PTR then
            r0 = 1
            ret
        end
        r0 = 0
        ret
    end

// is_scalar_type(tid: arg0) -> bool: ret0
is_scalar_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        if a0 == 0 then
            r0 = 0
            ret
        end
        t0 := a0
        t0 >>= defs.TYPE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.types]
        t1 = mem64[t1 + t0]
        t0 := a0
        t0 &= defs.TYPE_PAGE_MASK
        t0 <<= 5
        t0 += t1
        t1:32 = mem32[t0 + defs.TypeDesc.kind]
        match t1
        when defs.TY_STRUCT, defs.TY_ARRAY, defs.TY_VOID, defs.TY_VEC, defs.TY_ERROR then
            r0 = 0
        else
            r0 = 1
        end
        ret
    end

// concretize_untyped(node_id: arg0, target_tid: arg1) — recursively patches TY_ID_UNTYPED_FLOAT/INT to target_tid
concretize_untyped:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_tid @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a0 == 0 then
                goto .done
            end
            s_tid := a1
            invoke parser.node_ptr
            s_np := r0
            t0:32 = mem32[s_np + defs.AstNode.type_id]
            if t0 == defs.TY_ID_UNTYPED_FLOAT then
                goto .do_patch
            elseif t0 == defs.TY_ID_UNTYPED_INT then
            .do_patch:
                mem32[s_np + defs.AstNode.type_id] = s_tid:32
                t1:32 = mem32[s_np + defs.AstNode.kind]
                if t1 == defs.NK_UNARY then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_tid
                    invoke concretize_untyped
                elseif t1 == defs.NK_BINARY then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 := s_tid
                    invoke concretize_untyped
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 := s_tid
                    invoke concretize_untyped
                end
            end
        .done:
        end
        ret
    end

// types_compatible(dst_tid: arg0, src_tid: arg1) -> bool: ret0
types_compatible:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dst @ abi.s0, s_src @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_dst := a0
            s_src := a1
            if s_dst == defs.TY_ID_ERROR then
                r0 = 1
                goto .ret
            end
            if s_src == defs.TY_ID_ERROR then
                r0 = 1
                goto .ret
            end
            if s_dst == defs.TY_ID_VOID then
                r0 = 0
                goto .ret
            end
            if s_src == defs.TY_ID_VOID then
                r0 = 0
                goto .ret
            end
            if s_dst == s_src then
                r0 = 1
                goto .ret
            end
            if s_src == defs.TY_ID_UNTYPED_INT then
                a0 := s_dst
                invoke is_int_type
                goto .ret
            end
            if s_src == defs.TY_ID_UNTYPED_FLOAT then
                a0 := s_dst
                invoke is_float_type
                goto .ret
            end
            if s_src == defs.TY_ID_NIL then
                a0 := s_dst
                invoke is_ptr_type
                if r0 ~= 0 then
                    goto .ret
                end
                a0 := s_dst
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_FN then
                    r0 = 1
                elseif t0 == defs.TY_SPAN then
                    r0 = 1
                elseif t0 == defs.TY_CONST_SPAN then
                    r0 = 1
                else
                    r0 = 0
                end
                goto .ret
            end
            a0 := s_dst
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_CONST_SPAN then
                s_dst:32 = mem32[r0 + defs.TypeDesc.elem]
                a0 := s_src
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_SPAN then
                    t1:32 = mem32[r0 + defs.TypeDesc.elem]
                    if t1 == s_dst then
                        r0 = 1
                        goto .ret
                    end
                end
                r0 = 0
                goto .ret
            end
            if t0 == defs.TY_DISTINCT then
                r0 = 0
                goto .ret
            end
            a0 := s_src
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_DISTINCT then
                r0 = 0
                goto .ret
            end
            // *T implicitly coerces to *const T
            a0 := s_dst
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_CONST_PTR then
                s_dst:32 = mem32[r0 + defs.TypeDesc.elem]
                a0 := s_src
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_PTR then
                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                    if t0 == s_dst then
                        r0 = 1
                        goto .ret
                    end
                end
            end
            r0 = 0
        .ret:
        end
        ret
    end

// hash_ident(ptr: arg0, len: arg1) -> hash: ret0 (unmasked)
hash_ident:
	do
		let ptr @ abi.arg0, len @ abi.arg1, byt @ abi.arg2, r0 @ abi.ret0
		let h @ abi.t0, prime @ abi.t1
		h = 0x811c
		h <<= 16
		byt = 0x9dc5
		h += byt
		prime = 0x0100
		prime <<= 16
		prime += 0x0193
		while len ~= 0 do
			byt = mem8[ptr]
			h ~= byt
			h *= prime
			ptr += 1
			len -= 1
		end
		byt := h
		byt >>= 16
		h ~= byt
		r0 := h
		ret
	end

// sym_ht_mask() -> mask: ret0 (initializes State.sym_ht_cap to SYM_HT_BUCKETS if 0)
sym_ht_mask:
	do
		let r0 @ abi.ret0
		r0 = mem64[state + defs.State.sym_ht_cap]
		if r0 == 0 then
			movi @r0, defs.SYM_HT_BUCKETS
			mem64[state + defs.State.sym_ht_cap] = r0
		end
		r0 -= 1
		ret
	end

// grow_sym_ht() — doubles State.sym_ht capacity and rehashes while preserving bucket chain order
grow_sym_ht:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_old_ht @ abi.s0, s_new_ht @ abi.s1, s_bidx @ abi.s2, s_cur @ abi.s3, s_sp @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_cap: u64, new_cap: u64, new_mask: u64, prev: u64, nxt: u64), align 16
			t0 = mem64[state + defs.State.sym_ht_cap]
			if t0 == 0 then
				movi @t0, defs.SYM_HT_BUCKETS
			end
			mem64[stack + frame.old_cap] = t0
			t1 := t0
			t1 <<= 1
			mem64[stack + frame.new_cap] = t1
			a0 := t1
			a0 <<= 3
			invoke hsys.alloc
			if r0 == 0 then
				goto .ret
			end
			s_new_ht := r0
			s_old_ht = mem64[state + defs.State.sym_ht]
			t0 = mem64[stack + frame.new_cap]
			t0 -= 1
			mem64[stack + frame.new_mask] = t0
			s_bidx = 0
		.b_lp:
			t0 = mem64[stack + frame.old_cap]
			if s_bidx >=u t0 then
				goto .b_done
			end
			t0 := s_bidx
			t0 <<= 3
			s_cur = mem64[s_old_ht + t0]
			if s_cur ~= 0 then
				// Reverse bucket chain in-place so head-insertion preserves inner-before-outer shadowing order
				t0 = 0
				mem64[stack + frame.prev] = t0
				while s_cur ~= 0 do
					a0 := s_cur
					invoke sym_ptr
					s_sp := r0
					t0:32 = mem32[s_sp + defs.Sym.next_field]
					mem64[stack + frame.nxt] = t0
					t1 = mem64[stack + frame.prev]
					mem32[s_sp + defs.Sym.next_field] = t1:32
					mem64[stack + frame.prev] = s_cur
					s_cur = mem64[stack + frame.nxt]
				end
				// Walk reversed chain and head-insert each node into new_ht
				s_cur = mem64[stack + frame.prev]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke sym_ptr
					s_sp := r0
					t0:32 = mem32[s_sp + defs.Sym.next_field]
					mem64[stack + frame.nxt] = t0
					a0 = mem64[s_sp + defs.Sym.name_ptr]
					a1 = mem64[s_sp + defs.Sym.name_len]
					invoke hash_ident
					t0 := r0
					t1 = mem64[stack + frame.new_mask]
					t0 &= t1
					t0 <<= 3
					t0 += s_new_ht
					t1 = mem64[t0]
					mem32[s_sp + defs.Sym.next_field] = t1:32
					mem64[t0] = s_cur
					s_cur = mem64[stack + frame.nxt]
				end
			end
			s_bidx += 1
			goto .b_lp
		.b_done:
			mem64[state + defs.State.sym_ht] = s_new_ht
			t0 = mem64[stack + frame.new_cap]
			mem64[state + defs.State.sym_ht_cap] = t0
		.ret:
		end
		ret
	end

// open_scope() — grows scope_starts dynamically when nesting exceeds scope_cap
open_scope:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_sc @ abi.s0, s_ocap @ abi.s1, s_new @ abi.s2
        t0 = mem64[state + defs.State.cur_scope]
        t0 += 1
        mem64[state + defs.State.cur_scope] = t0
        t1 = mem64[state + defs.State.scope_cap]
        if t0 <u t1 then
            t0 <<= 3
            t1 = mem64[state + defs.State.scope_starts]
            t0 += t1
            t1 = mem64[state + defs.State.sym_cnt]
            mem64[t0] = t1
            ret
        end
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_sc := t0
            s_ocap := t1
            a0 := s_ocap
            if a0 == 0 then
                movi @a0, defs.SCOPE_INIT_CAP
            end
            while a0 <=u s_sc do
                a0 <<= 1
            end
            mem64[state + defs.State.scope_cap] = a0
            a0 <<= 3
            invoke hsys.alloc
            s_new := r0
            a0 = mem64[state + defs.State.scope_starts]
            a1 = 0
            while a1 <u s_ocap do
                a2 := a1
                a2 <<= 3
                t0 = mem64[a0 + a2]
                mem64[s_new + a2] = t0
                a1 += 1
            end
            mem64[state + defs.State.scope_starts] = s_new
            t0 := s_sc
            t0 <<= 3
            t1 = mem64[state + defs.State.sym_cnt]
            mem64[s_new + t0] = t1
        end
        ret
    end

// close_scope()
close_scope:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_scope @ abi.s0, s_start @ abi.s1, s_i @ abi.s2, s_cur @ abi.s3, s_sp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_scope = mem64[state + defs.State.cur_scope]
            if s_scope == 0 then
                goto .ret
            end
            t1 = mem64[state + defs.State.scope_cap]
            if s_scope <u t1 then
                t0 := s_scope
                t0 <<= 3
                t1 = mem64[state + defs.State.scope_starts]
                t0 += t1
                s_start = mem64[t0]
            else
                s_start = 1
            end
            if s_start == 0 then
                s_start = 1
            end
            s_i = mem64[state + defs.State.sym_cnt]
        .loop:
            if s_i <=u s_start then
                goto .done
            end
            s_i -= 1
            a0 := s_i
            invoke sym_ptr
            s_sp := r0
            t0:32 = mem32[s_sp + defs.Sym.scope]
            if t0 ~= s_scope then
                goto .loop
            end
            t0:32 = mem32[s_sp + defs.Sym.kind]
            if t0 == defs.SYMK_FIELD then
                goto .loop
            end
            movi @t0, SCOPE_CLOSED
            mem32[s_sp + defs.Sym.scope] = t0:32
			// Unlink s_i from sym_ht[hash(name) & mask]
			a0 = mem64[s_sp + defs.Sym.name_ptr]
			a1 = mem64[s_sp + defs.Sym.name_len]
			invoke hash_ident
			t0 := r0
			invoke sym_ht_mask
			t0 &= r0
			t0 <<= 3
			t1 = mem64[state + defs.State.sym_ht]
			t0 += t1
			s_cur = mem64[t0]
			if s_cur == s_i then
				t1:32 = mem32[s_sp + defs.Sym.next_field]
				mem64[t0] = t1
				goto .did_unlink
			else
			.unlink_lp:
				if s_cur == 0 then
					goto .unlinked
				end
				a0 := s_cur
				invoke sym_ptr
				a1:32 = mem32[r0 + defs.Sym.next_field]
				if a1 == s_i then
					t1:32 = mem32[s_sp + defs.Sym.next_field]
					mem32[r0 + defs.Sym.next_field] = t1:32
					goto .did_unlink
				end
				s_cur := a1
				goto .unlink_lp
			end
		.did_unlink:
			t0 = mem64[state + defs.State.sym_ht_cnt]
			if t0 ~= 0 then
				t0 -= 1
				mem64[state + defs.State.sym_ht_cnt] = t0
			end
		.unlinked:
            t0 = 0
            mem32[s_sp + defs.Sym.next_field] = t0:32
            goto .loop
        .done:
            s_scope -= 1
            mem64[state + defs.State.cur_scope] = s_scope
        .ret:
        end
        ret
    end

contract reg_local_type
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
reg_local_type:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, tmp @ abi.t0
		frame save abi.lr, align 16
			if a0 == 0 then
				goto .bad
			end
			invoke unwrap_distinct
			a0 := r0
			invoke type_ptr
			if r0 == 0 then
				goto .bad
			end
			tmp = mem32[r0 + defs.TypeDesc.kind]
			match tmp
			when defs.TY_BOOL, defs.TY_UINT, defs.TY_INT, defs.TY_FLOAT, defs.TY_PTR, defs.TY_CONST_PTR, defs.TY_FN, defs.TY_ENUM then
				r0 = 1
				goto .done
			end
		.bad:
			r0 = 0
		.done:
		end
		ret
	end

contract reg_local_budget
	inputs state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
reg_local_budget:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
		let index @ abi.s0, count @ abi.s1, mask @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			invoke codegen.compute_pin_s_mask
			mask = r0
			count = 1
			index = mem64[state + defs.State.reg_local_start]
		.loop:
			tmp = mem64[state + defs.State.sym_cnt]
			if index <u tmp then
				a0 := index
				invoke sym_ptr
				tmp = mem32[r0 + defs.Sym.kind]
				if tmp == defs.SYMK_LOCAL then
					other = mem32[r0 + defs.Sym.scope]
					movi @tmp, defs.SCOPE_CLOSED
					if other ~= tmp then
						tmp = mem32[r0 + defs.Sym.flags]
						movi @other, defs.SFLG_REG_LOCAL
						tmp &= other
						if tmp ~= 0 then
							count += 1
						end
					end
				end
				index += 1
				goto .loop
			end
			index = 0
			while index <u 5 do
				tmp = 1
				tmp <<= index
				tmp &= mask
				if tmp == 0 then
					count -= 1
					if count == 0 then
						r0 = 1
						goto .done
					end
				end
				index += 1
			end
			r0 = 0
		.done:
		end
		ret
	end

// alloc_fn_slot() -> slot: ret0
alloc_fn_slot:
    do
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        r0 = mem64[state + defs.State.cur_fn_node]
        if r0 == 0 then
            ret
        end
        t0 := r0
        t0 >>= defs.NODE_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.nodes]
        t1 = mem64[t1 + t0]
        r0 &= defs.NODE_PAGE_MASK
        r0 <<= 6
        t1 += r0
        r0:32 = mem32[t1 + defs.AstNode.d]
        if r0 == 0 then
            ret
        end
        t0 := r0
        t0 >>= defs.SYM_PAGE_SHIFT
        t0 <<= 3
        t1 = mem64[state + defs.State.syms]
        t1 = mem64[t1 + t0]
        r0 &= defs.SYM_PAGE_MASK
        r0 <<= 6
        t1 += r0
        r0 = mem64[t1 + defs.Sym.aux]
        t0 := r0
        t0 += 1
        mem64[t1 + defs.Sym.aux] = t0
        ret
    end

// ---- Allocators & Lookups ----

// alloc_type(kind: arg0, size: arg1, align: arg2, line: arg3) -> tid: ret0
alloc_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_kind @ abi.s0, s_size @ abi.s1, s_align @ abi.s2, s_line @ abi.s3, s_id @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pidx: u64, ndir: u64), align 16
            s_kind := a0
            s_size := a1
            s_align := a2
            s_line := a3
            s_id = mem64[state + defs.State.type_cnt]
            movi @t1, 0xffffffff
            if s_id >=u t1 then
                a0 := s_line
                addr.near @a1, m_ty_oom
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end
            t1 = mem64[state + defs.State.type_cap]
            if s_id >=u t1 then
                t0 := t1
                t0 >>= defs.TYPE_PAGE_SHIFT
                mem64[stack + frame.pidx] = t0
                t1 = mem64[state + defs.State.type_page_cap]
                if t0 >=u t1 then
                    a0 := t1
                    a0 <<= 1
                    mem64[state + defs.State.type_page_cap] = a0
                    a0 <<= 3
                    invoke hsys.alloc
                    mem64[stack + frame.ndir] = r0
                    a0 = mem64[state + defs.State.types]
                    a1 = 0
                    a3 = mem64[stack + frame.pidx]
                    while a1 <u a3 do
                        a2 := a1
                        a2 <<= 3
                        t0 = mem64[a0 + a2]
                        t1 = mem64[stack + frame.ndir]
                        mem64[t1 + a2] = t0
                        a1 += 1
                    end
                    t1 = mem64[stack + frame.ndir]
                    mem64[state + defs.State.types] = t1
                end
                movi @a0, defs.TYPE_PAGE_BYTES
                invoke hsys.alloc
                t1 = mem64[state + defs.State.types]
                t0 = mem64[stack + frame.pidx]
                t0 <<= 3
                mem64[t1 + t0] = r0
                t1 = mem64[state + defs.State.type_cap]
                movi @t0, defs.TYPE_PAGE_CNT
                t1 += t0
                mem64[state + defs.State.type_cap] = t1
            end
            t1 := s_id
            t1 += 1
            mem64[state + defs.State.type_cnt] = t1
            a0 := s_id
            invoke type_ptr
            t0 := r0
            t1 = 0
            mem64[t0 + 0] = t1
            mem64[t0 + 8] = t1
            mem64[t0 + 16] = t1
            mem64[t0 + 24] = t1
            mem32[t0 + defs.TypeDesc.kind] = s_kind:32
            mem32[t0 + defs.TypeDesc.size] = s_size:32
            mem32[t0 + defs.TypeDesc.align] = s_align:32
            r0 := s_id
        .ret:
        end
        ret
    end

// type_ht_hash(kind: arg0, elem: arg1, count: arg2, params_ptr: arg3) -> hash: ret0
type_ht_hash:
	do
		let kind @ abi.arg0, elem @ abi.arg1, cnt @ abi.arg2, pptr @ abi.arg3, r0 @ abi.ret0
		let h @ abi.t0, prime @ abi.t1, i @ abi.arg4
		movi @h, 0x811c9dc5
		movi @prime, 0x01000193
		h ~= kind
		h *= prime
		h ~= elem
		h *= prime
		h ~= cnt
		h *= prime
		if kind == defs.TY_FN then
			if pptr ~= 0 then
				i = 0
				while i <u cnt do
					r0:32 = mem32[pptr + i * 4]
					h ~= r0
					h *= prime
					i += 1
				end
			end
		end
		r0 := h
		r0 >>= 16
		h ~= r0
		r0 := h
		ret
	end

// type_ht_insert(tid: arg0) — inserts interned TypeDesc tid into open-addressed State.type_ht_ptr
type_ht_insert:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_tid @ abi.s0, s_old @ abi.s1, s_new @ abi.s2, s_i @ abi.s3, s_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(old_cap: u64, new_cap: u64), align 16
			s_tid := a0
			if s_tid == 0 then
				goto .ret
			end
			t0 = mem64[state + defs.State.type_ht_ptr]
			if t0 == 0 then
				a0 = 1024
				invoke hsys.alloc
				if r0 == 0 then
					goto .ret
				end
				mem64[state + defs.State.type_ht_ptr] = r0
				t0 = 256
				mem64[state + defs.State.type_ht_cap] = t0
				t0 = 0
				mem64[state + defs.State.type_ht_cnt] = t0
			else
				t0 = mem64[state + defs.State.type_ht_cnt]
				t0 <<= 1
				t1 = mem64[state + defs.State.type_ht_cap]
				if t0 >=u t1 then
					mem64[stack + frame.old_cap] = t1
					t1 <<= 1
					mem64[stack + frame.new_cap] = t1
					a0 := t1
					a0 <<= 2
					invoke hsys.alloc
					if r0 == 0 then
						goto .ret
					end
					s_new := r0
					s_old = mem64[state + defs.State.type_ht_ptr]
					s_mask = mem64[stack + frame.new_cap]
					s_mask -= 1
					s_i = 0
				.rehash_lp:
					t0 = mem64[stack + frame.old_cap]
					if s_i >=u t0 then
						goto .rehash_done
					end
					a5:32 = mem32[s_old + s_i * 4]
					if a5 ~= 0 then
						a0 := a5
						invoke type_ptr
						t1 := r0
						a0:32 = mem32[t1 + defs.TypeDesc.kind]
						a1:32 = mem32[t1 + defs.TypeDesc.elem]
						a2:32 = mem32[t1 + defs.TypeDesc.count]
						a3 = mem64[t1 + defs.TypeDesc.name_ptr]
						invoke type_ht_hash
						t0 := r0
						t0 &= s_mask
					.rprobe_lp:
						t1:32 = mem32[s_new + t0 * 4]
						if t1 == 0 then
							mem32[s_new + t0 * 4] = a5:32
							goto .rprobe_done
						end
						t0 += 1
						t0 &= s_mask
						goto .rprobe_lp
					.rprobe_done:
					end
					s_i += 1
					goto .rehash_lp
				.rehash_done:
					mem64[state + defs.State.type_ht_ptr] = s_new
					t0 = mem64[stack + frame.new_cap]
					mem64[state + defs.State.type_ht_cap] = t0
				end
			end
			a0 := s_tid
			invoke type_ptr
			t1 := r0
			a0:32 = mem32[t1 + defs.TypeDesc.kind]
			a1:32 = mem32[t1 + defs.TypeDesc.elem]
			a2:32 = mem32[t1 + defs.TypeDesc.count]
			a3 = mem64[t1 + defs.TypeDesc.name_ptr]
			invoke type_ht_hash
			s_new = mem64[state + defs.State.type_ht_ptr]
			s_mask = mem64[state + defs.State.type_ht_cap]
			s_mask -= 1
			t0 := r0
			t0 &= s_mask
		.ins_lp:
			t1:32 = mem32[s_new + t0 * 4]
			if t1 == 0 then
				mem32[s_new + t0 * 4] = s_tid:32
				goto .ins_done
			end
			t0 += 1
			t0 &= s_mask
			goto .ins_lp
		.ins_done:
			t0 = mem64[state + defs.State.type_ht_cnt]
			t0 += 1
			mem64[state + defs.State.type_ht_cnt] = t0
		.ret:
		end
		ret
	end

// intern_ptr_type(elem_tid: arg0, is_const: arg1, line: arg2) -> tid: ret0
intern_ptr_type:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_elem @ abi.s0, s_kind @ abi.s1, s_line @ abi.s2, s_ht @ abi.s3, s_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_elem := a0
			if a1 ~= 0 then
				s_kind = defs.TY_CONST_PTR
				if s_elem == defs.TY_ID_U8 then
					r0 = mem64[state + defs.State.ty_const_u8_ptr]
					if r0 ~= 0 then
						goto .ret
					end
				end
			else
				s_kind = defs.TY_PTR
			end
			s_line := a2
			s_ht = mem64[state + defs.State.type_ht_ptr]
			if s_ht ~= 0 then
				a0 := s_kind
				a1 := s_elem
				a2 = 0
				a3 = 0
				invoke type_ht_hash
				s_mask = mem64[state + defs.State.type_ht_cap]
				s_mask -= 1
				a3 := r0
				a3 &= s_mask
			.probe_lp:
				a4:32 = mem32[s_ht + a3 * 4]
				if a4 == 0 then
					goto .probe_miss
				end
				a0 := a4
				invoke type_ptr
				t0:32 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == s_kind then
					t1:32 = mem32[r0 + defs.TypeDesc.elem]
					if t1 == s_elem then
						r0 := a4
						goto .ret
					end
				end
				a3 += 1
				a3 &= s_mask
				goto .probe_lp
			.probe_miss:
			end
			a0 := s_kind
			a1 = 8
			a2 = 8
			a3 := s_line
			invoke alloc_type
			s_ht := r0
			if s_ht ~= 0 then
				a0 := s_ht
				invoke type_ptr
				mem32[r0 + defs.TypeDesc.elem] = s_elem:32
				a0 := s_ht
				invoke type_ht_insert
			end
			r0 := s_ht
		.ret:
		end
		ret
	end

// intern_array_type(elem_tid: arg0, count: arg1, line: arg2) -> tid: ret0
intern_array_type:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_elem @ abi.s0, s_cnt @ abi.s1, s_line @ abi.s2, s_ht @ abi.s3, s_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_elem := a0
			s_cnt := a1
			s_line := a2
			if s_elem == defs.TY_ID_ERROR then
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			movi @t0, 0xffffffff
			if s_cnt == 0 then
				a0 := s_line
				addr.near @a1, m_bad_arr_len
				invoke hsys.diag_err
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			if s_cnt >u t0 then
				a0 := s_line
				addr.near @a1, m_bad_arr_len
				invoke hsys.diag_err
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			s_ht = mem64[state + defs.State.type_ht_ptr]
			if s_ht ~= 0 then
				a0 = defs.TY_ARRAY
				a1 := s_elem
				a2 := s_cnt
				a3 = 0
				invoke type_ht_hash
				s_mask = mem64[state + defs.State.type_ht_cap]
				s_mask -= 1
				a3 := r0
				a3 &= s_mask
			.probe_lp:
				a4:32 = mem32[s_ht + a3 * 4]
				if a4 == 0 then
					goto .probe_miss
				end
				a0 := a4
				invoke type_ptr
				t0:32 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_ARRAY then
					t1:32 = mem32[r0 + defs.TypeDesc.elem]
					if t1 == s_elem then
						t1:32 = mem32[r0 + defs.TypeDesc.count]
						if t1 == s_cnt then
							r0 := a4
							goto .ret
						end
					end
				end
				a3 += 1
				a3 &= s_mask
				goto .probe_lp
			.probe_miss:
			end
			a0 := s_elem
			invoke type_ptr
			t0:32 = mem32[r0 + defs.TypeDesc.size]
			t1:32 = mem32[r0 + defs.TypeDesc.align]
			if t1 == 0 then
				t1 = 1
			end
			t0 *= s_cnt
			movi @a0, 0xffffffff
			if t0 >u a0 then
				a0 := s_line
				addr.near @a1, m_arr_ovf
				invoke hsys.diag_err
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			a0 = defs.TY_ARRAY
			a1 := t0
			a2 := t1
			a3 := s_line
			invoke alloc_type
			s_ht := r0
			if s_ht ~= 0 then
				a0 := s_ht
				invoke type_ptr
				mem32[r0 + defs.TypeDesc.elem] = s_elem:32
				mem32[r0 + defs.TypeDesc.count] = s_cnt:32
				a0 := s_elem
				invoke type_ptr
				t0:32 = mem32[r0 + defs.TypeDesc.kind]
				t1:32 = mem32[r0 + defs.TypeDesc.size]
				if t0 == defs.TY_STRUCT then
					if t1 == 0 then
						goto .skip_ht_ins
					end
				end
				a0 := s_ht
				invoke type_ht_insert
			.skip_ht_ins:
			end
			r0 := s_ht
		.ret:
		end
		ret
	end

// intern_fn_type(params_ptr: arg0, param_cnt: arg1, ret_tid: arg2, line: arg3, ret2_tid: arg4) -> tid: ret0
intern_fn_type:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_pptr @ abi.s0, s_pcnt @ abi.s1, s_ret @ abi.s2, s_ht @ abi.s3, s_mask @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, copy: u64, ret2: u64), align 16
			s_pptr := a0
			s_pcnt := a1
			s_ret := a2
			mem64[stack + frame.line] = a3
			mem64[stack + frame.ret2] = a4
			s_ht = mem64[state + defs.State.type_ht_ptr]
			if s_ht ~= 0 then
				a0 = defs.TY_FN
				a1 := s_ret
				a2 := s_pcnt
				a3 := s_pptr
				invoke type_ht_hash
				s_mask = mem64[state + defs.State.type_ht_cap]
				s_mask -= 1
				a5 := r0
				a5 &= s_mask
			.probe_lp:
				a4:32 = mem32[s_ht + a5 * 4]
				if a4 == 0 then
					goto .probe_miss
				end
				a0 := a4
				invoke type_ptr
				t0:32 = mem32[r0 + defs.TypeDesc.kind]
				if t0 == defs.TY_FN then
					t1:32 = mem32[r0 + defs.TypeDesc.elem]
					if t1 == s_ret then
						a1 = mem64[r0 + defs.TypeDesc.name_ptr]
						t1:32 = mem32[a1 + defs.FN_RET2]
						t0 = mem64[stack + frame.ret2]
						if t1 == t0 then
							t1:32 = mem32[r0 + defs.TypeDesc.count]
							if t1 == s_pcnt then
								a2 = 0
								a3 = 1
								while a2 <u s_pcnt do
									t0:32 = mem32[a1 + a2 * 4]
									t1:32 = mem32[s_pptr + a2 * 4]
									if t0 ~= t1 then
										a3 = 0
										break
									end
									a2 += 1
								end
								if a3 ~= 0 then
									r0 := a4
									goto .ret
								end
							end
						end
					end
				end
				a5 += 1
				a5 &= s_mask
				goto .probe_lp
			.probe_miss:
			end
			a0 = defs.FN_RET2 + 4
			invoke hsys.alloc
			mem64[stack + frame.copy] = r0
			if r0 ~= 0 then
				a2 = 0
				while a2 <u s_pcnt do
					t0:32 = mem32[s_pptr + a2 * 4]
					mem32[r0 + a2 * 4] = t0:32
					a2 += 1
				end
				t0 = mem64[stack + frame.ret2]
				mem32[r0 + defs.FN_RET2] = t0:32
			end
			a0 = defs.TY_FN
			a1 = 8
			a2 = 8
			a3 = mem64[stack + frame.line]
			invoke alloc_type
			s_ht := r0
			if s_ht ~= 0 then
				a0 := s_ht
				invoke type_ptr
				mem32[r0 + defs.TypeDesc.elem] = s_ret:32
				mem32[r0 + defs.TypeDesc.count] = s_pcnt:32
				mem32[r0 + defs.TypeDesc.sym_id] = s_ht:32
				t0 = mem64[stack + frame.copy]
				mem64[r0 + defs.TypeDesc.name_ptr] = t0
				a0 := s_ht
				invoke type_ht_insert
			end
			r0 := s_ht
		.ret:
		end
		ret
	end

// fn_sym_to_type(fn_sym_id: arg0, line: arg1) -> tid: ret0
fn_sym_to_type:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_sym @ abi.s0, s_line @ abi.s1, s_cur @ abi.s2, s_cnt @ abi.s3, s_ret @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ptids: u32[defs.FN_PARAMS], nxt: u64, ret2: u64), align 16
			s_line := a1
			invoke sym_ptr
			s_sym := r0
			s_ret:32 = mem32[s_sym + defs.Sym.type_id]
			t0:32 = mem32[s_sym + defs.Sym.ret2_type_id]
			mem64[stack + frame.ret2] = t0
			s_cnt = 0
			a0:32 = mem32[s_sym + defs.Sym.node_id]
			if a0 == 0 then
				a0 := s_line
				addr.near @a1, m_fnptr_nosig
				invoke hsys.diag_err
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			t0:32 = mem32[s_sym + defs.Sym.flags]
			movi @t1, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
			t0 &= t1
			if t0 ~= 0 then
				a0 := s_line
				addr.near @a1, m_fnptr_pin
				invoke hsys.diag_err
				r0 = defs.TY_ID_ERROR
				goto .ret
			end
			a0:32 = mem32[s_sym + defs.Sym.node_id]
			if a0 ~= 0 then
				invoke parser.node_ptr
				s_cur:32 = mem32[r0 + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					t1 := r0
					t0:32 = mem32[t1 + defs.AstNode.next]
					mem64[stack + frame.nxt] = t0
					if s_cnt <u defs.FN_PARAMS then
						t0:32 = mem32[t1 + defs.AstNode.type_id]
						if t0 == 0 then
							a0:32 = mem32[t1 + defs.AstNode.a]
							invoke resolve_type
							t0 := r0
						end
						addr_stack @a0, frame.ptids
						mem32[a0 + s_cnt * 4] = t0:32
						s_cnt += 1
					else
						a0 := s_line
						addr.near @a1, m_c_args
						invoke hsys.diag_err
						r0 = defs.TY_ID_ERROR
						goto .ret
					end
					s_cur = mem64[stack + frame.nxt]
				end
			end
			if s_cnt >u 6 then
				t0 = mem32[s_sym + defs.Sym.flags]
				t0 &= defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C
				if t0 == 0 then
					a0 := s_line
					addr.near @a1, m_callback_args
					invoke hsys.diag_err
					r0 = defs.TY_ID_ERROR
					goto .ret
				end
			end
			addr_stack @a0, frame.ptids
			a1 := s_cnt
			a2 := s_ret
			a3 := s_line
			a4 = mem64[stack + frame.ret2]
			invoke intern_fn_type
		.ret:
		end
		ret
	end

// alloc_sym(kind: arg0, scope: arg1, name_ptr: arg2, name_len: arg3, line: arg4) -> sym_id: ret0
alloc_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_kind @ abi.s0, s_scope @ abi.s1, s_ptr @ abi.s2, s_len @ abi.s3, s_line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sid: u64, pidx: u64, ndir: u64), align 16
            s_kind := a0
            s_scope := a1
            s_ptr := a2
            s_len := a3
            s_line := a4
            t0 = mem64[state + defs.State.sym_cnt]
            movi @t1, 0xffffffff
            if t0 >=u t1 then
                a0 := s_line
                addr.near @a1, m_sym_oom
                invoke hsys.diag_err
                r0 = 0
                goto .ret
            end
            mem64[stack + frame.sid] = t0
            t1 = mem64[state + defs.State.sym_cap]
            if t0 >=u t1 then
                t0 := t1
                t0 >>= defs.SYM_PAGE_SHIFT
                mem64[stack + frame.pidx] = t0
                t1 = mem64[state + defs.State.sym_page_cap]
                if t0 >=u t1 then
                    a0 := t1
                    a0 <<= 1
                    mem64[state + defs.State.sym_page_cap] = a0
                    a0 <<= 3
                    invoke hsys.alloc
                    mem64[stack + frame.ndir] = r0
                    a0 = mem64[state + defs.State.syms]
                    a1 = 0
                    a3 = mem64[stack + frame.pidx]
                    while a1 <u a3 do
                        a2 := a1
                        a2 <<= 3
                        t0 = mem64[a0 + a2]
                        t1 = mem64[stack + frame.ndir]
                        mem64[t1 + a2] = t0
                        a1 += 1
                    end
                    t1 = mem64[stack + frame.ndir]
                    mem64[state + defs.State.syms] = t1
                end
                movi @a0, defs.SYM_PAGE_BYTES
                invoke hsys.alloc
                t1 = mem64[state + defs.State.syms]
                t0 = mem64[stack + frame.pidx]
                t0 <<= 3
                mem64[t1 + t0] = r0
                t1 = mem64[state + defs.State.sym_cap]
                movi @t0, defs.SYM_PAGE_CNT
                t1 += t0
                mem64[state + defs.State.sym_cap] = t1
            end
            t0 = mem64[stack + frame.sid]
            t1 := t0
            t1 += 1
            mem64[state + defs.State.sym_cnt] = t1
            a0 := t0
            invoke sym_ptr
            t0 := r0
            t1 = 0
            mem64[t0 + 0] = t1
            mem64[t0 + 8] = t1
            mem64[t0 + 16] = t1
            mem64[t0 + 24] = t1
            mem64[t0 + 32] = t1
            mem64[t0 + 40] = t1
            mem64[t0 + 48] = t1
            mem64[t0 + 56] = t1
            mem32[t0 + defs.Sym.kind] = s_kind:32
            mem32[t0 + defs.Sym.scope] = s_scope:32
            mem64[t0 + defs.Sym.name_ptr] = s_ptr
            mem64[t0 + defs.Sym.name_len] = s_len
			// Insert lexical symbols at head of sym_ht[hash(name) & mask] (skip closed/module-member scopes!)
			movi @t1, SCOPE_CLOSED
			if s_scope ~= t1 then
				if s_kind ~= defs.SYMK_FIELD then
					if s_kind ~= defs.SYMK_IMPORT_FUNC then
						if s_kind ~= defs.SYMK_ENUM_VAR then
							if s_kind ~= defs.SYMK_METHOD then
								s_scope := t0
								t1 = mem64[state + defs.State.sym_ht_cap]
								if t1 == 0 then
									movi @t1, defs.SYM_HT_BUCKETS
									mem64[state + defs.State.sym_ht_cap] = t1
								end
								t0 = mem64[state + defs.State.sym_ht_cnt]
								t0 += 1
								mem64[state + defs.State.sym_ht_cnt] = t0
								t0 <<= 1
								if t0 >=u t1 then
									invoke grow_sym_ht
								end
								a0 := s_ptr
								a1 := s_len
								invoke hash_ident
								t0 := r0
								invoke sym_ht_mask
								t0 &= r0
								t0 <<= 3
								t1 = mem64[state + defs.State.sym_ht]
								t0 += t1
								t1 = mem64[t0]
								mem32[s_scope + defs.Sym.next_field] = t1:32
								t1 = mem64[stack + frame.sid]
								mem64[t0] = t1
							end
						end
					end
				end
			end
            r0 = mem64[stack + frame.sid]
        .ret:
        end
        ret
    end

// lookup_sym(name_ptr: arg0, name_len: arg1) -> sym_id: ret0 (0 if not found)
lookup_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2, s_sp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			s_ptr := a0
			s_len := a1
			invoke hash_ident
			t0 := r0
			invoke sym_ht_mask
			t0 &= r0
			t0 <<= 3
			t1 = mem64[state + defs.State.sym_ht]
			t0 += t1
			s_cur = mem64[t0]
        .loop:
            if s_cur == 0 then
                // Check enclosing namespace siblings before returning 0
                t0 = mem64[state + defs.State.cur_ns_sym]
                if t0 ~= 0 then
                    a0 := t0
                    a1 := s_ptr
                    a2 := s_len
                    invoke interop.lookup_mod_member
                    goto .ret
                end
                r0 = 0
                goto .ret
            end
            a0 := s_cur
            invoke sym_ptr
            s_sp := r0
            t1 = mem64[s_sp + defs.Sym.name_len]
            if t1 == s_len then
                a0 := s_ptr
                a1 := s_len
                a2 = mem64[s_sp + defs.Sym.name_ptr]
                a3 := t1
                invoke hsys.streq_slice
                if r0 ~= 0 then
                    // If this hit is a scope-0 global and we are inside a namespace,
                    // check namespace siblings first so siblings shadow globals.
                    t0:32 = mem32[s_sp + defs.Sym.scope]
                    if t0 == 0 then
                        t1 = mem64[state + defs.State.cur_ns_sym]
                        if t1 ~= 0 then
                            a0 := t1
                            a1 := s_ptr
                            a2 := s_len
                            invoke interop.lookup_mod_member
                            if r0 ~= 0 then
                                goto .ret
                            end
                        end
                    end
                    r0 := s_cur
                    goto .ret
                end
            end
            s_cur:32 = mem32[s_sp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// lookup_sym_in_scope(name_ptr: arg0, name_len: arg1, scope: arg2) -> sym_id: ret0
lookup_sym_in_scope:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ptr @ abi.s0, s_len @ abi.s1, s_scope @ abi.s2, s_cur @ abi.s3, s_sp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_ptr := a0
			s_len := a1
			s_scope := a2
			invoke hash_ident
			t0 := r0
			invoke sym_ht_mask
			t0 &= r0
			t0 <<= 3
			t1 = mem64[state + defs.State.sym_ht]
			t0 += t1
			s_cur = mem64[t0]
        .loop:
            if s_cur == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_cur
            invoke sym_ptr
            s_sp := r0
            t0:32 = mem32[s_sp + defs.Sym.scope]
            if t0 <u s_scope then
                r0 = 0
                goto .ret
            end
            if t0 == s_scope then
                t1 = mem64[s_sp + defs.Sym.name_len]
                if t1 == s_len then
                    a0 := s_ptr
                    a1 := s_len
                    a2 = mem64[s_sp + defs.Sym.name_ptr]
                    a3 := t1
                    invoke hsys.streq_slice
                    if r0 ~= 0 then
                        r0 := s_cur
                        goto .ret
                    end
                end
            end
            s_cur:32 = mem32[s_sp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// lookup_field(struct_tid: arg0, name_ptr: arg1, name_len: arg2) -> field_sym_id: ret0
lookup_field:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2, s_sp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ptr := a1
            s_len := a2
            invoke type_ptr
            s_cur:32 = mem32[r0 + defs.TypeDesc.elem]
        .loop:
            if s_cur == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_cur
            invoke sym_ptr
            s_sp := r0
            a0 := s_ptr
            a1 := s_len
            a2 = mem64[s_sp + defs.Sym.name_ptr]
            a3 = mem64[s_sp + defs.Sym.name_len]
            invoke hsys.streq_slice
            if r0 ~= 0 then
                r0 := s_cur
                goto .ret
            end
            s_cur:32 = mem32[s_sp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// lookup_method(owner_sym_id: arg0, name_ptr: arg1, name_len: arg2) -> method_sym_id: ret0
lookup_method:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let s_ptr @ abi.s0, s_len @ abi.s1, s_cur @ abi.s2, s_sp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_ptr := a1
            s_len := a2
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            invoke sym_ptr
            s_cur = mem64[r0 + defs.Sym.val]
        .loop:
            if s_cur == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_cur
            invoke sym_ptr
            s_sp := r0
            a0 := s_ptr
            a1 := s_len
            a2 = mem64[s_sp + defs.Sym.name_ptr]
            a3 = mem64[s_sp + defs.Sym.name_len]
            invoke hsys.streq_slice
            if r0 ~= 0 then
                r0 := s_cur
                goto .ret
            end
            s_cur:32 = mem32[s_sp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// ---- Type Resolution & Constant Evaluation ----

// resolve_prim_name(ptr: arg0, len: arg1) -> tid: ret0 (0 if not primitive)
resolve_prim_name:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_ptr @ abi.s0, s_len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_len := a1

            if s_len <u 2 then
                r0 = 0
                goto .ret
            end
            if s_len >u 5 then
                r0 = 0
                goto .ret
            end
            t0 = mem8[s_ptr]
            if t0 == 'u' then
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u16x8
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U16X8
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u64
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U64
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u32
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U32
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u8
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U8
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u16
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U16
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_usize
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_USIZE
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u32x2
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U32X2
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u32x3
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U32X3
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u32x4
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U32X4
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u8x16
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U8X16
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_u8x32
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_U8X32
                    goto .ret
                end
                r0 = 0
                goto .ret
            end
            if t0 == 'i' then
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i16x8
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I16X8
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i64x2
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I64X2
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i64
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I64
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i32
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I32
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i8
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I8
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i16
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I16
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_isize
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_ISIZE
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i32x2
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I32X2
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i32x3
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I32X3
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_i32x4
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_I32X4
                    goto .ret
                end
                r0 = 0
                goto .ret
            end
            if t0 == 'b' then
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_bool
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_BOOL
                    goto .ret
                end
                r0 = 0
                goto .ret
            end
            if t0 == 'f' then
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f64x2
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F64X2
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f64
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F64
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f32
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F32
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f32x2
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F32X2
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f32x3
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F32X3
                    goto .ret
                end
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, t_f32x4
                invoke hsys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.TY_ID_F32X4
                    goto .ret
                end
                r0 = 0
                goto .ret
            end
            r0 = 0
        .ret:
        end
        ret
    end

// Intern mutable and const spans by element, retaining the normal type-hash behavior.
intern_span_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_elem @ abi.s0, s_kind @ abi.s1, s_line @ abi.s2, s_id @ abi.s3, s_ht @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_elem := a0
            s_kind = defs.TY_SPAN
            if a1 ~= 0 then
                s_kind = defs.TY_CONST_SPAN
            end
            s_line := a2
            s_ht = mem64[state + defs.State.type_ht_ptr]
            if s_ht ~= 0 then
                a0 := s_kind
                a1 := s_elem
                a2 = 0
                a3 = 0
                invoke type_ht_hash
                a3 = mem64[state + defs.State.type_ht_cap]
                a3 -= 1
                a4 := r0
                a4 &= a3
            .probe:
                t0:32 = mem32[s_ht + a4 * 4]
                if t0 == 0 then
                    goto .new
                end
                a0 := t0
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == s_kind then
                    t1:32 = mem32[r0 + defs.TypeDesc.elem]
                    if t1 == s_elem then
                        r0:32 = mem32[s_ht + a4 * 4]
                        goto .ret
                    end
                end
                a4 += 1
                a4 &= a3
                goto .probe
            end
            s_id = defs.TY_FIRST_USER
        .loop:
            t0 = mem64[state + defs.State.type_cnt]
            if s_id >=u t0 then
                goto .new
            end
            a0 := s_id
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == s_kind then
                t1:32 = mem32[r0 + defs.TypeDesc.elem]
                if t1 == s_elem then
                    r0 := s_id
                    goto .ret
                end
            end
            s_id += 1
            goto .loop
        .new:
            a0 := s_kind
            a1 = 16
            a2 = 8
            a3 := s_line
            invoke alloc_type
            s_id := r0
            if s_id ~= 0 then
                a0 := s_id
                invoke type_ptr
                mem32[r0 + defs.TypeDesc.elem] = s_elem:32
                a0 := s_id
                invoke type_ht_insert
            end
            r0 := s_id
        .ret:
        end
        ret
    end

// Unwrap nominal wrappers while preserving the original type ID if it is not distinct.
unwrap_distinct:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_tid @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_tid := a0
        .loop:
            if s_tid == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_tid
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 ~= defs.TY_DISTINCT then
                r0 := s_tid
                goto .ret
            end
            t1:32 = mem32[r0 + defs.TypeDesc.elem]
            if t1 == 0 then
                r0 := s_tid
                goto .ret
            end
            if t1 == s_tid then
                r0 := s_tid
                goto .ret
            end
            s_tid := t1
            goto .loop
        .ret:
        end
        ret
    end

is_span_type:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        frame save abi.lr, align 16
            invoke unwrap_distinct
            if r0 == 0 then
                goto .ret
            end
            a0 := r0
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            r0 = 0
            if t0 == defs.TY_SPAN then
                r0 = 1
            elseif t0 == defs.TY_CONST_SPAN then
                r0 = 1
            end
        .ret:
        end
        ret
    end

// integer_limit(tid, name, len) -> value, found
integer_limit:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_tid @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_maximum @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_tid := a0
            s_ptr := a1
            s_len := a2
            if s_tid <u defs.TY_ID_U8 then
                goto .none
            end
            if s_tid >u defs.TY_ID_ISIZE then
                goto .none
            end
            a0 := s_ptr
            a1 := s_len
            addr.near @a2, s_max
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                s_maximum = 1
            else
                a0 := s_ptr
                a1 := s_len
                addr.near @a2, s_min
                invoke hsys.streq_cstr
                if r0 == 0 then
                    goto .none
                end
                s_maximum = 0
            end
            r1 = 1
            if s_maximum == 0 then
                r0 = 0
                if s_tid >=u defs.TY_ID_I8 then
                    if s_tid <=u defs.TY_ID_I64 then
                        goto .signed
                    end
                    if s_tid == defs.TY_ID_ISIZE then
                        goto .signed
                    end
                end
                goto .ret
            end
            if s_tid >=u defs.TY_ID_I8 then
                if s_tid <=u defs.TY_ID_I64 then
                    goto .signed
                end
                if s_tid == defs.TY_ID_ISIZE then
                    goto .signed
                end
            end
            t0 = 0
            goto .width
        .signed:
            t0 = 1
        .width:
            t1 = 8
            if s_tid == defs.TY_ID_U16 then
                t1 = 16
            elseif s_tid == defs.TY_ID_U32 then
                t1 = 32
            elseif s_tid == defs.TY_ID_U64 then
                t1 = 64
            elseif s_tid == defs.TY_ID_USIZE then
                t1 = 64
            elseif s_tid == defs.TY_ID_I16 then
                t1 = 16
            elseif s_tid == defs.TY_ID_I32 then
                t1 = 32
            elseif s_tid == defs.TY_ID_I64 then
                t1 = 64
            elseif s_tid == defs.TY_ID_ISIZE then
                t1 = 64
            end
            if t0 ~= 0 then
                t1 -= 1
            end
            r0 = 0
            r0 = ~r0
            if t1 <u 64 then
                t0 = 1
                t0 <<= t1
                t0 -= 1
                r0 := t0
            end
            if s_tid >=u defs.TY_ID_I8 then
                if s_tid <=u defs.TY_ID_I64 then
                    goto .finish_signed
                end
                if s_tid == defs.TY_ID_ISIZE then
                    goto .finish_signed
                end
            end
            goto .ret
        .finish_signed:
            if s_maximum == 0 then
                r0 += 1
                r0 = ~r0
                r0 += 1
            end
            goto .ret
        .none:
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ABI bits 0..5 correspond to ABI 1..6; generic arms cover all three ABIs of their ISA.
asm_target_mask:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = 0
        if a0 == defs.ASM_TGT_X86_64 then
            t0 = 42
        elseif a0 == defs.ASM_TGT_AARCH64 then
            t0 = 21
        elseif a0 == defs.ASM_TGT_SYSV_X64 then
            t0 = 2
        elseif a0 == defs.ASM_TGT_WIN64_X64 then
            t0 = 8
        elseif a0 == defs.ASM_TGT_DARWIN_X64 then
            t0 = 32
        elseif a0 == defs.ASM_TGT_AAPCS64 then
            t0 = 1
        elseif a0 == defs.ASM_TGT_WIN64_A64 then
            t0 = 16
        elseif a0 == defs.ASM_TGT_DARWIN_A64 then
            t0 = 4
        end
        r0 := t0
        ret
    end

// Only a final standalone ret is evidence of termination, not arbitrary raw code.
contract check_asm_payload
	inputs abi.arg0, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
check_asm_payload:
	do
		let node @ abi.arg0, p @ abi.arg1, limit @ abi.arg2, fresh @ abi.arg3, status @ abi.arg4
		let c @ abi.t0, tmp @ abi.t1, rv @ abi.ret0
		p = mem64[node + defs.AstNode.ptr]
		limit = mem64[node + defs.AstNode.len]
		limit += p
		fresh = 1
		status = 0
		while p <u limit do
			c = mem8[p]
			p += 1
			match c
			when 9, 13, 32 then
				continue
			when 10 then
				fresh = 1
				continue
			when 34, 39 then
				status = 1
				fresh = 0
				while p <u limit do
					tmp = mem8[p]
					p += 1
					if tmp == c then
						break
					elseif tmp == 92 then
						if p <u limit then
							p += 1
						end
					end
				end
				continue
			when 35, 59 goto .line_comment
			when 47 then
				if p <u limit then
					tmp = mem8[p]
					if tmp == 47 then
					.line_comment:
						while p <u limit do
							c = mem8[p]
							p += 1
							if c == 10 then
								break
							end
						end
						fresh = 1
						continue
					elseif tmp == 42 then
						p += 1
						while p <u limit do
							c = mem8[p]
							p += 1
							if c == 10 then
								fresh = 1
							elseif c == 42 then
								if p <u limit then
									tmp = mem8[p]
									if tmp == 47 then
										p += 1
										goto .comment_closed
									end
								end
							end
						end
						status = 1
						addr.near @p, m_unclosed_asm_comment
						goto .invalid
					.comment_closed:
						continue
					end
				end
			end
			status = 1
			if fresh ~= 0 then
				fresh = 0
				if c == 114 then
					tmp := limit
					tmp -= p
					if tmp >=u 2 then
						tmp = mem8[p]
						if tmp == 101 then // 'e'
							tmp = mem8[p + 1]
							if tmp == 116 then // 't'
								p += 2
								status = 2
							end
						end
					end
				end
			end
		end
		if status == 0 then
			addr.near @p, m_empty_asm
		.invalid:
			frame save abi.lr, align 16
				node = mem32[node + defs.AstNode.line]
				invoke hsys.diag_err
			end
			rv = 0
		else
			rv := status
			rv -= 1
		end
		ret
	end

asm_pin_check:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_end @ abi.s1, s_start @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_p := a0
            s_end := a0
            s_end += a1
        .scan:
            if s_p >=u s_end then
                goto .none
            end
            t0 = mem8[s_p]
            if t0 >=u 'a' then
                if t0 <=u 'z' then
                    goto .word
                end
            end
            if t0 >=u 'A' then
                if t0 <=u 'Z' then
                    goto .word
                end
            end
            if t0 == '_' then
                goto .word
            end
            if t0 >=u '0' then
                if t0 <=u '9' then
                    goto .word
                end
            end
            s_p += 1
            goto .scan
        .word:
            s_start := s_p
            s_p += 1
        .word_loop:
            if s_p >=u s_end then
                goto .word_done
            end
            t0 = mem8[s_p]
            if t0 >=u 'a' then
                if t0 <=u 'z' then
                    goto .word_more
                end
            end
            if t0 >=u 'A' then
                if t0 <=u 'Z' then
                    goto .word_more
                end
            end
            if t0 >=u '0' then
                if t0 <=u '9' then
                    goto .word_more
                end
            end
            if t0 == '_' then
                goto .word_more
            end
            if t0 == '.' then
                goto .word_more
            end
            goto .word_done
        .word_more:
            s_p += 1
            goto .word_loop
        .word_done:
            t0 := s_p
            t0 -= s_start
            if t0 == 3 then
                t1 = mem8[s_start]
                if t1 == 'r' then
                    t1 = mem8[s_start + 1]
                    if t1 == '1' then
                        t1 = mem8[s_start + 2]
                        if t1 == '5' then
                            goto .found
                        end
                    end
                end
                t1 = mem8[s_start]
                if t1 == 'x' then
                    t1 = mem8[s_start + 1]
                    if t1 == '2' then
                        t1 = mem8[s_start + 2]
                        if t1 == '8' then
                            goto .found
                        end
                    end
                end
            end
            if t0 == 4 then
                t1 = mem8[s_start]
                if t1 == 'r' then
                    t1 = mem8[s_start + 1]
                    if t1 == '1' then
                        t1 = mem8[s_start + 2]
                        if t1 == '5' then
                            t1 = mem8[s_start + 3]
                            if t1 == 'd' then
                                goto .yes
                            elseif t1 == 'w' then
                                goto .yes
                            elseif t1 == 'b' then
                                goto .yes
                            end
                        end
                    end
                end
            end
            if t0 == 3 then
                t1 = mem8[s_start]
                if t1 == 'w' then
                    t1 = mem8[s_start + 1]
                    if t1 == '2' then
                        t1 = mem8[s_start + 2]
                        if t1 == '8' then
                            goto .yes
                        end
                    end
                end
            end
            if t0 == 6 then
                t1 = mem8[s_start]
                if t1 == 'a' then
                    t1 = mem8[s_start + 1]
                    if t1 == 'b' then
                        t1 = mem8[s_start + 2]
                        if t1 == 'i' then
                            t1 = mem8[s_start + 3]
                            if t1 == '.' then
                                t1 = mem8[s_start + 4]
                                if t1 == 's' then
                                    t1 = mem8[s_start + 5]
                                    if t1 == '5' then
                                        goto .found
                                    end
                                end
                            end
                        end
                    end
                end
            end
            goto .scan
        .found:
        .yes:
            r0 = 1
            goto .ret
        .none:
            r0 = 0
        .ret:
        end
        ret
    end

asm_syscall_check:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_p @ abi.s0, s_end @ abi.s1, s_start @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_p := a0
            s_end := a0
            s_end += a1
        .scan:
            if s_p >=u s_end then
                goto .none
            end
            t0 = mem8[s_p]
            // Skip // line comments
            if t0 == '/' then
                t1 := s_p
                t1 += 1
                if t1 <u s_end then
                    t1 = mem8[t1]
                    if t1 == '/' then
                        s_p += 2
                        while s_p <u s_end do
                            t0 = mem8[s_p]
                            s_p += 1
                            if t0 == 10 then
                                break
                            end
                        end
                        goto .scan
                    end
                end
            end
            if t0 >=u 'a' then
                if t0 <=u 'z' then
                    goto .word
                end
            end
            if t0 >=u 'A' then
                if t0 <=u 'Z' then
                    goto .word
                end
            end
            if t0 == '_' then
                goto .word
            end
            s_p += 1
            goto .scan
        .word:
            s_start := s_p
            s_p += 1
        .word_loop:
            if s_p >=u s_end then
                goto .word_done
            end
            t0 = mem8[s_p]
            if t0 >=u 'a' then
                if t0 <=u 'z' then
                    goto .word_more
                end
            end
            if t0 >=u 'A' then
                if t0 <=u 'Z' then
                    goto .word_more
                end
            end
            if t0 >=u '0' then
                if t0 <=u '9' then
                    goto .word_more
                end
            end
            if t0 == '_' then
                goto .word_more
            end
            goto .word_done
        .word_more:
            s_p += 1
            goto .word_loop
        .word_done:
            a0 := s_start
            a1 := s_p
            a1 -= s_start
            addr.near @a2, s_syscall_ident
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .yes
            end
            a0 := s_start
            a1 := s_p
            a1 -= s_start
            addr.near @a2, s_svc_ident
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .yes
            end
            a0 := s_start
            a1 := s_p
            a1 -= s_start
            addr.near @a2, s_sys_trap_ident
            invoke hsys.streq_cstr
            if r0 ~= 0 then
                goto .yes
            end
            goto .scan
        .yes:
            r0 = 1
            goto .ret
        .none:
            r0 = 0
        .ret:
        end
        ret
    end

// 0xffffffff is the positive-length fact sentinel, not a symbol.
bounds_safe:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        frame save abi.lr, align 16
            movi @t0, 0xffffffff
            if a0 == t0 then
                r0 = 1
                goto .ret
            end
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            invoke sym_ptr
            t0:32 = mem32[r0 + defs.Sym.scope]
            if t0 == 0 then
                r0 = 0
                goto .ret
            end
            t0:32 = mem32[r0 + defs.Sym.flags]
            t0 &= defs.SFLG_ADDR_TAKEN
            r0 = 0
            if t0 == 0 then
                r0 = 1
            end
        .ret:
        end
        ret
    end

bounds_add:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_idx @ abi.s0, s_span @ abi.s1, s_cap @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_idx := a0
            s_span := a1
            r0 = 0
            if s_span == 0 then
                goto .ret
            end
            a0 := s_idx
            invoke bounds_safe
            if r0 == 0 then
                goto .ret
            end
            a0 := s_span
            invoke bounds_safe
            if r0 == 0 then
                goto .ret
            end
            t0 = mem64[state + defs.State.bounds_env_len]
            t1 = mem64[state + defs.State.bounds_env_cap]
            if t0 >=u t1 then
                if t1 == 0 then
                    t1 = 8
                else
                    t1 <<= 1
                end
                s_cap := t1
                a0 := t1
                a0 <<= 3
                invoke hsys.alloc
                if r0 == 0 then
                    goto .ret
                end
                a0 := r0
                t0 = mem64[state + defs.State.bounds_env_ptr]
                t1 = mem64[state + defs.State.bounds_env_len]
                a1 = 0
                while a1 <u t1 do
                    a2 = mem64[t0 + a1 * 8]
                    mem64[a0 + a1 * 8] = a2
                    a1 += 1
                end
                mem64[state + defs.State.bounds_env_ptr] = a0
                mem64[state + defs.State.bounds_env_cap] = s_cap
            end
            t0 = mem64[state + defs.State.bounds_env_ptr]
            t1 = mem64[state + defs.State.bounds_env_len]
            a0 := s_span
            a0 <<= 32
            a0 |= s_idx
            mem64[t0 + t1 * 8] = a0
            t1 += 1
            mem64[state + defs.State.bounds_env_len] = t1
            r0 = 1
        .ret:
        end
        ret
    end

// bounds_fact(expr, mode, line): mode 0 = add upper fact, 1 = inverse guard, 2 = positive length.
bounds_fact:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_n @ abi.s0, s_mode @ abi.s1, s_idx @ abi.s2, s_span @ abi.s3, s_p @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(rhs: u64, cap: u64), align 16
            s_n := a0
            s_mode := a1
            r0 = 0
            if s_n == 0 then
                goto .ret
            end
            a0 := s_n
            invoke parser.node_ptr
            s_p := r0
            t0:32 = mem32[s_p + defs.AstNode.kind]
            if t0 ~= defs.NK_BINARY then
                goto .ret
            end
            t0:32 = mem32[s_p + defs.AstNode.op]
            if s_mode == 1 then
                if t0 ~= defs.OP_GE then
                    goto .ret
                end
            elseif s_mode == 2 then
                if t0 ~= defs.OP_GT then
                    goto .ret
                end
            else
                if t0 ~= defs.OP_LT then
                    goto .ret
                end
            end
            a0:32 = mem32[s_p + defs.AstNode.b]
            if s_mode == 2 then
                a0:32 = mem32[s_p + defs.AstNode.a]
            end
            mem64[stack + frame.rhs] = a0
            invoke parser.node_ptr
            if r0 == 0 then
                goto .ret
            end
            t0:32 = mem32[r0 + defs.AstNode.kind]
            if t0 ~= defs.NK_FIELD then
                goto .ret
            end
            a1 = mem64[r0 + defs.AstNode.len]
            a0 = mem64[r0 + defs.AstNode.ptr]
            addr.near @a2, s_len
            invoke hsys.streq_cstr
            if r0 == 0 then
                goto .ret
            end
            a0 = mem64[stack + frame.rhs]
            invoke parser.node_ptr
            a0:32 = mem32[r0 + defs.AstNode.a]
            invoke parser.node_ptr
            if r0 == 0 then
                goto .ret
            end
            t0:32 = mem32[r0 + defs.AstNode.kind]
            if t0 ~= defs.NK_IDENT then
                goto .ret
            end
            s_span:32 = mem32[r0 + defs.AstNode.d]
            if s_span == 0 then
                goto .ret
            end
            if s_mode == 2 then
                a0:32 = mem32[s_p + defs.AstNode.b]
                invoke parser.node_ptr
                if r0 == 0 then
                    goto .ret
                end
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 ~= defs.NK_INT_LIT then
                    goto .ret
                end
                t0 = mem64[r0 + defs.AstNode.val]
                if t0 ~= 0 then
                    goto .ret
                end
                movi @s_idx, 0xffffffff
            else
                a0:32 = mem32[s_p + defs.AstNode.a]
                invoke parser.node_ptr
                if r0 == 0 then
                    goto .ret
                end
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 ~= defs.NK_IDENT then
                    goto .ret
                end
                s_idx:32 = mem32[r0 + defs.AstNode.d]
            end
            if s_idx == 0 then
                goto .ret
            end
            a0 := s_idx
            a1 := s_span
            invoke bounds_add
        .ret:
        end
        ret
    end

// 0 clears unsafe symbols (calls/asm); indirect writes conservatively clear all facts.
bounds_kill:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_sym @ abi.s0, s_idx @ abi.s1, s_len @ abi.s2, s_ptr @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_sym = 0
            if a0 ~= 0 then
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke lookup_sym
                    s_sym := r0
                    if s_sym == 0 then
                        goto .ret
                    end
                else
                    t0 = 0
                    mem64[state + defs.State.bounds_env_len] = t0
                    goto .ret
                end
            end
            s_idx = 0
            s_len = mem64[state + defs.State.bounds_env_len]
            s_ptr = mem64[state + defs.State.bounds_env_ptr]
        .loop:
            if s_idx >=u s_len then
                goto .ret
            end
            t0 = mem64[s_ptr + s_idx * 8]
            if t0 == 0 then
                goto .next
            end
            if s_sym ~= 0 then
                t1 := t0
                t1 >>= 32
                if t1 == s_sym then
                    goto .remove
                end
                movi @t1, 0xffffffff
                t0 &= t1
                if t0 == s_sym then
                    goto .remove
                end
            else
                t1 := t0
                t1 >>= 32
                a0 := t1
                invoke bounds_safe
                if r0 == 0 then
                    goto .remove
                end
                t0 = mem64[s_ptr + s_idx * 8]
                movi @t1, 0xffffffff
                t0 &= t1
                a0 := t0
                invoke bounds_safe
                if r0 == 0 then
                    goto .remove
                end
            end
            goto .next
        .remove:
            t0 = 0
            mem64[s_ptr + s_idx * 8] = t0
        .next:
            s_idx += 1
            goto .loop
        .ret:
        end
        ret
    end

// Scan a loop body before checking it, so backedges cannot reuse outer facts for mutations.
bounds_scan_list:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let s_cur @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke bounds_scan
            a0 := s_cur
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

bounds_scan:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        let s_n @ abi.s0, s_p @ abi.s1, s_kind @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_n := a0
            if s_n == 0 then
                goto .ret
            end
            t0 = mem64[state + defs.State.node_cnt]
            if s_n >=u t0 then
                goto .ret
            end
            invoke parser.node_ptr
            s_p := r0
            s_kind:32 = mem32[s_p + defs.AstNode.kind]
            if s_kind == defs.NK_FLOAT_LIT then
                goto .ret
            elseif s_kind == defs.NK_INT_LIT then
                goto .ret
            elseif s_kind == defs.NK_BOOL_LIT then
                goto .ret
            elseif s_kind == defs.NK_NIL_LIT then
                goto .ret
            elseif s_kind == defs.NK_STR_LIT then
                goto .ret
            elseif s_kind == defs.NK_IDENT then
                goto .ret
            elseif s_kind == defs.NK_ENUM_DOT then
                goto .ret
            elseif s_kind == defs.NK_BREAK then
                goto .ret
            elseif s_kind == defs.NK_CONTINUE then
                goto .ret
			elseif s_kind == defs.NK_FN_CONTRACT then
				t0 = mem32[s_p + defs.AstNode.op]
				match t0
				when defs.FNC_SECRET, defs.FNC_SECRET_MEM goto .ret
				end
            elseif s_kind == defs.NK_SIZEOF then
                goto .ret
            elseif s_kind == defs.NK_ALIGNOF then
                goto .ret
            elseif s_kind == defs.NK_OFFSETOF then
                goto .ret
            end
            if s_kind == defs.NK_ASSIGN then
                a0:32 = mem32[s_p + defs.AstNode.a]
                invoke bounds_kill
            elseif s_kind == defs.NK_CALL then
                goto .clear
            elseif s_kind == defs.NK_METHOD_CALL then
                goto .clear
			elseif s_kind == defs.NK_RAW_ASM then
				goto .clear
            elseif s_kind == defs.NK_ASM_PORTABLE then
                goto .clear
            elseif s_kind == defs.NK_ASM_TARGET then
            .clear:
                a0 = 0
                invoke bounds_kill
            end
            if s_kind == defs.NK_ASM_PORTABLE then
                goto .asm_out
            elseif s_kind == defs.NK_ASM_TARGET then
            .asm_out:
                a0:32 = mem32[s_p + defs.AstNode.b]
                invoke bounds_scan_list
            elseif s_kind == defs.NK_ASM_BIND then
                t0:32 = mem32[s_p + defs.AstNode.op]
                if t0 == 2 then
                    a0:32 = mem32[s_p + defs.AstNode.a]
                    invoke bounds_kill
                end
            end
            a0:32 = mem32[s_p + defs.AstNode.a]
            if s_kind == defs.NK_BLOCK then
                goto .list
            elseif s_kind == defs.NK_RECORD_LIT then
                goto .list
            elseif s_kind == defs.NK_WHEN_ARM then
                goto .list
            elseif s_kind == defs.NK_ASM_PORTABLE then
                goto .list
            elseif s_kind == defs.NK_ASM_TARGET then
            .list:
                invoke bounds_scan_list
            else
                invoke bounds_scan
            end
            a0:32 = mem32[s_p + defs.AstNode.b]
            if s_kind == defs.NK_CALL then
                goto .list_b
            elseif s_kind == defs.NK_METHOD_CALL then
                goto .list_b
            elseif s_kind == defs.NK_MATCH then
            .list_b:
                invoke bounds_scan_list
            else
                invoke bounds_scan
            end
            if s_kind ~= defs.NK_CALL then
                if s_kind ~= defs.NK_METHOD_CALL then
                    a0:32 = mem32[s_p + defs.AstNode.c]
                    invoke bounds_scan
                end
            end
        .ret:
        end
        ret
    end

bounds_index:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_base @ abi.s0, s_index @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_index := a1
            invoke parser.node_ptr
            if r0 == 0 then
                goto .none
            end
            t0:32 = mem32[r0 + defs.AstNode.kind]
            if t0 ~= defs.NK_IDENT then
                goto .none
            end
            s_base:32 = mem32[r0 + defs.AstNode.d]
            if s_base == 0 then
                goto .none
            end
            a0 := s_index
            invoke parser.node_ptr
            if r0 == 0 then
                goto .none
            end
            t1:32 = mem32[r0 + defs.AstNode.kind]
            if t1 == defs.NK_INT_LIT then
                t1 = mem64[r0 + defs.AstNode.val]
                if t1 ~= 0 then
                    goto .none
                end
                movi @t1, 0xffffffff
            elseif t1 == defs.NK_IDENT then
                t1:32 = mem32[r0 + defs.AstNode.d]
            else
                goto .none
            end
            s_index := t1
            a0 := s_index
            invoke bounds_safe
            if r0 == 0 then
                goto .none
            end
            a0 := s_base
            invoke bounds_safe
            if r0 == 0 then
                goto .none
            end
            t0 := s_base
            t0 <<= 32
            t0 |= s_index
            a0 = mem64[state + defs.State.bounds_env_ptr]
            a1 = mem64[state + defs.State.bounds_env_len]
            while a1 ~= 0 do
                a1 -= 1
                t1 = mem64[a0 + a1 * 8]
                if t1 == t0 then
                    r0 = 1
                    goto .ret
                end
            end
        .none:
            r0 = 0
        .ret:
        end
        ret
    end

// resolve_distinct(alias_sym, line, under_tid) -> nominal tid
resolve_distinct:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_sym @ abi.s0, s_line @ abi.s1, s_under @ abi.s2, s_id @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_sym := a0
            s_line := a1
            s_under := a2
            s_id = defs.TY_FIRST_USER
        .loop:
            t0 = mem64[state + defs.State.type_cnt]
            if s_id >=u t0 then
                goto .new
            end
            a0 := s_id
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.kind]
            if t0 == defs.TY_DISTINCT then
                t1:32 = mem32[r0 + defs.TypeDesc.sym_id]
                if t1 == s_sym then
                    r0 := s_id
                    goto .ret
                end
            end
            s_id += 1
            goto .loop
        .new:
            a0 := s_under
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.size]
            t1:32 = mem32[r0 + defs.TypeDesc.align]
            a0 = defs.TY_DISTINCT
            a1 := t0
            a2 := t1
            a3 := s_line
            invoke alloc_type
            s_id := r0
            if s_id ~= 0 then
                a0 := s_id
                invoke type_ptr
                mem32[r0 + defs.TypeDesc.elem] = s_under:32
                mem32[r0 + defs.TypeDesc.sym_id] = s_sym:32
            end
            r0 := s_id
        .ret:
        end
        ret
    end

// resolve_type(ty_node_id: arg0) -> tid: ret0
resolve_type:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_line @ abi.s3, s_res @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fnp: u32[defs.FN_PARAMS], fnc: u64, fnr: u64, fnr2: u64, fncur: u64, saved_ns: u64, asym: u64), align 16
            s_nid := a0
            if s_nid == 0 then
                r0 = defs.TY_ID_VOID
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            s_line:32 = mem32[s_np + defs.AstNode.line]

            if s_kind == defs.NK_TY_FN then
                t0 = 0
                mem64[stack + frame.fnc] = t0
                t0:32 = mem32[s_np + defs.AstNode.a]
                mem64[stack + frame.fncur] = t0
            .fn_ty_res_lp:
                s_res = mem64[stack + frame.fncur]
                if s_res == 0 then
                    goto .fn_ty_res_dn
                end
                a0 := s_res
                invoke parser.node_ptr
                t1:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.fncur] = t1
                a0 := s_res
                invoke resolve_type
                s_res := r0
                if s_res ~= 0 then
                    if s_res ~= defs.TY_ID_ERROR then
                        a0 := s_res
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        if t0 == defs.TY_STRUCT then
                            a0 := s_line
                            addr.near @a1, m_agg_sig
                            invoke hsys.diag_err
                        elseif t0 == defs.TY_ARRAY then
                            a0 := s_line
                            addr.near @a1, m_agg_sig
                            invoke hsys.diag_err
                        end
                    end
                end
                t0 = mem64[stack + frame.fnc]
                if t0 <u defs.FN_PARAMS then
                    addr_stack @a1, frame.fnp
                    mem32[a1 + t0 * 4] = s_res:32
                    t0 += 1
                    mem64[stack + frame.fnc] = t0
                elseif t0 == defs.FN_PARAMS then
                    a0 := s_line
                    addr.near @a1, m_c_args
                    invoke hsys.diag_err
                    t0 = defs.FN_PARAMS + 1
                    mem64[stack + frame.fnc] = t0
                end
                goto .fn_ty_res_lp
            .fn_ty_res_dn:
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    invoke resolve_type
                    mem64[stack + frame.fnr] = r0
                    if r0 ~= 0 then
                        if r0 ~= defs.TY_ID_ERROR then
                            a0 := r0
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_STRUCT then
                                a0 := s_line
                                addr.near @a1, m_agg_sig
                                invoke hsys.diag_err
                            elseif t0 == defs.TY_ARRAY then
                                a0 := s_line
                                addr.near @a1, m_agg_sig
                                invoke hsys.diag_err
                            end
                            t1 = mem64[stack + frame.fnr]
                            if t1 == defs.TY_ID_U8X32 then
                                a0 := s_line
                                addr.near @a1, m_byte_vec_ret
                                invoke hsys.diag_err
                            end
                        end
                    end
                else
                    t0 = defs.TY_ID_VOID
                    mem64[stack + frame.fnr] = t0
                end
                t0 = 0
                mem64[stack + frame.fnr2] = t0
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    invoke resolve_type
                    mem64[stack + frame.fnr2] = r0
                    if r0 ~= 0 then
                        if r0 ~= defs.TY_ID_ERROR then
                            a0 := r0
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_STRUCT then
                                a0 := s_line
                                addr.near @a1, m_agg_sig
                                invoke hsys.diag_err
                            elseif t0 == defs.TY_ARRAY then
                                a0 := s_line
                                addr.near @a1, m_agg_sig
                                invoke hsys.diag_err
                            end
                            t1 = mem64[stack + frame.fnr2]
                            if t1 == defs.TY_ID_U8X32 then
                                a0 := s_line
                                addr.near @a1, m_byte_vec_ret
                                invoke hsys.diag_err
                            end
                        end
                    end
                    // 2-return callback validation: reject spans and >8B vectors in either return slot
                    a0 = mem64[stack + frame.fnr]
                    if a0 ~= 0 then
                        invoke is_span_type
                        if r0 ~= 0 then
                            goto .fn_ty_span_r2
                        end
                    end
                    a0 = mem64[stack + frame.fnr2]
                    if a0 ~= 0 then
                        invoke is_span_type
                        if r0 ~= 0 then
                        .fn_ty_span_r2:
                            a0 := s_line
                            addr.near @a1, m_span_ret2
                            invoke hsys.diag_err
                        end
                    end
                    a0 = mem64[stack + frame.fnr]
                    if a0 ~= 0 then
                        if a0 ~= defs.TY_ID_ERROR then
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            a1:32 = mem32[r0 + defs.TypeDesc.size]
                            if t0 == defs.TY_VEC then
                                if a1 >u 8 then
                                    a0 := s_line
                                    addr.near @a1, m_vec_ret2
                                    invoke hsys.diag_err
                                end
                            end
                        end
                    end
                    a0 = mem64[stack + frame.fnr2]
                    if a0 ~= 0 then
                        if a0 ~= defs.TY_ID_ERROR then
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            a1:32 = mem32[r0 + defs.TypeDesc.size]
                            if t0 == defs.TY_VEC then
                                if a1 >u 8 then
                                    a0 := s_line
                                    addr.near @a1, m_vec_ret2
                                    invoke hsys.diag_err
                                end
                            end
                        end
                    end
                end
                a1 = mem64[stack + frame.fnc]
                if a1 >u defs.FN_PARAMS then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                addr_stack @a0, frame.fnp
                a2 = mem64[stack + frame.fnr]
                a3 := s_line
                a4 = mem64[stack + frame.fnr2]
                invoke intern_fn_type
                s_res := r0
                goto .store
            end

            if s_kind == defs.NK_TY_NAME then
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    // Qualified type: alias.Type or alias.sub...Type (NK_IDENT chain in a0)
                    mem64[stack + frame.fnr] = a0
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.fncur] = t0
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke lookup_sym
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_unk_module
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    s_res := r0
                    a0 := r0
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_MODULE then
                        if t0 ~= defs.SYMK_NAMESPACE then
                            a0 := s_line
                            addr.near @a1, m_unk_module
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                    end
                    // Walk any nested module qualifier segments (`ui.layout.grid.Type`)
                .ty_qual_walk:
                    a0 = mem64[stack + frame.fncur]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.next]
                        mem64[stack + frame.fncur] = t0
                        a1 = mem64[r0 + defs.AstNode.ptr]
                        a2 = mem64[r0 + defs.AstNode.len]
                        a0 := s_res
                        invoke interop.lookup_mod_member
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_unk_module
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        s_res := r0
                        a0 := r0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 ~= defs.SYMK_MODULE then
                            if t0 ~= defs.SYMK_NAMESPACE then
                                a0 := s_line
                                addr.near @a1, m_unk_module
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                                goto .store
                            end
                        end
                        goto .ty_qual_walk
                    end
                    a0 := s_res
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    invoke interop.lookup_mod_member
                    if r0 ~= 0 then
                        mem64[stack + frame.asym] = r0
                        a0 := r0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_STRUCT then
                            s_res:32 = mem32[r0 + defs.Sym.type_id]
                            goto .store
                        elseif t0 == defs.SYMK_ENUM then
                            s_res:32 = mem32[r0 + defs.Sym.type_id]
                            goto .store
                        elseif t0 == defs.SYMK_TYPE_ALIAS then
                            t1:32 = mem32[r0 + defs.Sym.type_id]
                            if t1 ~= 0 then
                                s_res := t1
                                goto .store
                            end
                            // On-demand cycle-checked resolution for qualified ns.Alias
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            movi @a1, defs.SFLG_EVALUATING
                            a1 &= t1
                            if a1 == 0 then
                                movi @a1, defs.SFLG_EVALUATING
                                t1 |= a1
                                mem32[r0 + defs.Sym.flags] = t1:32
                                a2:32 = mem32[r0 + defs.Sym.slot]
                                a0:32 = mem32[r0 + defs.Sym.node_id]
                                if a0 ~= 0 then
                                    mem64[stack + frame.fncur] = a0
                                    t0 = mem64[state + defs.State.cur_ns_sym]
                                    mem64[stack + frame.saved_ns] = t0
                                    if a2 ~= 0 then
                                        mem64[stack + frame.fnr] = a2
                                        a0 := a2
                                        invoke sym_ptr
                                        t1:32 = mem32[r0 + defs.Sym.kind]
                                        if t1 == defs.SYMK_NAMESPACE then
                                            t0 = mem64[stack + frame.fnr]
                                            mem64[state + defs.State.cur_ns_sym] = t0
                                        end
                                    end
                                    a0 = mem64[stack + frame.fncur]
                                    invoke parser.node_ptr
                                    a0:32 = mem32[r0 + defs.AstNode.a]
                                    invoke resolve_type
                                    s_kind := r0
                                    t0 = mem64[stack + frame.saved_ns]
                                    mem64[state + defs.State.cur_ns_sym] = t0
                                    a0 = mem64[stack + frame.asym]
                                    invoke sym_ptr
                                    t1:32 = mem32[r0 + defs.Sym.flags]
                                    movi @a1, defs.SFLG_EVALUATING
                                    a1 = ~a1
                                    t1 &= a1
                                    mem32[r0 + defs.Sym.flags] = t1:32
                                    movi @a1, defs.SFLG_DISTINCT
                                    t1 &= a1
                                    if t1 ~= 0 then
                                        a0 = mem64[stack + frame.asym]
                                        a1 := s_line
                                        a2 := s_kind
                                        invoke resolve_distinct
                                        s_kind := r0
                                        a0 = mem64[stack + frame.asym]
                                        invoke sym_ptr
                                    end
                                    mem32[r0 + defs.Sym.type_id] = s_kind:32
                                    s_res := s_kind
                                    goto .store
                                end
                                a0 = mem64[stack + frame.asym]
                                invoke sym_ptr
                                t1:32 = mem32[r0 + defs.Sym.flags]
                                movi @a1, defs.SFLG_EVALUATING
                                a1 = ~a1
                                t1 &= a1
                                mem32[r0 + defs.Sym.flags] = t1:32
                            end
                        end
                    end
                    a0 := s_line
                    addr.near @a1, m_unk_type
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke resolve_prim_name
                if r0 ~= 0 then
                    s_res := r0
                    goto .store
                end
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke lookup_sym
                if r0 ~= 0 then
                    s_res := r0
                    a0 := r0
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_STRUCT then
                        s_res:32 = mem32[r0 + defs.Sym.type_id]
                        goto .store
                    end
                    if t0 == defs.SYMK_ENUM then
                        s_res:32 = mem32[r0 + defs.Sym.type_id]
                        goto .store
                    end
                    if t0 == defs.SYMK_TYPE_ALIAS then
                        t1:32 = mem32[r0 + defs.Sym.type_id]
                        if t1 ~= 0 then
                            s_res := t1
                            goto .store
                        end
                        // Resolve alias target on demand (SFLG_EVALUATING marks in-progress cycle guard)
                        t1:32 = mem32[r0 + defs.Sym.flags]
                        movi @a1, defs.SFLG_EVALUATING
                        a1 &= t1
                        if a1 == 0 then
                            movi @a1, defs.SFLG_EVALUATING
                            t1 |= a1
                            mem32[r0 + defs.Sym.flags] = t1:32
                            a0:32 = mem32[r0 + defs.Sym.node_id]
                            if a0 ~= 0 then
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.a]
                                invoke resolve_type
                                s_kind := r0
                                a0 := s_res
                                invoke sym_ptr
                                t1:32 = mem32[r0 + defs.Sym.flags]
                                movi @a1, defs.SFLG_EVALUATING
                                a1 = ~a1
                                t1 &= a1
                                mem32[r0 + defs.Sym.flags] = t1:32
                                movi @a1, defs.SFLG_DISTINCT
                                t1 &= a1
                                if t1 ~= 0 then
                                    a0 := s_res
                                    a1 := s_line
                                    a2 := s_kind
                                    invoke resolve_distinct
                                    s_kind := r0
                                    a0 := s_res
                                    invoke sym_ptr
                                end
                                mem32[r0 + defs.Sym.type_id] = s_kind:32
                                s_res := s_kind
                                goto .store
                            end
                            a0 := s_res
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            movi @a1, defs.SFLG_EVALUATING
                            a1 = ~a1
                            t1 &= a1
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                end
                a0 := s_line
                addr.near @a1, m_unk_type
                invoke hsys.diag_err
                s_res = defs.TY_ID_ERROR
                goto .store
            end

            if s_kind == defs.NK_TY_SPAN then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                if r0 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := r0
                t0:32 = mem32[s_np + defs.AstNode.flags]
                a1 := t0
                a1 &= defs.NFLG_CONST_PTR
                a2 := s_line
                invoke intern_span_type
                s_res := r0
                goto .store
            end

            if s_kind == defs.NK_TY_PTR then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                if r0 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := r0
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_CONST_PTR
                a1 := t0
                a2 := s_line
                invoke intern_ptr_type
                s_res := r0
                goto .store
            end

            if s_kind == defs.NK_TY_ARRAY then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                s_res := r0
                if s_res == defs.TY_ID_ERROR then
                    goto .store
                end
                if s_res == defs.TY_ID_VOID then
                    a0 := s_line
                    addr.near @a1, m_unk_type
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                // Ensure struct element is laid out before computing array byte size
                // Skip if SFLG_EVALUATING is already set (pointer-to-array of self-struct);
                // by-value array cycles are still caught in layout_one_struct.
                a0 := s_res
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_STRUCT then
                    a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                    if a0 ~= 0 then
                        mem64[stack + frame.asym] = a0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        movi @a1, defs.SFLG_EVALUATING
                        t0 &= a1
                        if t0 == 0 then
                            a0 = mem64[stack + frame.asym]
                            invoke layout_one_struct
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke eval_const_expr
                if r1 == 0 then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                t1 := r0
                a0 := s_res
                a1 := t1
                a2 := s_line
                invoke intern_array_type
                s_res := r0
                goto .store
            end

            a0 := s_line
            addr.near @a1, m_unk_type
            invoke hsys.diag_err
            s_res = defs.TY_ID_ERROR

        .store:
            if s_res ~= 0 then
                a0 := s_res
                invoke is_vec_type
                if r0 ~= 0 then
                    invoke mark_mod_uses_fp
                end
            end
            mem32[s_np + defs.AstNode.type_id] = s_res:32
            r0 := s_res
        .ret:
        end
        ret
    end

// norm_const_val(val: arg0, tid: arg1) -> val: ret0
align 4
norm_const_val:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_val @ abi.s0
		frame save abi.lr, abi.s0, align 16
			s_val := a0
			if a1 == 0 then
				r0 := s_val
				goto .ret
			end
			if a1 == defs.TY_ID_ERROR then
				r0 := s_val
				goto .ret
			end
			a0 := a1
			invoke type_ptr
			t0:32 = mem32[r0 + defs.TypeDesc.kind]
			t1:32 = mem32[r0 + defs.TypeDesc.size]
			r0 := s_val
			if t0 == defs.TY_BOOL then
				if r0 ~= 0 then
					r0 = 1
				else
					r0 = 0
				end
			elseif t0 == defs.TY_UINT then
				if t1 == 1 then
					r0 = zext8(r0)
				elseif t1 == 2 then
					r0 = zext16(r0)
				elseif t1 == 4 then
					movi @t0, 0xffffffff
					r0 &= t0
				end
			elseif t0 == defs.TY_INT then
				if t1 == 1 then
					r0 = sext8(r0)
				elseif t1 == 2 then
					r0 = sext16(r0)
				elseif t1 == 4 then
					r0 = sext32(r0)
				end
			end
		.ret:
		end
		ret
	end

// eval_const_expr(node_id: arg0) -> (val: ret0, ok: ret1)
eval_const_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_lval @ abi.s3, s_rval @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_nid := a0
            if s_nid == 0 then
                r0 = 0
                r1 = 0
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]

            if s_kind == defs.NK_INT_LIT then
                r0 = mem64[s_np + defs.AstNode.val]
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_BOOL_LIT then
                r0 = mem64[s_np + defs.AstNode.val]
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_IDENT then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke lookup_sym
                if r0 ~= 0 then
                    s_lval := r0
                    a0 := s_lval
                    invoke sym_ptr
                    s_rval := r0
                    t0:32 = mem32[s_rval + defs.Sym.kind]
                    if t0 == defs.SYMK_CONST then
                        mem32[s_np + defs.AstNode.d] = s_lval:32
                        t1:32 = mem32[s_rval + defs.Sym.flags]
						a0 := t1
						a0 &= defs.SFLG_STATIC_ARRAY
						if a0 ~= 0 then
							goto .err
						end
                        a0 := t1
                        a0 &= defs.SFLG_INIT
                        if a0 == 0 then
                            // Evaluate const on demand with SFLG_EVALUATING cycle guard
                            movi @a0, defs.SFLG_EVALUATING
                            a0 &= t1
                            if a0 ~= 0 then
                                a0:32 = mem32[s_np + defs.AstNode.line]
                                addr.near @a1, m_const_cycle
                                invoke hsys.diag_err
                                r0 = 0
                                r1 = 0
                                goto .ret
                            end
                            a0:32 = mem32[s_rval + defs.Sym.node_id]
                            if a0 ~= 0 then
                                movi @a1, defs.SFLG_EVALUATING
                                t1 |= a1
                                mem32[s_rval + defs.Sym.flags] = t1:32
                                invoke parser.node_ptr
                                s_lval := r0
                                a0:32 = mem32[s_lval + defs.AstNode.b]
                                invoke eval_const_expr
                                s_kind := r1
                                if s_kind ~= 0 then
                                    s_nid := r0
                                    a1:32 = mem32[s_rval + defs.Sym.type_id]
                                    if a1 == 0 then
                                        a0:32 = mem32[s_lval + defs.AstNode.a]
                                        if a0 ~= 0 then
                                            invoke resolve_type
                                            a1 := r0
                                        else
                                            a1 = 0
                                        end
                                    end
                                    if a1 ~= 0 then
                                        a0 := s_nid
                                        invoke norm_const_val
                                        s_nid := r0
                                    end
                                    r0 := s_nid
                                end
                                t1:32 = mem32[s_rval + defs.Sym.flags]
                                movi @t0, defs.SFLG_EVALUATING
                                t0 = ~t0
                                t1 &= t0
                                if s_kind ~= 0 then
                                    mem64[s_rval + defs.Sym.val] = r0
                                    t1 |= defs.SFLG_INIT
                                end
                                mem32[s_rval + defs.Sym.flags] = t1:32
                                r1 := s_kind
                                goto .ret
                            end
                        end
                        r0 = mem64[s_rval + defs.Sym.val]
                        r1 = 1
                        goto .ret
                    end
                end
                goto .err
            end
            if s_kind == defs.NK_ENUM_DOT then
                t0:32 = mem32[s_np + defs.AstNode.d]
                if t0 ~= 0 then
                    r0 = mem64[s_np + defs.AstNode.val]
                    r1 = 1
                    goto .ret
                end
                goto .err
            end
            if s_kind == defs.NK_FIELD then
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == 3 then
                    r0 = mem64[s_np + defs.AstNode.val]
                    r1 = 1
                    goto .ret
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                if r0 ~= 0 then
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_IDENT then
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke resolve_prim_name
                        if r0 ~= 0 then
                            s_lval := r0
                            a0 := r0
                            a1 = mem64[s_np + defs.AstNode.ptr]
                            a2 = mem64[s_np + defs.AstNode.len]
                            invoke integer_limit
                            if r1 ~= 0 then
                                mem64[s_np + defs.AstNode.val] = r0
                                mem32[s_np + defs.AstNode.type_id] = s_lval:32
                                t0 = defs.NK_INT_LIT
                                mem32[s_np + defs.AstNode.kind] = t0:32
                                r1 = 1
                                goto .ret
                            end
                        end
                    end
                end
                t0:32 = mem32[s_np + defs.AstNode.d]
                if t0 ~= 0 then
                    a0 := t0
                    invoke sym_ptr
                    t1:32 = mem32[r0 + defs.Sym.kind]
                    if t1 == defs.SYMK_ENUM_VAR then
                        r0 = mem64[s_np + defs.AstNode.val]
                        r1 = 1
                        goto .ret
                    elseif t1 == defs.SYMK_CONST then
						t0 = mem32[r0 + defs.Sym.flags]
						t0 &= defs.SFLG_STATIC_ARRAY
						if t0 ~= 0 then
							goto .err
						end
                        r0 = mem64[s_np + defs.AstNode.val]
                        r1 = 1
                        goto .ret
                    end
                else
                    // Qualified constant or enum variant: mod(.sub)*.CONST or mod(.sub)*.Enum.Variant
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    if a0 ~= 0 then
                        invoke sema_reexp.resolve_mod_chain
                        if r0 ~= 0 then
                            s_lval := r0
                            a0 := r0
                            invoke sym_ptr
                            s_rval := r0
                            t0:32 = mem32[s_rval + defs.Sym.kind]
                            if t0 == defs.SYMK_TYPE_ALIAS then
                                a0:32 = mem32[s_rval + defs.Sym.type_id]
                                if a0 ~= 0 then
                                    invoke type_ptr
                                    t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                    if t1 == defs.TY_ENUM then
                                        a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                                        invoke sym_ptr
                                        s_rval := r0
                                        t0 = defs.SYMK_ENUM
                                    else
                                        t0 = defs.SYMK_TYPE_ALIAS
                                    end
                                end
                            end
                            if t0 == defs.SYMK_ENUM then
                                a0:32 = mem32[s_rval + defs.Sym.type_id]
                                a1 = mem64[s_np + defs.AstNode.ptr]
                                a2 = mem64[s_np + defs.AstNode.len]
                                invoke lookup_field
                                if r0 ~= 0 then
                                    mem32[s_np + defs.AstNode.d] = r0:32
                                    a0 := r0
                                    invoke sym_ptr
                                    r0 = mem64[r0 + defs.Sym.val]
                                    mem64[s_np + defs.AstNode.val] = r0
                                    r1 = 1
                                    goto .ret
                                end
                            elseif t0 == defs.SYMK_MODULE then
                                goto .ev_mod_const
                            elseif t0 == defs.SYMK_NAMESPACE then
                            .ev_mod_const:
                                a0 := s_lval
                                a1 = mem64[s_np + defs.AstNode.ptr]
                                a2 = mem64[s_np + defs.AstNode.len]
                                invoke interop.lookup_mod_member
                                if r0 ~= 0 then
                                    s_lval := r0
                                    a0 := r0
                                    invoke sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_CONST then
										t0 = mem32[r0 + defs.Sym.flags]
										t0 &= defs.SFLG_STATIC_ARRAY
										if t0 ~= 0 then
											goto .err
										end
                                        mem32[s_np + defs.AstNode.d] = s_lval:32
                                        t1:32 = mem32[r0 + defs.Sym.type_id]
                                        mem32[s_np + defs.AstNode.type_id] = t1:32
                                        r0 = mem64[r0 + defs.Sym.val]
                                        mem64[s_np + defs.AstNode.val] = r0
                                        r1 = 1
                                        goto .ret
                                    end
                                end
                            end
                        end
                    end
                end
                goto .err
            end
            if s_kind == defs.NK_SIZEOF then
				a0 = mem32[s_np + defs.AstNode.a]
				invoke parser.node_ptr
				t0 = mem32[r0 + defs.AstNode.kind]
				if t0 == defs.NK_TY_NAME then
					s_lval := r0
					s_rval = mem32[s_lval + defs.AstNode.a]
					s_kind = 0
				.size_name:
					if s_rval ~= 0 then
						a0 := s_rval
						invoke parser.node_ptr
					else
						r0 := s_lval
					end
					if s_kind == 0 then
						a1 = mem64[r0 + defs.AstNode.len]
						a0 = mem64[r0 + defs.AstNode.ptr]
						invoke lookup_sym
					else
						a1 = mem64[r0 + defs.AstNode.ptr]
						a2 = mem64[r0 + defs.AstNode.len]
						a0 := s_kind
						invoke interop.lookup_mod_member
					end
					if r0 == 0 then
						goto .size_fallback
					end
					s_kind := r0
					a0 := r0
					invoke sym_ptr
					if s_rval ~= 0 then
						t0 = mem32[r0 + defs.Sym.kind]
						if t0 ~= defs.SYMK_MODULE then
							if t0 ~= defs.SYMK_NAMESPACE then
								goto .size_fallback
							end
						end
						a0 := s_rval
						invoke parser.node_ptr
						s_rval = mem32[r0 + defs.AstNode.next]
						goto .size_name
					end
					t0 = mem32[r0 + defs.Sym.flags]
					t0 &= defs.SFLG_STATIC_ARRAY
					if t0 ~= 0 then
						r0 = mem32[r0 + defs.Sym.type_id]
						if r0 ~= 0 then
							goto .size_type
						end
					end
				.size_fallback:
				end
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
			.size_type:
                if r0 == 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                if r0 == defs.TY_ID_ERROR then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                s_lval := r0
                a0 := r0
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_STRUCT then
                    a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                    if a0 ~= 0 then
                        invoke layout_one_struct
                    end
                    a0 := s_lval
                    invoke type_ptr
                end
                r0:32 = mem32[r0 + defs.TypeDesc.size]
                mem64[s_np + defs.AstNode.val] = r0
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_ALIGNOF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                if r0 == 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                if r0 == defs.TY_ID_ERROR then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                s_lval := r0
                a0 := r0
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_STRUCT then
                    a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                    if a0 ~= 0 then
                        invoke layout_one_struct
                    end
                    a0 := s_lval
                    invoke type_ptr
                end
                r0:32 = mem32[r0 + defs.TypeDesc.align]
                mem64[s_np + defs.AstNode.val] = r0
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_OFFSETOF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                s_lval := r0
                if s_lval == 0 then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                if s_lval == defs.TY_ID_ERROR then
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a0 := s_lval
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 ~= defs.TY_STRUCT then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_bad_offsetof
                    invoke hsys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                if a0 ~= 0 then
                    invoke layout_one_struct
                end
                a0 := s_lval
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                invoke lookup_field
                if r0 == 0 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_unk_field
                    invoke hsys.diag_err
                    r0 = 0
                    r1 = 0
                    goto .ret
                end
                a0 := r0
                invoke sym_ptr
                r0:32 = mem32[r0 + defs.Sym.slot]
                mem64[s_np + defs.AstNode.val] = r0
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_CAST then
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke resolve_type
                s_lval := r0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                if s_lval == defs.TY_ID_BOOL then
                    if r0 ~= 0 then
                        r0 = 1
                    else
                        r0 = 0
                    end
                elseif s_lval == defs.TY_ID_U8 then
                    r0 = zext8(r0)
                elseif s_lval == defs.TY_ID_U16 then
                    r0 = zext16(r0)
                elseif s_lval == defs.TY_ID_U32 then
                    movi @t0, 0xffffffff
                    r0 &= t0
                elseif s_lval == defs.TY_ID_I8 then
                    r0 = sext8(r0)
                elseif s_lval == defs.TY_ID_I16 then
                    r0 = sext16(r0)
                elseif s_lval == defs.TY_ID_I32 then
                    r0 = sext32(r0)
                end
                r1 = 1
                goto .ret
            end
            if s_kind == defs.NK_UNARY then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.OP_NEG then
                    r0 = -r0
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_BITNOT then
                    r0 = ~r0
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_NOT then
                    if r0 == 0 then
                        r0 = 1
                    else
                        r0 = 0
                    end
                    r1 = 1
                    goto .ret
                end
                goto .err
            end
            if s_kind == defs.NK_BINARY then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                s_lval := r0
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                s_rval := r0
                t0:32 = mem32[s_np + defs.AstNode.op]
                r0 := s_lval
                if t0 == defs.OP_ADD then
                    r0 += s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_SUB then
                    r0 -= s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_MUL then
                    r0 *= s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_DIV then
                    if s_rval == 0 then
                        r0 = 0
                    else
                        if_arch x86
                            xor edx, edx
                            div @s_rval
                        elseif_arch aarch64
                            udiv @r0, @r0, @s_rval
                        end
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_MOD then
                    if s_rval == 0 then
                        r0 = 0
                    else
                        if_arch x86
                            xor edx, edx
                            div @s_rval
                            mov @r0, rdx
                        elseif_arch aarch64
                            udiv @t1, @r0, @s_rval
                            msub @r0, @t1, @s_rval, @r0
                        end
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_BITAND then
                    r0 &= s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_BITOR then
                    r0 |= s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_BITXOR then
                    r0 ~= s_rval
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_SHL then
                    if s_rval >=u 64 then
                        r0 = 0
                    else
                        t1 := s_rval
                    .shl_lp:
                        if t1 >u 0 then
                            r0 <<= 1
                            t1 -= 1
                            goto .shl_lp
                        end
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_SHR then
                    if s_rval >=u 64 then
                        r0 = 0
                    else
                        t1 := s_rval
                    .shr_lp:
                        if t1 >u 0 then
                            r0 >>= 1
                            t1 -= 1
                            goto .shr_lp
                        end
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_EQ then
                    if s_lval == s_rval then
                        r0 = 1
                    else
                        r0 = 0
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_NEQ then
                    if s_lval ~= s_rval then
                        r0 = 1
                    else
                        r0 = 0
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 >=u defs.OP_LT then
                    if t0 <=u defs.OP_GE then
                        // Determine if either operand is signed (TY_INT, unary -int, or negative signed/untyped const)
                        s_kind := t0
                        a2 = 0
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_UNARY then
                            t1:32 = mem32[r0 + defs.AstNode.op]
                            if t1 == defs.OP_NEG then
                                a2 = 1
                            end
                        elseif t0 == defs.NK_IDENT then
                            t1:32 = mem32[r0 + defs.AstNode.d]
                            if t1 ~= 0 then
                                a0 := t1
                                invoke sym_ptr
                                t1:32 = mem32[r0 + defs.Sym.type_id]
                                if t1 == defs.TY_ID_UNTYPED_INT then
                                    if s_lval <s 0 then
                                        a2 = 1
                                    end
                                elseif t1 ~= 0 then
                                    a0 := t1
                                    invoke type_ptr
                                    t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                    if t1 == defs.TY_INT then
                                        a2 = 1
                                    end
                                end
                            end
                        end
                        if a2 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            invoke parser.node_ptr
                            t1:32 = mem32[r0 + defs.AstNode.type_id]
                            if t1 ~= 0 then
                                a0 := t1
                                invoke type_ptr
                                t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                if t1 == defs.TY_INT then
                                    a2 = 1
                                end
                            end
                        end
                        if a2 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            if t0 == defs.NK_UNARY then
                                t1:32 = mem32[r0 + defs.AstNode.op]
                                if t1 == defs.OP_NEG then
                                    a2 = 1
                                end
                            elseif t0 == defs.NK_IDENT then
                                t1:32 = mem32[r0 + defs.AstNode.d]
                                if t1 ~= 0 then
                                    a0 := t1
                                    invoke sym_ptr
                                    t1:32 = mem32[r0 + defs.Sym.type_id]
                                    if t1 == defs.TY_ID_UNTYPED_INT then
                                        if s_rval <s 0 then
                                            a2 = 1
                                        end
                                    elseif t1 ~= 0 then
                                        a0 := t1
                                        invoke type_ptr
                                        t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                        if t1 == defs.TY_INT then
                                            a2 = 1
                                        end
                                    end
                                end
                            end
                        end
                        if a2 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            invoke parser.node_ptr
                            t1:32 = mem32[r0 + defs.AstNode.type_id]
                            if t1 ~= 0 then
                                a0 := t1
                                invoke type_ptr
                                t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                if t1 == defs.TY_INT then
                                    a2 = 1
                                end
                            end
                        end
                        if s_kind == defs.OP_LT then
                            if a2 ~= 0 then
                                if s_lval <s s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            else
                                if s_lval <u s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            end
                            r1 = 1
                            goto .ret
                        end
                        if s_kind == defs.OP_LE then
                            if a2 ~= 0 then
                                if s_lval <=s s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            else
                                if s_lval <=u s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            end
                            r1 = 1
                            goto .ret
                        end
                        if s_kind == defs.OP_GT then
                            if a2 ~= 0 then
                                if s_lval >s s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            else
                                if s_lval >u s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            end
                            r1 = 1
                            goto .ret
                        end
                        if s_kind == defs.OP_GE then
                            if a2 ~= 0 then
                                if s_lval >=s s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            else
                                if s_lval >=u s_rval then
                                    r0 = 1
                                else
                                    r0 = 0
                                end
                            end
                            r1 = 1
                            goto .ret
                        end
                    end
                end
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.OP_AND then
                    r0 = 0
                    if s_lval ~= 0 then
                        if s_rval ~= 0 then
                            r0 = 1
                        end
                    end
                    r1 = 1
                    goto .ret
                end
                if t0 == defs.OP_OR then
                    r0 = 0
                    if s_lval ~= 0 then
                        r0 = 1
                    elseif s_rval ~= 0 then
                        r0 = 1
                    end
                    r1 = 1
                    goto .ret
                end
            end

        .err:
            a0:32 = mem32[s_np + defs.AstNode.line]
            addr.near @a1, m_not_const
            invoke hsys.diag_err
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end

// ---- Expression Type Checker ----

// is_lval_const(node_id: arg0, state) -> ret0 = 1 if lvalue traverses const storage or a readonly symbol
align 4
is_lval_const:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        let s_cur @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_cur := a0
            while s_cur ~= 0 do
                a0 := s_cur
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_FIELD then
					t0 = mem32[r0 + defs.AstNode.flags]
					t0 &= defs.NFLG_STATIC_ARRAY
					if t0 ~= 0 then
						r0 = 1
						goto .ilc_ret
					end
                    goto .ilc_step
                elseif t0 == defs.NK_INDEX then
                    goto .ilc_step
                elseif t0 == defs.NK_UNARY then
                    t0:32 = mem32[r0 + defs.AstNode.op]
                    if t0 ~= defs.OP_DEREF then
                        r0 = 0
                        goto .ilc_ret
                    end
                .ilc_step:
                    s_cur:32 = mem32[r0 + defs.AstNode.a]
                    if s_cur == 0 then
                        r0 = 0
                        goto .ilc_ret
                    end
                    a0 := s_cur
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.type_id]
                    if a0 ~= 0 then
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        if t0 == defs.TY_CONST_PTR then
                            r0 = 1
                            goto .ilc_ret
                        elseif t0 == defs.TY_CONST_SPAN then
                            r0 = 1
                            goto .ilc_ret
                        elseif t0 == defs.TY_SPAN then
                            r0 = 0
                            goto .ilc_ret
                        elseif t0 == defs.TY_PTR then
                            r0 = 0
                            goto .ilc_ret
                        end
                    end
                elseif t0 == defs.NK_IDENT then
                    a0:32 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 &= defs.SFLG_READONLY
                        if t0 ~= 0 then
                            r0 = 1
                            goto .ilc_ret
                        end
                    end
                    r0 = 0
                    goto .ilc_ret
                else
                    r0 = 0
                    goto .ilc_ret
                end
            end
            r0 = 0
        .ilc_ret:
        end
        ret
    end

// mark_lval_addr_taken(node_id: arg0, state) -> status: ret0 (1=ok, 0=not addressable, 2=pin)
align 4
mark_lval_addr_taken:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0, s_np @ abi.s1, s_tid @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			s_cur := a0
			while s_cur ~= 0 do
				a0 := s_cur
				invoke parser.node_ptr
				s_np := r0
				t0 = mem32[s_np + defs.AstNode.flags]
				t0 &= defs.NFLG_STATIC_ARRAY
				if t0 ~= 0 then
					r0 = 1
					goto .ret
				end
				t0:32 = mem32[s_np + defs.AstNode.kind]
				if t0 == defs.NK_FIELD then
					// Reject vector swizzle (.xy, .x) and non-storage fields (enum variant, mod const)
					t1:32 = mem32[s_np + defs.AstNode.op]
					if t1 == 1 then
						r0 = 0
						goto .ret
					end
					a0:32 = mem32[s_np + defs.AstNode.d]
					if a0 ~= 0 then
						invoke sym_ptr
						t1:32 = mem32[r0 + defs.Sym.kind]
						if t1 == defs.SYMK_ENUM_VAR then
							r0 = 0
							goto .ret
						elseif t1 == defs.SYMK_CONST then
							r0 = 0
							goto .ret
						end
					end
					goto .step
				elseif t0 == defs.NK_INDEX then
				.step:
					s_cur:32 = mem32[s_np + defs.AstNode.a]
					if s_cur == 0 then
						r0 = 0
						goto .ret
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_tid:32 = mem32[r0 + defs.AstNode.type_id]
					if s_tid ~= 0 then
						if s_tid ~= defs.TY_ID_ERROR then
							a0 := s_tid
							invoke is_ptr_type
							if r0 ~= 0 then
								r0 = 1
								goto .ret
							end
							a0 := s_tid
							invoke is_span_type
							if r0 ~= 0 then
								r0 = 1
								goto .ret
							end
						end
					end
				elseif t0 == defs.NK_UNARY then
					t1:32 = mem32[s_np + defs.AstNode.op]
					if t1 == defs.OP_DEREF then
						r0 = 1
						goto .ret
					end
					r0 = 0
					goto .ret
				elseif t0 == defs.NK_IDENT then
					a0:32 = mem32[s_np + defs.AstNode.d]
					if a0 == 0 then
						r0 = 0
						goto .ret
					end
					invoke sym_ptr
					t1:32 = mem32[r0 + defs.Sym.kind]
					if t1 == defs.SYMK_PIN then
						r0 = 2
						goto .ret
					end
					if t1 ~= defs.SYMK_LOCAL then
						if t1 ~= defs.SYMK_PARAM then
							r0 = 0
							goto .ret
						end
					end
					t1 = mem32[r0 + defs.Sym.flags]
                    movi @t0, defs.SFLG_REG_LOCAL
                    t0 &= t1
                    if t0 ~= 0 then
                        r0 = 3
                        goto .ret
                    end
					t1 |= defs.SFLG_ADDR_TAKEN
					mem32[r0 + defs.Sym.flags] = t1:32
					a0:32 = mem32[r0 + defs.Sym.node_id]
					if a0 ~= 0 then
						invoke parser.node_ptr
						t1:32 = mem32[r0 + defs.AstNode.flags]
						t1 |= defs.NFLG_ADDR_TAKEN
						mem32[r0 + defs.AstNode.flags] = t1:32
					end
					r0 = 1
					goto .ret
				else
					r0 = 0
					goto .ret
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

// Only explicit parentheses on the comparison operand remove the ambiguity.
ambiguous_operand:
	do
		let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			invoke parser.node_ptr
		end
		t0:32 = mem32[r0 + defs.AstNode.flags]
		t0 &= defs.NFLG_PAREN
		if t0 == 0 then
			t0:32 = mem32[r0 + defs.AstNode.kind]
			t1:32 = mem32[r0 + defs.AstNode.op]
			if t0 == defs.NK_UNARY then
				if t1 == defs.OP_NOT then
					r0 = 1
					ret
				end
			elseif t0 == defs.NK_BINARY then
				if t1 >=u defs.OP_BITAND then
					if t1 <=u defs.OP_SHR then
						r0 = 1
						ret
					end
				end
			end
		end
		r0 = 0
		ret
	end

// check_expr(node_id: arg0, hint_tid: arg1) -> tid: ret0
check_expr:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_hint @ abi.s1, s_np @ abi.s2, s_kind @ abi.s3, s_res @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64, lt: u64, rt: u64, tmp1: u64, tmp2: u64, allow_r2: u64), align 16
            s_nid := a0
            s_hint := a1
            if s_hint == defs.TY_ID_ERROR then
                s_hint = 0
            end
            t0 = mem64[state + defs.State.allow_ret2]
            mem64[stack + frame.allow_r2] = t0
            t0 = 0
            mem64[state + defs.State.allow_ret2] = t0
            if s_nid == 0 then
                r0 = 0
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            t0:32 = mem32[s_np + defs.AstNode.line]
            mem64[stack + frame.line] = t0

            // Int literal
            if s_kind == defs.NK_INT_LIT then
                if s_hint ~= 0 then
                    a0 := s_hint
                    invoke unwrap_distinct
                    mem64[stack + frame.lt] = r0
                    a0 := r0
                    invoke is_int_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.lt]
                        addr.near @a1, s_max
                        a2 = 3
                        invoke integer_limit
                        if r1 ~= 0 then
                            t0 = mem64[s_np + defs.AstNode.val]
                            if t0 >u r0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_int_range
                                invoke hsys.diag_err
                            end
                        end
                        s_res := s_hint
                        goto .store
                    end
                end
                s_res = defs.TY_ID_UNTYPED_INT
                goto .store
            end

            // Float literal
            if s_kind == defs.NK_FLOAT_LIT then
                invoke mark_mod_uses_fp
                if s_hint ~= 0 then
                    a0 := s_hint
                    invoke is_float_type
                    if r0 ~= 0 then
                        s_res := s_hint
                        goto .store
                    end
                end
                s_res = defs.TY_ID_UNTYPED_FLOAT
                goto .store
            end

            // Bool literal
            if s_kind == defs.NK_BOOL_LIT then
                s_res = defs.TY_ID_BOOL
                goto .store
            end

            // Nil literal
            if s_kind == defs.NK_NIL_LIT then
                if s_hint ~= 0 then
                    a0 := s_hint
                    invoke is_ptr_type
                    if r0 ~= 0 then
                        s_res := s_hint
                        goto .store
                    end
                    a0 := s_hint
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_SPAN then
                        s_res := s_hint
                        goto .store
                    end
                    if t0 == defs.TY_CONST_SPAN then
                        s_res := s_hint
                        goto .store
                    end
                end
                s_res = defs.TY_ID_NIL
                goto .store
            end

            // String literal -> *const u8 (cached in init_types)
            if s_kind == defs.NK_STR_LIT then
                s_res = mem64[state + defs.State.ty_const_u8_ptr]
                goto .store
            end

            // Context-inferred enum variant: .Variant
            if s_kind == defs.NK_ENUM_DOT then
                if s_hint == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_ambig_dot
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := s_hint
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 ~= defs.TY_ENUM then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_ambig_dot
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := s_hint
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                invoke lookup_field
                if r0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_unk_variant
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                mem64[s_np + defs.AstNode.val] = t0
                s_res := s_hint
                goto .store
            end

            // Struct record literal: { f = expr, ..., [..0] }
            if s_kind == defs.NK_RECORD_LIT then
                if s_hint == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_rec_noty
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := s_hint
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 ~= defs.TY_STRUCT then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_rec_noty
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                t0:32 = mem32[r0 + defs.TypeDesc.count]
                mem64[stack + frame.tmp2] = t0          // total struct field count
                t0 = 0
                mem64[stack + frame.tmp1] = t0          // named_cnt
                t0:32 = mem32[s_np + defs.AstNode.a]
                mem64[stack + frame.lt] = t0            // cur NK_RECORD_FIELD id
            .rec_chk_lp:
                t0 = mem64[stack + frame.lt]
                if t0 == 0 then
                    goto .rec_chk_dn
                end
                a0 := t0
                invoke parser.node_ptr
                mem64[stack + frame.rt] = r0            // cur field AstNode*
                a1 = mem64[r0 + defs.AstNode.ptr]
                a2 = mem64[r0 + defs.AstNode.len]
                a0 := s_hint
                invoke lookup_field
                if r0 == 0 then
                    t1 = mem64[stack + frame.rt]
                    a0:32 = mem32[t1 + defs.AstNode.line]
                    addr.near @a1, m_unk_field
                    invoke hsys.diag_err
                else
                    s_res := r0                         // field sym_id
                    // Check duplicate against earlier fields in this literal
                    t0:32 = mem32[s_np + defs.AstNode.a]
                .rec_dup_lp:
                    t1 = mem64[stack + frame.lt]
                    if t0 == t1 then
                        goto .rec_dup_ok
                    end
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.d]
                    if t1 == s_res then
                        t1 = mem64[stack + frame.rt]
                        a0:32 = mem32[t1 + defs.AstNode.line]
                        addr.near @a1, m_dup_rec_fld
                        invoke hsys.diag_err
                        goto .rec_dup_ok
                    end
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    goto .rec_dup_lp
                .rec_dup_ok:
                    t1 = mem64[stack + frame.rt]
                    mem32[t1 + defs.AstNode.d] = s_res:32
                    a0 := s_res
                    invoke sym_ptr
                    t1 = mem64[stack + frame.rt]
                    t0:32 = mem32[r0 + defs.Sym.slot]
                    mem64[t1 + defs.AstNode.val] = t0
                    s_res:32 = mem32[r0 + defs.Sym.type_id]
                    mem32[t1 + defs.AstNode.type_id] = s_res:32
                    a0:32 = mem32[t1 + defs.AstNode.a]
                    a1 := s_res
                    invoke check_expr
                    a1 := r0
                    a0 := s_res
                    invoke types_compatible
                    if r0 == 0 then
                        t1 = mem64[stack + frame.rt]
                        a0:32 = mem32[t1 + defs.AstNode.line]
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                    t0 = mem64[stack + frame.tmp1]
                    t0 += 1
                    mem64[stack + frame.tmp1] = t0
                end
                t1 = mem64[stack + frame.rt]
                t0:32 = mem32[t1 + defs.AstNode.next]
                mem64[stack + frame.lt] = t0
                goto .rec_chk_lp
            .rec_chk_dn:
                // Check if target struct is a union (SFLG_UNION)
                a0 := s_hint
                invoke type_ptr
                a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                t0 = 0
                if a0 ~= 0 then
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.flags]
                    t0 &= defs.SFLG_UNION
                end
                if t0 ~= 0 then
                    t1 = mem64[stack + frame.tmp1]      // named_cnt
                    if t1 >u 1 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_union_multi
                        invoke hsys.diag_err
                    end
                    // Always zero-init full union bytes before writing the 0 or 1 field
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t0 |= defs.NFLG_ZERO_REST
                    mem32[s_np + defs.AstNode.flags] = t0:32
                    s_res := s_hint
                    goto .store
                end
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_ZERO_REST
                t1 = mem64[stack + frame.tmp1]          // named_cnt
                a0 = mem64[stack + frame.tmp2]          // total fields
                if t0 == 0 then
                    if t1 <u a0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_rec_missing
                        invoke hsys.diag_err
                    end
                else
                    if t1 == a0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_rec_redund
                        invoke hsys.diag_err
                    end
                end
                s_res := s_hint
                goto .store
            end

            // Identifier
            if s_kind == defs.NK_IDENT then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke lookup_sym
                if r0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_unk_ident
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sym_ptr
                mem64[stack + frame.tmp1] = r0
                s_res:32 = mem32[r0 + defs.Sym.type_id]
                // Definite-init check for scalar locals; pin read tracking; function values; forward consts
                t0:32 = mem32[r0 + defs.Sym.kind]
                if t0 == defs.SYMK_CONST then
                    if s_res == 0 then
                        // Forward-referenced const whose type_id has not been computed yet
                        t1:32 = mem32[r0 + defs.Sym.flags]
                        movi @a1, defs.SFLG_EVALUATING
                        a1 &= t1
                        if a1 ~= 0 then
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        a2:32 = mem32[r0 + defs.Sym.node_id]
                        if a2 ~= 0 then
                            movi @a1, defs.SFLG_EVALUATING
                            t1 |= a1
                            mem32[r0 + defs.Sym.flags] = t1:32
                            a0 := a2
                            invoke parser.node_ptr
                            mem64[stack + frame.tmp2] = r0
                            a0:32 = mem32[r0 + defs.AstNode.a]
                            if a0 ~= 0 then
                                invoke resolve_type
                                s_res := r0
                            else
                                r0 = mem64[stack + frame.tmp2]
                                a0:32 = mem32[r0 + defs.AstNode.b]
                                a1 = 0
                                invoke check_expr
                                s_res := r0
                            end
                            r0 = mem64[stack + frame.tmp1]
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            movi @a1, defs.SFLG_EVALUATING
                            a1 = ~a1
                            t1 &= a1
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
					r0 = mem64[stack + frame.tmp1]
					t0 = mem32[r0 + defs.Sym.flags]
					t0 &= defs.SFLG_STATIC_ARRAY
					if t0 ~= 0 then
					.static_ref:
						t0 = mem32[s_np + defs.AstNode.flags]
						t0 |= defs.NFLG_STATIC_ARRAY
						mem32[s_np + defs.AstNode.flags] = t0:32
						goto .store
					end
                    goto .ident_hint
                end
                if t0 == defs.SYMK_PIN then
                    t1 = mem64[state + defs.State.cur_fn_node]
                    if t1 ~= 0 then
                        a0 := t1
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_PIN_READ
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                    goto .store
                end
                if t0 == defs.SYMK_FUNC then
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    a1 = mem64[stack + frame.line]
                    invoke fn_sym_to_type
                    s_res := r0
                    goto .store
                end
                if t0 == defs.SYMK_LOCAL then
                    r0 = mem64[stack + frame.tmp1]
                    a0:32 = mem32[r0 + defs.Sym.slot]
                    invoke flow_is_init
                    if r0 == 0 then
                        a0 := s_res
                        invoke is_scalar_type
                        if r0 ~= 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_uninit_use
                            invoke hsys.diag_err
                        end
                    end
                end
            .ident_hint:
                // Propagate hint into untyped const
                if s_res == defs.TY_ID_UNTYPED_INT then
                    if s_hint ~= 0 then
                        a0 := s_hint
                        invoke is_int_type
                        if r0 ~= 0 then
                            s_res := s_hint
                        end
                    end
                elseif s_res == defs.TY_ID_UNTYPED_FLOAT then
                    if s_hint ~= 0 then
                        a0 := s_hint
                        invoke is_float_type
                        if r0 ~= 0 then
                            s_res := s_hint
                        end
                    end
                end
                goto .store
            end

            // sizeof / alignof / offsetof -> usize
            if s_kind == defs.NK_SIZEOF then
                goto .do_layout_q
            end
            if s_kind == defs.NK_ALIGNOF then
                goto .do_layout_q
            end
            if s_kind == defs.NK_OFFSETOF then
            .do_layout_q:
                a0 := s_nid
                invoke eval_const_expr
                s_res = defs.TY_ID_USIZE
                goto .store
            end

            // Unary operators
            if s_kind == defs.NK_UNARY then
                t0:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.tmp1] = t0

                // &x: address-of (validate lvalue/Sym.kind, mark base local SFLG_ADDR_TAKEN / NFLG_ADDR_TAKEN & flow_init)
                if t0 == defs.OP_ADDR then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    mem64[stack + frame.tmp2] = a0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.kind]
                    if t1 == defs.NK_IDENT then
                        mem64[stack + frame.lt] = r0
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke lookup_sym
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_unk_ident
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        t1 = mem64[stack + frame.lt]
                        mem32[t1 + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        mem64[stack + frame.rt] = r0
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_SH_EMIT then
                            s_res = mem64[state + defs.State.ty_const_u8_ptr]
                            goto .store
                        end
                        if t0 == defs.SYMK_PIN then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_pin
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        if t0 ~= defs.SYMK_LOCAL then
                            if t0 ~= defs.SYMK_PARAM then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_bad_addr
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                                goto .store
                            end
                        end
                        t0 = mem32[r0 + defs.Sym.flags]
                        movi @t1, defs.SFLG_REG_LOCAL
                        t0 &= t1
                        if t0 ~= 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_reg
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        r0 = mem64[stack + frame.rt]
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        movi @t1, defs.SFLG_ADDR_TAKEN | defs.SFLG_INIT
                        t0 |= t1
                        mem32[r0 + defs.Sym.flags] = t0:32
                        s_res:32 = mem32[r0 + defs.Sym.type_id]
                        t1 = mem64[stack + frame.lt]
                        mem32[t1 + defs.AstNode.type_id] = s_res:32
                        t0:32 = mem32[r0 + defs.Sym.node_id]
                        if t0 ~= 0 then
                            a0 := t0
                            invoke parser.node_ptr
                            t1:32 = mem32[r0 + defs.AstNode.flags]
                            t1 |= defs.NFLG_ADDR_TAKEN
                            mem32[r0 + defs.AstNode.flags] = t1:32
                        end
                        r0 = mem64[stack + frame.rt]
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_LOCAL then
                            a0:32 = mem32[r0 + defs.Sym.slot]
                            invoke flow_set_init
                        end
                    else
                        a0 = mem64[stack + frame.tmp2]
                        a1 = 0
                        invoke check_expr
                        s_res := r0
                        if s_res == defs.TY_ID_ERROR then
                            goto .store
                        end
                        a0 = mem64[stack + frame.tmp2]
                        invoke mark_lval_addr_taken
                        if r0 == 3 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_reg
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        elseif r0 == 2 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_pin
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        elseif r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_addr
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                    end
                    if s_res == defs.TY_ID_ERROR then
                        goto .store
                    end
					a0 = mem64[stack + frame.tmp2]
					invoke parser.node_ptr
					t0 = mem32[r0 + defs.AstNode.kind]
					if t0 == defs.NK_INDEX then
						a0 = mem32[r0 + defs.AstNode.a]
						invoke parser.node_ptr
						t0 = mem32[r0 + defs.AstNode.flags]
						t0 &= defs.NFLG_STATIC_ARRAY
						if t0 ~= 0 then
							t0 = mem32[s_np + defs.AstNode.flags]
							t0 |= defs.NFLG_CONST_PTR
							mem32[s_np + defs.AstNode.flags] = t0:32
						end
					end
                    a0 = mem64[stack + frame.tmp2]
                    invoke is_lval_const
                    a1 := r0
                    a0 := s_res
                    a2 = mem64[stack + frame.line]
                    invoke intern_ptr_type
                    s_res := r0
                    goto .store
                end

                // p.*: postfix deref
                if t0 == defs.OP_DEREF then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    s_res := r0
                    if s_res == defs.TY_ID_ERROR then
                        goto .store
                    end
                    a0 := s_res
                    invoke is_ptr_type
                    if r0 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_deref
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    a0 := s_res
                    invoke type_ptr
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                    goto .store
                end

                // not x
                if t0 == defs.OP_NOT then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = defs.TY_ID_BOOL
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        if r0 ~= defs.TY_ID_BOOL then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_unary
                            invoke hsys.diag_err
                        end
                    end
                    s_res = defs.TY_ID_BOOL
                    goto .store
                end

                // -x, ~x
                t0 = mem64[stack + frame.tmp1]
                if t0 == defs.OP_NEG then
                    if s_hint ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_INT_LIT then
                            t0 = mem64[r0 + defs.AstNode.val]
                            mem64[stack + frame.tmp2] = t0
                            a0 := s_hint
                            invoke unwrap_distinct
                            mem64[stack + frame.lt] = r0
                            a0 := r0
                            addr.near @a1, s_max
                            a2 = 3
                            invoke integer_limit
                            if r1 ~= 0 then
                                t0 = mem64[stack + frame.tmp2]
                                if t0 ~= 0 then
                                    if t0 <=u r0 then
                                        a0 = mem64[stack + frame.lt]
                                        invoke type_ptr
                                        t1:32 = mem32[r0 + defs.TypeDesc.kind]
                                        if t1 == defs.TY_UINT then
                                            a0 = mem64[stack + frame.line]
                                            addr.near @a1, m_int_range
                                            invoke hsys.diag_err
                                        end
                                        a0 = mem64[stack + frame.lt]
                                        addr.near @a1, s_max
                                        a2 = 3
                                        invoke integer_limit
                                    end
                                end
                                t0 = mem64[stack + frame.tmp2]
                                if t0 >u r0 then
                                    r0 += 1
                                    if t0 == r0 then
                                        a0 = mem64[stack + frame.lt]
                                        invoke type_ptr
                                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                                        if t0 == defs.TY_INT then
                                            a0:32 = mem32[s_np + defs.AstNode.a]
                                            a1 = 0
                                            invoke check_expr
                                            s_res := s_hint
                                            goto .store
                                        end
                                    end
                                    a0 = mem64[stack + frame.line]
                                    addr.near @a1, m_int_range
                                    invoke hsys.diag_err
                                end
                            end
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_hint
                invoke check_expr
                s_res := r0
                if s_res ~= defs.TY_ID_ERROR then
                    if s_res == defs.TY_ID_UNTYPED_FLOAT then
                        t0 = mem64[stack + frame.tmp1]
                        if t0 ~= defs.OP_NEG then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_unary
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                        else
                            invoke mark_mod_uses_fp
                        end
                    elseif s_res ~= defs.TY_ID_UNTYPED_INT then
                        a0 := s_res
                        invoke unwrap_distinct
                        a0 := r0
                        invoke is_int_type
                        if r0 == 0 then
                            t0 = mem64[stack + frame.tmp1]
                            if t0 == defs.OP_NEG then
                                a0 := s_res
                                invoke is_float_type
                                if r0 ~= 0 then
                                    invoke mark_mod_uses_fp
                                    goto .store
                                end
                                a0 := s_res
                                invoke is_vec_type
                                if r0 ~= 0 then
                                    a0 := s_res
                                    invoke type_ptr
                                    t1:32 = mem32[r0 + defs.TypeDesc.elem]
                                    if s_res >=u defs.TY_ID_I16X8 then
                                        goto .bad_vec_unary
                                    elseif t1 == defs.TY_ID_U8 then
                                        a0 = mem64[stack + frame.line]
                                        addr.near @a1, m_bad_byte_vec
                                        invoke hsys.diag_err
                                        s_res = defs.TY_ID_ERROR
                                        goto .store
                                    end
                                    invoke mark_mod_uses_fp
                                    goto .store
                                end
                            elseif t0 == defs.OP_BITNOT then
                                a0 := s_res
                                invoke is_vec_type
                                if r0 ~= 0 then
                                    a0 := s_res
                                    invoke type_ptr
                                    t1:32 = mem32[r0 + defs.TypeDesc.elem]
                                    if s_res >=u defs.TY_ID_I16X8 then
                                        goto .bad_vec_unary
                                    elseif t1 ~= defs.TY_ID_F32 then
                                        invoke mark_mod_uses_fp
                                        goto .store
                                    end
                                end
                            end
                            .bad_vec_unary:
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_unary
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                        end
                    end
                end
                goto .store
            end

            // Binary operators
            if s_kind == defs.NK_BINARY then
                t0:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.tmp1] = t0

                // Boolean logical: and / or
                if t0 == defs.OP_AND then
                    goto .bin_logic
                end
                if t0 == defs.OP_OR then
                .bin_logic:
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = defs.TY_ID_BOOL
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        if r0 ~= defs.TY_ID_BOOL then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_binary
                            invoke hsys.diag_err
                        end
                    end
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 = defs.TY_ID_BOOL
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        if r0 ~= defs.TY_ID_BOOL then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_binary
                            invoke hsys.diag_err
                        end
                    end
                    s_res = defs.TY_ID_BOOL
                    goto .store
                end

                // Comparisons: ==, ~=, <, <=, >, >=
                if t0 >=u defs.OP_EQ then
                    if t0 <=u defs.OP_GE then
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke ambiguous_operand
                        if r0 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            invoke ambiguous_operand
                        end
                        if r0 ~= 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_ambig_op
                            invoke hsys.diag_err
                        end
                        t0 = mem64[stack + frame.tmp1]

                        // If LHS is context-inferred .Variant, check RHS first to anchor enum type
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_ENUM_DOT then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 = 0
                            invoke check_expr
                            mem64[stack + frame.rt] = r0

                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 = mem64[stack + frame.rt]
                            invoke check_expr
                            mem64[stack + frame.lt] = r0
                        else
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 = 0
                            invoke check_expr
                            mem64[stack + frame.lt] = r0

                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 = mem64[stack + frame.lt]
                            if a1 == defs.TY_ID_UNTYPED_INT then
                                a1 = 0
                            elseif a1 == defs.TY_ID_UNTYPED_FLOAT then
                                a1 = 0
                            elseif a1 == defs.TY_ID_NIL then
                                a1 = 0
                            end
                            invoke check_expr
                            mem64[stack + frame.rt] = r0
                        end

                        // Reconcile untyped left with typed right
                        t0 = mem64[stack + frame.lt]
                        t1 = mem64[stack + frame.rt]
                        if t0 == defs.TY_ID_UNTYPED_INT then
                            if t1 == defs.TY_ID_UNTYPED_INT then
                                t0 = defs.TY_ID_U64
                                t1 = defs.TY_ID_U64
                                mem64[stack + frame.lt] = t0
                                mem64[stack + frame.rt] = t1
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                a1 = defs.TY_ID_U64
                                invoke concretize_untyped
                                a0:32 = mem32[s_np + defs.AstNode.b]
                                a1 = defs.TY_ID_U64
                                invoke concretize_untyped
                            else
                                a0 := t1
                                invoke is_int_type
                                if r0 ~= 0 then
                                    t1 = mem64[stack + frame.rt]
                                    mem64[stack + frame.lt] = t1
                                    a0:32 = mem32[s_np + defs.AstNode.a]
                                    a1 := t1
                                    invoke concretize_untyped
                                end
                            end
                        elseif t0 == defs.TY_ID_UNTYPED_FLOAT then
                            if t1 == defs.TY_ID_UNTYPED_FLOAT then
                                t0 = defs.TY_ID_F64
                                t1 = defs.TY_ID_F64
                                mem64[stack + frame.lt] = t0
                                mem64[stack + frame.rt] = t1
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                a1 = defs.TY_ID_F64
                                invoke concretize_untyped
                                a0:32 = mem32[s_np + defs.AstNode.b]
                                a1 = defs.TY_ID_F64
                                invoke concretize_untyped
                            else
                                a0 := t1
                                invoke is_float_type
                                if r0 ~= 0 then
                                    t1 = mem64[stack + frame.rt]
                                    mem64[stack + frame.lt] = t1
                                    a0:32 = mem32[s_np + defs.AstNode.a]
                                    a1 := t1
                                    invoke concretize_untyped
                                end
                            end
                        elseif t0 == defs.TY_ID_NIL then
                            a0 := t1
                            invoke is_ptr_type
                            if r0 ~= 0 then
                                t1 = mem64[stack + frame.rt]
                                mem64[stack + frame.lt] = t1
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                invoke parser.node_ptr
                                t1 = mem64[stack + frame.rt]
                                mem32[r0 + defs.AstNode.type_id] = t1:32
                            end
                        end

                        // Coerce imported integer SYMK_CONST on LHS to match RHS integer type
                        t0 = mem64[stack + frame.lt]
                        t1 = mem64[stack + frame.rt]
                        if t0 ~= t1 then
                            a0 := t0
                            invoke is_int_type
                            if r0 ~= 0 then
                                a0 = mem64[stack + frame.rt]
                                invoke is_int_type
                                if r0 ~= 0 then
                                    a0:32 = mem32[s_np + defs.AstNode.a]
                                    invoke parser.node_ptr
                                    t0:32 = mem32[r0 + defs.AstNode.kind]
                                    if t0 == defs.NK_FIELD then
                                        a0:32 = mem32[r0 + defs.AstNode.d]
                                        if a0 ~= 0 then
                                            invoke sym_ptr
                                            t0:32 = mem32[r0 + defs.Sym.kind]
                                            if t0 == defs.SYMK_CONST then
                                                t0:32 = mem32[r0 + defs.Sym.scope]
                                                movi @t1, interop.INTEROP_SCOPE_CLOSED
                                                if t0 == t1 then
                                                    t1 = mem64[stack + frame.rt]
                                                    mem64[stack + frame.lt] = t1
                                                    a0:32 = mem32[s_np + defs.AstNode.a]
                                                    invoke parser.node_ptr
                                                    t1 = mem64[stack + frame.rt]
                                                    mem32[r0 + defs.AstNode.type_id] = t1:32
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end

                        // Check compatibility
                        a0 = mem64[stack + frame.lt]
                        a1 = mem64[stack + frame.rt]
                        invoke types_compatible
                        if r0 == 0 then
                            a0 = mem64[stack + frame.rt]
                            a1 = mem64[stack + frame.lt]
                            invoke types_compatible
                            if r0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_bad_binary
                                invoke hsys.diag_err
                            end
                        end

                        a0 = mem64[stack + frame.lt]
                        invoke is_float_type
                        if r0 ~= 0 then
                            invoke mark_mod_uses_fp
                        else
                            a0 = mem64[stack + frame.lt]
                            invoke is_vec_type
                            if r0 ~= 0 then
                                invoke mark_mod_uses_fp
                            end
                        end

                        // Reject aggregate == / ~= comparisons (comparing addresses silently is a bug)
                        a0 = mem64[stack + frame.lt]
                        if a0 ~= 0 then
                            if a0 ~= defs.TY_ID_ERROR then
                                invoke type_ptr
                                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                                if t0 == defs.TY_STRUCT then
                                    goto .cmp_bad_agg
                                elseif t0 == defs.TY_ARRAY then
                                .cmp_bad_agg:
                                    a0 = mem64[stack + frame.line]
                                    addr.near @a1, m_bad_binary
                                    invoke hsys.diag_err
                                elseif t0 == defs.TY_VEC then
                                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                                    if t0 == defs.TY_ID_U8 then
                                        a0 = mem64[stack + frame.line]
                                        addr.near @a1, m_bad_binary
                                        invoke hsys.diag_err
                                    end
                                end
                            end
                        end

                        // Ordered comparisons require integer or float types
                        t0 = mem64[stack + frame.tmp1]
                        if t0 >=u defs.OP_LT then
                            a0 = mem64[stack + frame.lt]
                            if a0 ~= 0 then
                                if a0 ~= defs.TY_ID_ERROR then
                                    invoke is_int_type
                                    if r0 == 0 then
                                        a0 = mem64[stack + frame.lt]
                                        invoke is_float_type
                                        if r0 == 0 then
                                            a0 = mem64[stack + frame.line]
                                            addr.near @a1, m_bad_binary
                                            invoke hsys.diag_err
                                        end
                                    end
                                end
                            end
                        end
                        t0 = mem64[stack + frame.tmp1]
                        s_res = mem64[stack + frame.lt]
                        match s_res
                            when defs.TY_ID_I32X4, defs.TY_ID_U32X4 then
                                if t0 == defs.OP_EQ then
                                    if s_hint ~= defs.TY_ID_BOOL then
                                        goto .store
                                    end
                                end
                            when defs.TY_ID_I16X8, defs.TY_ID_U16X8, defs.TY_ID_I64X2 then
                                if t0 == defs.OP_EQ then
                                    goto .store
                                end
                                goto .bad_vector_op
                            when defs.TY_ID_F64X2 goto .bad_vector_op
                        end
                        s_res = defs.TY_ID_BOOL
                        goto .store
                    end
                end

                // Arithmetic / bitwise / shifts
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 := s_hint
                invoke check_expr
                mem64[stack + frame.lt] = r0

                a1 := r0
                if a1 == 0 then
                    a1 := s_hint
                elseif a1 == defs.TY_ID_UNTYPED_INT then
                    a1 := s_hint
                elseif a1 == defs.TY_ID_UNTYPED_FLOAT then
                    a1 := s_hint
                else
                    a0 := a1
                    invoke is_vec_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.lt]
                        invoke type_ptr
                        a1:32 = mem32[r0 + defs.TypeDesc.elem]
                    else
                        a1 = mem64[stack + frame.lt]
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke check_expr
                mem64[stack + frame.rt] = r0

                // Elementwise vector arithmetic: (V, V), (V, scalar), (scalar, V) for +, -, *, /
                a0 = mem64[stack + frame.lt]
                invoke is_vec_type
                if r0 ~= 0 then
                    goto .bin_vec
                end
                a0 = mem64[stack + frame.rt]
                invoke is_vec_type
                if r0 ~= 0 then
                .bin_vec:
                    a0 = mem64[stack + frame.lt]
                    invoke is_vec_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.lt]
                    else
                        a0 = mem64[stack + frame.rt]
                    end
                    s_res := a0
                    t0 = mem64[stack + frame.tmp1]
                    match s_res
                        when defs.TY_ID_I32X4, defs.TY_ID_U32X4 then
                            match t0
                                when defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR goto .vector_pair
                            end
                        when defs.TY_ID_I16X8, defs.TY_ID_U16X8, defs.TY_ID_I64X2 then
                            if t0 == defs.OP_MUL then
                                if s_res == defs.TY_ID_I64X2 then
                                    goto .bad_vector_op
                                end
                            end
                            match t0
                                when defs.OP_ADD, defs.OP_SUB, defs.OP_MUL, defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR goto .vector_pair
                                else goto .bad_vector_op
                            end
                        when defs.TY_ID_F64X2 then
                            match t0
                                when defs.OP_ADD, defs.OP_SUB, defs.OP_MUL, defs.OP_DIV goto .vector_pair
                                else goto .bad_vector_op
                            end
                        when defs.TY_ID_U8X16 then
                            if t0 == defs.OP_ADD then
                                goto .vector_pair
                            elseif t0 == defs.OP_SUB then
                                .vector_pair:
                                t1 = mem64[stack + frame.lt]
                                if t1 == s_res then
                                    t1 = mem64[stack + frame.rt]
                                    if t1 == s_res then
                                        invoke mark_mod_uses_fp
                                        goto .store
                                    end
                                end
                                goto .bad_vector_op
                            end
                    end
                    a0 := s_res
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                    if t0 == defs.TY_ID_U8 then
                        s_res = mem64[stack + frame.lt]
                        a0 := s_res
                        invoke is_vec_type
                        if r0 == 0 then
                            goto .bad_bytes
                        end
                        invoke mark_mod_uses_fp
                        t0 = mem64[stack + frame.tmp1]
                        match t0
                            when defs.OP_SHL, defs.OP_SHR then
                                a0 = mem64[stack + frame.rt]
                                invoke is_int_type
                                if r0 == 0 then
                                    goto .bad_shift
                                end
                                a0 = mem32[s_np + defs.AstNode.b]
                                invoke eval_const_expr
                                if r1 == 0 then
                                    goto .bad_shift
                                elseif r0 == 0 then
                                    goto .bad_shift
                                elseif r0 >u 7 then
                                    .bad_shift:
                                    addr.near @a1, m_byte_shift
                                    goto .byte_error
                                end
                                mem64[s_np + defs.AstNode.val] = r0
                                goto .store
                            when defs.OP_BITAND, defs.OP_BITOR, defs.OP_BITXOR then
                                t1 = mem64[stack + frame.rt]
                                if t1 == s_res then
                                    goto .store
                                elseif t1 == defs.TY_ID_U8 then
                                    // Normalize the scalar RHS to the existing splat constructor.
                                    a0 = defs.NK_CALL
                                    a1 = mem64[stack + frame.line]
                                    invoke parser.alloc_node
                                    if r0 == 0 then
                                        goto .bad_bytes
                                    end
                                    mem64[stack + frame.tmp2] = r0
                                    a0 := r0
                                    invoke parser.node_ptr
                                    t0 = defs.INTR_VEC_CTOR
                                    mem32[r0 + defs.AstNode.op] = t0:32
                                    t0 = mem32[s_np + defs.AstNode.b]
                                    mem32[r0 + defs.AstNode.b] = t0:32
                                    t0 = 1
                                    mem32[r0 + defs.AstNode.c] = t0:32
                                    mem32[r0 + defs.AstNode.type_id] = s_res:32
                                    t0 = mem64[stack + frame.tmp2]
                                    mem32[s_np + defs.AstNode.b] = t0:32
                                    goto .store
                                end
                        end
                        .bad_bytes:
                        addr.near @a1, m_bad_byte_vec
                        .byte_error:
                        a0 = mem64[stack + frame.line]
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    t0 = mem64[stack + frame.tmp1]
                    if t0 ~= defs.OP_ADD then
                        if t0 ~= defs.OP_SUB then
                            if t0 ~= defs.OP_MUL then
                                if t0 ~= defs.OP_DIV then
                                    .bad_vector_op:
                                    a0 = mem64[stack + frame.line]
                                    addr.near @a1, m_bad_binary
                                    invoke hsys.diag_err
                                    s_res = defs.TY_ID_ERROR
                                    goto .store
                                end
                            end
                        end
                    end
                    invoke mark_mod_uses_fp
                    a0 = mem64[stack + frame.lt]
                    invoke is_vec_type
                    if r0 ~= 0 then
                        s_res = mem64[stack + frame.lt]
                        t1 = mem64[stack + frame.rt]
                        if t1 == defs.TY_ID_ERROR then
                            goto .store
                        end
                        if t1 == s_res then
                            goto .store
                        end
                        a0 := s_res
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.elem]
                        mem64[stack + frame.tmp2] = t0
                        t1 = mem64[stack + frame.rt]
                        if t1 == defs.TY_ID_UNTYPED_INT then
                            if t0 == defs.TY_ID_I32 then
                                goto .bin_vec_fix_r
                            elseif t0 == defs.TY_ID_U32 then
                            .bin_vec_fix_r:
                                a0:32 = mem32[s_np + defs.AstNode.b]
                                a1 = mem64[stack + frame.tmp2]
                                invoke concretize_untyped
                                goto .store
                            end
                        elseif t1 == defs.TY_ID_UNTYPED_FLOAT then
                            if t0 == defs.TY_ID_F32 then
                                goto .bin_vec_fix_r
                            end
                        end
                        if t1 ~= t0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_binary
                            invoke hsys.diag_err
                        end
                        goto .store
                    else
                        // (scalar, V)
                        s_res = mem64[stack + frame.rt]
                        t1 = mem64[stack + frame.lt]
                        if t1 == defs.TY_ID_ERROR then
                            goto .store
                        end
                        a0 := s_res
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.elem]
                        mem64[stack + frame.tmp2] = t0
                        t1 = mem64[stack + frame.lt]
                        if t1 == defs.TY_ID_UNTYPED_INT then
                            if t0 == defs.TY_ID_I32 then
                                goto .bin_vec_fix_l
                            elseif t0 == defs.TY_ID_U32 then
                            .bin_vec_fix_l:
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                a1 = mem64[stack + frame.tmp2]
                                invoke concretize_untyped
                                goto .store
                            end
                        elseif t1 == defs.TY_ID_UNTYPED_FLOAT then
                            if t0 == defs.TY_ID_F32 then
                                goto .bin_vec_fix_l
                            end
                        end
                        if t1 ~= t0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_binary
                            invoke hsys.diag_err
                        end
                        goto .store
                    end
                end

                t0 = mem64[stack + frame.lt]
                t1 = mem64[stack + frame.rt]
                if t0 == defs.TY_ID_UNTYPED_INT then
                    if t1 ~= defs.TY_ID_UNTYPED_INT then
                        a0 := t1
                        invoke is_int_type
                        if r0 ~= 0 then
                            t1 = mem64[stack + frame.rt]
                            mem64[stack + frame.lt] = t1
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 := t1
                            invoke concretize_untyped
                        end
                    end
                elseif t0 == defs.TY_ID_UNTYPED_FLOAT then
                    if t1 == defs.TY_ID_UNTYPED_FLOAT then
                        // Keep TY_ID_UNTYPED_FLOAT so enclosing context (e.g. (1.0 + 1.0) * f32x4) can concretize to f32
                    else
                        a0 := t1
                        invoke is_float_type
                        if r0 ~= 0 then
                            t1 = mem64[stack + frame.rt]
                            mem64[stack + frame.lt] = t1
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 := t1
                            invoke concretize_untyped
                        end
                    end
                end
                t1 = mem64[stack + frame.rt]
                if t1 == defs.TY_ID_UNTYPED_INT then
                    t0 = mem64[stack + frame.lt]
                    if t0 ~= defs.TY_ID_UNTYPED_INT then
                        a0 := t0
                        invoke is_int_type
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.lt]
                            mem64[stack + frame.rt] = t0
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := t0
                            invoke concretize_untyped
                        end
                    end
                elseif t1 == defs.TY_ID_UNTYPED_FLOAT then
                    t0 = mem64[stack + frame.lt]
                    if t0 ~= defs.TY_ID_UNTYPED_FLOAT then
                        a0 := t0
                        invoke is_float_type
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.lt]
                            mem64[stack + frame.rt] = t0
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := t0
                            invoke concretize_untyped
                        end
                    end
                end

                // Coerce imported integer SYMK_CONST on LHS to match RHS integer type
                s_res = mem64[stack + frame.lt]
                t1 = mem64[stack + frame.rt]
                if s_res ~= t1 then
                    a0 := s_res
                    invoke is_int_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.rt]
                        invoke is_int_type
                        if r0 ~= 0 then
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            if t0 == defs.NK_FIELD then
                                a0:32 = mem32[r0 + defs.AstNode.d]
                                if a0 ~= 0 then
                                    invoke sym_ptr
                                    t0:32 = mem32[r0 + defs.Sym.kind]
                                    if t0 == defs.SYMK_CONST then
                                        t0:32 = mem32[r0 + defs.Sym.scope]
                                        movi @t1, interop.INTEROP_SCOPE_CLOSED
                                        if t0 == t1 then
                                            t1 = mem64[stack + frame.rt]
                                            mem64[stack + frame.lt] = t1
                                            a0:32 = mem32[s_np + defs.AstNode.a]
                                            invoke parser.node_ptr
                                            t1 = mem64[stack + frame.rt]
                                            mem32[r0 + defs.AstNode.type_id] = t1:32
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                s_res = mem64[stack + frame.lt]
                t1 = mem64[stack + frame.rt]
                if s_res == defs.TY_ID_ERROR then
                    goto .store
                end
                if t1 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                if s_res ~= t1 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_binary
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                else
                    t0 = mem64[stack + frame.tmp1]
                    if t0 == defs.OP_DIV then
                        if s_res ~= defs.TY_ID_UNTYPED_INT then
                            if s_res == defs.TY_ID_UNTYPED_FLOAT then
                                invoke mark_mod_uses_fp
                            else
                                a0 := s_res
                                invoke is_int_type
                                if r0 == 0 then
                                    a0 := s_res
                                    invoke is_float_type
                                    if r0 == 0 then
                                        a0 = mem64[stack + frame.line]
                                        addr.near @a1, m_bad_binary
                                        invoke hsys.diag_err
                                        s_res = defs.TY_ID_ERROR
                                    else
                                        invoke mark_mod_uses_fp
                                    end
                                end
                            end
                        end
                    elseif t0 == defs.OP_MOD then
                        if s_res ~= defs.TY_ID_UNTYPED_INT then
                            a0 := s_res
                            invoke is_int_type
                            if r0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_bad_binary
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                            end
                        end
                    elseif s_res ~= defs.TY_ID_UNTYPED_INT then
                        a0 := s_res
                        invoke is_int_type
                        if r0 == 0 then
                            a0 := s_res
                            invoke is_float_type
                            if s_res == defs.TY_ID_UNTYPED_FLOAT then
                                r0 = 1
                            end
                            if r0 ~= 0 then
                                t0 = mem64[stack + frame.tmp1]
                                if t0 == defs.OP_ADD then
                                    invoke mark_mod_uses_fp
                                elseif t0 == defs.OP_SUB then
                                    invoke mark_mod_uses_fp
                                elseif t0 == defs.OP_MUL then
                                    invoke mark_mod_uses_fp
                                else
                                    a0 = mem64[stack + frame.line]
                                    addr.near @a1, m_bad_binary
                                    invoke hsys.diag_err
                                    s_res = defs.TY_ID_ERROR
                                end
                            else
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_bad_binary
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                            end
                        end
                    end
                end
                goto .store
            end

            // Cast: expr as Type
            if s_kind == defs.NK_CAST then
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke resolve_type
                s_res := r0
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                mem64[stack + frame.lt] = r0
                if s_res ~= defs.TY_ID_ERROR then
                    if r0 ~= defs.TY_ID_ERROR then
                        // Concrete type for untyped literals in casts
                        if r0 == defs.TY_ID_UNTYPED_FLOAT then
                            t0 = defs.TY_ID_F64
                            mem64[stack + frame.lt] = t0
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 = defs.TY_ID_F64
                            invoke concretize_untyped
                        elseif r0 == defs.TY_ID_UNTYPED_INT then
                            a0 := s_res
                            invoke is_float_type
                            if r0 ~= 0 then
                                t0 = defs.TY_ID_I64
                                mem64[stack + frame.lt] = t0
                                a0:32 = mem32[s_np + defs.AstNode.a]
                                a1 = defs.TY_ID_I64
                                invoke concretize_untyped
                            end
                        end
                        // Mark module uses FP if either source or target is float
                        a0 := s_res
                        invoke is_float_type
                        if r0 ~= 0 then
                            invoke mark_mod_uses_fp
                        else
                            a0 = mem64[stack + frame.lt]
                            invoke is_float_type
                            if r0 ~= 0 then
                                invoke mark_mod_uses_fp
                            end
                        end
						// A direct reference to static data cannot grant write access.
						a0 = mem32[s_np + defs.AstNode.a]
						invoke parser.node_ptr
						t0 = mem32[r0 + defs.AstNode.flags]
						t0 &= defs.NFLG_CONST_PTR
						if t0 ~= 0 then
							a0 := s_res
							invoke type_ptr
							t0 = mem32[r0 + defs.TypeDesc.kind]
							if t0 == defs.TY_PTR then
								a0 = mem64[stack + frame.line]
								addr.near @a1, m_bad_cast
								invoke hsys.diag_err
								s_res = defs.TY_ID_ERROR
								goto .store
							end
						end
                        // Reject casts involving structs/arrays/void
                        a0 := s_res
                        invoke is_scalar_type
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_cast
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                        else
                            a0 = mem64[stack + frame.lt]
                            invoke is_scalar_type
                            if r0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_bad_cast
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                            end
                        end
                    end
                end
                goto .store
            end

            // Field access: EnumName.Variant, mod(.sub)*.Enum.Variant, mod(.sub)*.CONST/fn, sh_lbl.META, or s.field / auto-deref p.field
            if s_kind == defs.NK_FIELD then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke resolve_prim_name
                    if r0 ~= 0 then
                        mem64[stack + frame.tmp2] = r0
                        a0 := r0
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke integer_limit
                        if r1 ~= 0 then
                            mem64[s_np + defs.AstNode.val] = r0
                            t0 = defs.NK_INT_LIT
                            mem32[s_np + defs.AstNode.kind] = t0:32
                            s_res = mem64[stack + frame.tmp2]
                            goto .store
                        end
                    end
                end
                // Check arbitrary-depth qualifier chain first (mod.sub..., Enum, TypeAlias->Enum)
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke sema_reexp.resolve_mod_chain
                if r0 ~= 0 then
                    mem64[stack + frame.tmp2] = r0
                    a0 := r0
                    invoke sym_ptr
                    mem64[stack + frame.tmp1] = r0
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_TYPE_ALIAS then
                        a0:32 = mem32[r0 + defs.Sym.type_id]
                        if a0 ~= 0 then
                            invoke type_ptr
                            t1:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t1 == defs.TY_ENUM then
                                a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                                invoke sym_ptr
                                mem64[stack + frame.tmp1] = r0
                                t0 = defs.SYMK_ENUM
                            else
                                t0 = defs.SYMK_TYPE_ALIAS
                            end
                        end
                    end
                    if t0 == defs.SYMK_ENUM then
                        t1 = mem64[stack + frame.tmp1]
                        s_res:32 = mem32[t1 + defs.Sym.type_id]
                        a0 := s_res
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke lookup_field
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_unk_variant
                            invoke hsys.diag_err
                            s_res = 0
                            goto .store
                        end
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        t0 = mem64[r0 + defs.Sym.val]
                        mem64[s_np + defs.AstNode.val] = t0
                        goto .store
                    elseif t0 == defs.SYMK_MODULE then
                        goto .chk_mod_const
                    elseif t0 == defs.SYMK_NAMESPACE then
                    .chk_mod_const:
                        a0 = mem64[stack + frame.tmp2]
                        a1 = mem64[s_np + defs.AstNode.ptr]
                        a2 = mem64[s_np + defs.AstNode.len]
                        invoke interop.lookup_mod_member
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_unk_member
                            invoke hsys.diag_err
                            s_res = 0
                            goto .store
                        end
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_CONST then
                            t1 = mem64[r0 + defs.Sym.val]
                            mem64[s_np + defs.AstNode.val] = t1
                            s_res:32 = mem32[r0 + defs.Sym.type_id]
							t0 = mem32[r0 + defs.Sym.flags]
							t0 &= defs.SFLG_STATIC_ARRAY
							if t0 ~= 0 then
								goto .static_ref
							end
                            t1:32 = mem32[r0 + defs.Sym.scope]
                            if s_hint ~= 0 then
                                if s_res == defs.TY_ID_UNTYPED_INT then
                                    a0 := s_hint
                                    invoke is_int_type
                                    if r0 ~= 0 then
                                        s_res := s_hint
                                    end
                                elseif s_res == defs.TY_ID_UNTYPED_FLOAT then
                                    a0 := s_hint
                                    invoke is_float_type
                                    if r0 ~= 0 then
                                        s_res := s_hint
                                    end
                                else
                                    movi @a0, interop.INTEROP_SCOPE_CLOSED
                                    if t1 == a0 then
                                        a0 := s_res
                                        invoke is_int_type
                                        if r0 ~= 0 then
                                            a0 := s_hint
                                            invoke is_int_type
                                            if r0 ~= 0 then
                                                s_res := s_hint
                                            end
                                        end
                                    end
                                end
                            end
                            goto .store
                        elseif t0 == defs.SYMK_IMPORT_FUNC then
                            goto .mod_fn_val
                        elseif t0 == defs.SYMK_FUNC then
                        .mod_fn_val:
                            a0:32 = mem32[s_np + defs.AstNode.d]
                            a1 = mem64[stack + frame.line]
                            invoke fn_sym_to_type
                            s_res := r0
                            goto .store
                        end
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_unk_member
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                end
                // Check SYMK_SH_EMIT metadata access (`sh_lbl.SIZE`, etc.)
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    invoke lookup_sym
                    if r0 ~= 0 then
                        mem64[stack + frame.tmp2] = r0
                        a0 := r0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_SH_EMIT then
                            a0 = mem64[s_np + defs.AstNode.ptr]
                            a1 = mem64[s_np + defs.AstNode.len]
                            invoke sh.is_shader_meta_field
                            if r0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_unk_field
                                invoke hsys.diag_err
                                s_res = 0
                                goto .store
                            end
                            t1 = mem64[stack + frame.tmp2]
                            mem32[s_np + defs.AstNode.d] = t1:32
                            t0 = 2
                            mem32[s_np + defs.AstNode.op] = t0:32
                            s_res = defs.TY_ID_UNTYPED_INT
                            goto .store
                        end
                    end
                end

                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                s_res := r0
                if s_res == defs.TY_ID_ERROR then
                    goto .store
                end
                // Auto-deref 1 level if *Struct or *const Struct (or *Vec / *const Vec)
                a0 := s_res
                invoke is_ptr_type
                if r0 ~= 0 then
                    a0 := s_res
                    invoke type_ptr
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                end
                a0 := s_res
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_SPAN then
                    goto .span_field
                end
                if t0 == defs.TY_CONST_SPAN then
                .span_field:
                    mem64[stack + frame.tmp1] = t0
                    mem64[stack + frame.tmp2] = r0
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    addr.near @a2, s_len
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = 8
                        mem64[s_np + defs.AstNode.val] = t0
                        s_res = defs.TY_ID_USIZE
                        goto .store
                    end
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    addr.near @a2, s_ptr
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        t0 = 0
                        mem64[s_np + defs.AstNode.val] = t0
                        t1 = mem64[stack + frame.tmp2]
                        a0:32 = mem32[t1 + defs.TypeDesc.elem]
                        t0 = mem64[stack + frame.tmp1]
                        a1 = 0
                        if t0 == defs.TY_CONST_SPAN then
                            a1 = 1
                        end
                        a2 = mem64[stack + frame.line]
                        invoke intern_ptr_type
                        s_res := r0
                        goto .store
                    end
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_unk_field
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                if t0 == defs.TY_VEC then
                    // Swizzle selectors address 32-bit lanes only.
                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                    match t0
                        when defs.TY_ID_I16, defs.TY_ID_U16, defs.TY_ID_I64, defs.TY_ID_F64 goto .bad_swz
                    end
                    if t0 == defs.TY_ID_U8 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_byte_vec
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    mem64[stack + frame.lt] = t0
                    t0:32 = mem32[r0 + defs.TypeDesc.count]
                    mem64[stack + frame.rt] = t0
                    invoke mark_mod_uses_fp

                    t0 = mem64[s_np + defs.AstNode.len]
                    if t0 <u 1 then
                        goto .bad_swz
                    end
                    if t0 >u 4 then
                        goto .bad_swz
                    end
                    mem64[stack + frame.tmp1] = t0          // out_lanes (packed accumulator in tmp1)
                    t1 = 0
                    mem64[stack + frame.tmp2] = t1          // (set_mask | (seen_mask << 8) | (idx << 16))
                .swz_lp:
                    t1 = mem64[stack + frame.tmp2]
                    t0 := t1
                    t0 >>= 16
                    a0 = mem64[s_np + defs.AstNode.len]
                    if t0 >=u a0 then
                        goto .swz_done
                    end
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a1 += t0
                    a1 = mem8[a1]
                    // Decode char a1 -> a2 = lane (0..5), a0 = set_bit (0, 1, or 2)
                    a0 = 0
                    if a1 == 'x' then
                        a2 = 0
                        a0 = 1
                    elseif a1 == 'y' then
                        a2 = 1
                        a0 = 1
                    elseif a1 == 'z' then
                        a2 = 2
                        a0 = 1
                    elseif a1 == 'w' then
                        a2 = 3
                        a0 = 1
                    elseif a1 == 'r' then
                        a2 = 0
                        a0 = 2
                    elseif a1 == 'g' then
                        a2 = 1
                        a0 = 2
                    elseif a1 == 'b' then
                        a2 = 2
                        a0 = 2
                    elseif a1 == 'a' then
                        a2 = 3
                        a0 = 2
                    elseif a1 == '0' then
                        a2 = 4
                    elseif a1 == '1' then
                        a2 = 5
                    else
                        goto .bad_swz
                    end
                    // Check mixed sets (xyzw vs rgba)
                    t1 = mem64[stack + frame.tmp2]
                    t0 := t1
                    t0 &= 3
                    t0 |= a0
                    if t0 == 3 then
                        goto .bad_swz
                    end
                    t1 |= a0
                    mem64[stack + frame.tmp2] = t1

                    // Check lane bounds & duplicate / const flags
                    if a2 <u 4 then
                        a0 = mem64[stack + frame.rt]
                        if a2 >=u a0 then
                            goto .bad_swz
                        end
                        // seen bit = 1 << (8 + lane)
                        t0 = 1
                        if a2 == 0 then
                            t0 = 256
                        elseif a2 == 1 then
                            t0 = 512
                        elseif a2 == 2 then
                            t0 = 1024
                        else
                            t0 = 2048
                        end
                        t1 = mem64[stack + frame.tmp2]
                        a0 := t1
                        a0 &= t0
                        if a0 ~= 0 then
                            t0 = mem64[stack + frame.tmp1]
                            a0 = 1
                            a0 <<= 20                       // has_dup (1 << 20)
                            t0 |= a0
                            mem64[stack + frame.tmp1] = t0
                        else
                            t1 |= t0
                            mem64[stack + frame.tmp2] = t1
                        end
                    else
                        t0 = mem64[stack + frame.tmp1]
                        a0 = 1
                        a0 <<= 21                           // has_const (1 << 21)
                        t0 |= a0
                        mem64[stack + frame.tmp1] = t0
                    end

                    // Pack lane into tmp1 at bit (4 + idx*4)
                    t1 = mem64[stack + frame.tmp2]
                    t0 := t1
                    t0 >>= 16
                    if t0 == 0 then
                        a2 <<= 4
                    elseif t0 == 1 then
                        a2 <<= 8
                    elseif t0 == 2 then
                        a2 <<= 12
                    else
                        a2 <<= 16
                    end
                    t0 = mem64[stack + frame.tmp1]
                    t0 |= a2
                    mem64[stack + frame.tmp1] = t0

                    t1 = mem64[stack + frame.tmp2]
                    a0 = 1
                    a0 <<= 16                               // idx += 1
                    t1 += a0
                    mem64[stack + frame.tmp2] = t1
                    goto .swz_lp

                .swz_done:
                    t0 = 1
                    mem32[s_np + defs.AstNode.op] = t0:32
                    t0 = 0
                    mem32[s_np + defs.AstNode.d] = t0:32
                    t0 = mem64[stack + frame.tmp1]
                    mem64[s_np + defs.AstNode.val] = t0
                    a1 = mem64[s_np + defs.AstNode.len]
                    a0 = mem64[stack + frame.lt]
                    if a1 == 1 then
                        s_res := a0
                    else
                        invoke vec_type_for
                        s_res := r0
                    end
                    goto .store

                .bad_swz:
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_swizzle
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                if t0 ~= defs.TY_STRUCT then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_field
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := s_res
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                invoke lookup_field
                if r0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_unk_field
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sym_ptr
                t0:32 = mem32[r0 + defs.Sym.slot]
                mem64[s_np + defs.AstNode.val] = t0
                s_res:32 = mem32[r0 + defs.Sym.type_id]
                goto .store
            end

            // Indexing: base[idx]
            if s_kind == defs.NK_INDEX then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                mem64[stack + frame.lt] = r0

                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 = defs.TY_ID_USIZE
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    if r0 == defs.TY_ID_UNTYPED_INT then
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 = defs.TY_ID_USIZE
                        invoke concretize_untyped
                    else
                        a0 := r0
                        invoke is_int_type
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_bad_idx_ty
                            invoke hsys.diag_err
                        end
                    end
                end

                t0 = mem64[stack + frame.lt]
                if t0 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := t0
                invoke type_ptr
                t1:32 = mem32[r0 + defs.TypeDesc.kind]
                if t1 == defs.TY_PTR then
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                    goto .store
                end
                if t1 == defs.TY_CONST_PTR then
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                    goto .store
                end
                if t1 == defs.TY_ARRAY then
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                    goto .store
                end
                if t1 == defs.TY_SPAN then
                    goto .span_index
                end
                if t1 == defs.TY_CONST_SPAN then
                .span_index:
                    mem64[stack + frame.tmp1] = r0
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1:32 = mem32[s_np + defs.AstNode.b]
                    invoke bounds_index
                    if r0 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_span_bounds
                        invoke hsys.diag_err
                    else
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        movi @t1, defs.NFLG_BOUND_PROVEN
                        t0 |= t1
                        mem32[s_np + defs.AstNode.flags] = t0:32
                    end
                    t0 = mem64[stack + frame.tmp1]
                    s_res:32 = mem32[t0 + defs.TypeDesc.elem]
                    goto .store
                end
                a0 = mem64[stack + frame.line]
                addr.near @a1, m_bad_index
                invoke hsys.diag_err
                s_res = defs.TY_ID_ERROR
                goto .store
            end

            if s_kind == defs.NK_SPAN_CTOR then
                addr.near @a0, s_span_kw
                a1 = 4
                invoke lookup_sym
                if r0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    if a0 ~= 0 then
                        mem64[stack + frame.tmp1] = a0
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        mem64[stack + frame.tmp2] = a0
                        invoke parser.node_ptr
                        t0:32 = mem32[s_np + defs.AstNode.b]
                        mem32[r0 + defs.AstNode.next] = t0:32
                        t0 = mem64[stack + frame.tmp1]
                        mem32[s_np + defs.AstNode.a] = t0:32
                        t0 = mem64[stack + frame.tmp2]
                        mem32[s_np + defs.AstNode.b] = t0:32
                        t0 = defs.NK_CALL
                        mem32[s_np + defs.AstNode.kind] = t0:32
                        t0 = 2
                        mem32[s_np + defs.AstNode.c] = t0:32
                        t0 = 0
                        mem32[s_np + defs.AstNode.d] = t0:32
                        s_kind = defs.NK_CALL
                        goto .normal_call
                    end
                end
                goto .span_ctor
            end
            if s_kind == defs.NK_SUBSPAN then
            .span_ctor:
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                if s_kind == defs.NK_SPAN_CTOR then
                    a1 := s_hint
                end
                invoke check_expr
                mem64[stack + frame.lt] = r0
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 = defs.TY_ID_USIZE
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    a0 := r0
                    invoke is_int_type
                    if r0 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_span_type
                        invoke hsys.diag_err
                    end
                end
                if s_kind == defs.NK_SUBSPAN then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 = defs.TY_ID_USIZE
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        a0 := r0
                        invoke is_int_type
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_span_type
                            invoke hsys.diag_err
                        end
                    end
                end
                t0 = mem64[stack + frame.lt]
                if t0 == s_hint then
                    if s_kind == defs.NK_SPAN_CTOR then
                        if t0 ~= 0 then
                            a0 := t0
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_SPAN then
                                s_res := s_hint
                                goto .store
                            end
                            if t0 == defs.TY_CONST_SPAN then
                                s_res := s_hint
                                goto .store
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.lt]
                if t0 == defs.TY_ID_NIL then
                    if s_kind == defs.NK_SPAN_CTOR then
                        if s_hint ~= 0 then
                            a0 := s_hint
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_SPAN then
                                s_res := s_hint
                                goto .store
                            end
                            if t0 == defs.TY_CONST_SPAN then
                                s_res := s_hint
                                goto .store
                            end
                        end
                    end
                    goto .bad_span
                end
                if t0 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := t0
                invoke type_ptr
                mem64[stack + frame.tmp1] = r0
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 == defs.TY_PTR then
                    goto .span_elem
                end
                if t0 == defs.TY_CONST_PTR then
                    goto .span_const_elem
                end
                if s_kind == defs.NK_SUBSPAN then
                    if t0 == defs.TY_SPAN then
                        goto .span_elem
                    end
                    if t0 == defs.TY_CONST_SPAN then
                        goto .span_const_elem
                    end
                    if t0 == defs.TY_ARRAY then
                        goto .span_elem
                    end
                end
                goto .bad_span
            .span_const_elem:
                t1 = 1
                goto .span_intern
            .span_elem:
                t1 = 0
            .span_intern:
                t0 = mem64[stack + frame.tmp1]
                a0:32 = mem32[t0 + defs.TypeDesc.elem]
                a1 := t1
                a2 = mem64[stack + frame.line]
                invoke intern_span_type
                s_res := r0
                goto .store
            .bad_span:
                a0 = mem64[stack + frame.line]
                addr.near @a1, m_span_type
                invoke hsys.diag_err
                s_res = defs.TY_ID_ERROR
                goto .store
            end

            // Function call: f(args...)
        .normal_call:
            if s_kind == defs.NK_CALL then
                a0 = 0
                invoke bounds_kill
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.tmp1] = r0
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    // Enforce `syscalls none` on direct `syscall(...)` calls
                    t1 = mem64[state + defs.State.cur_fn_syscalls_none]
                    if t1 ~= 0 then
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_syscall_ident
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_syscalls_none
                            invoke hsys.diag_err
                        end
                    end
                    t1 = mem64[stack + frame.tmp1]
                    a1 = mem64[t1 + defs.AstNode.len]
                    a0 = mem64[t1 + defs.AstNode.ptr]
                    invoke lookup_sym
                    if r0 == 0 then
                        // Contract specification builtins: old(x), no_*_ovf(a, b), in_range(x, lo, hi)
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_old
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            if a0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_contract
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                                goto .store
                            end
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.next]
                            if t0 ~= 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_contract
                                invoke hsys.diag_err
                            end
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_hint
                            invoke check_expr
                            s_res := r0
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 = mem64[stack + frame.line]
                            invoke check_old_expr
                            goto .store
                        end
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_no_uadd_ovf
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 2
                            goto .spec_bool_fn
                        end
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_no_sadd_ovf
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 2
                            goto .spec_bool_fn
                        end
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_no_umul_ovf
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 2
                            goto .spec_bool_fn
                        end
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_no_smul_ovf
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 2
                            goto .spec_bool_fn
                        end
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        addr.near @a2, s_in_range
                        invoke hsys.streq_cstr
                        if r0 ~= 0 then
                            t1 = 3
                        .spec_bool_fn:
                            a0:32 = mem32[s_np + defs.AstNode.c]
                            if a0 ~= t1 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_contract
                                invoke hsys.diag_err
                            end
                            t0:32 = mem32[s_np + defs.AstNode.b]
                            mem64[stack + frame.tmp2] = t0
                            while t0 ~= 0 do
                                a0 := t0
                                a1 = 0
                                invoke check_expr
                                a0 = mem64[stack + frame.tmp2]
                                invoke parser.node_ptr
                                t0:32 = mem32[r0 + defs.AstNode.next]
                                mem64[stack + frame.tmp2] = t0
                            end
                            s_res = defs.TY_ID_BOOL
                            goto .store
                        end
                        // Check fixed vector constructor (f32x2..4, i32x2..4, u32x2..4)
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        invoke resolve_prim_name
                        if r0 ~= 0 then
                            mem64[stack + frame.tmp2] = r0
                            a0 := r0
                            invoke is_vec_type
                            if r0 ~= 0 then
                                t0 = defs.INTR_VEC_CTOR
                                mem32[s_np + defs.AstNode.op] = t0:32
                                a0 := s_np
                                a1 = mem64[stack + frame.tmp2]
                                a2 = mem64[stack + frame.line]
                                invoke check_vec_ctor
                                s_res := r0
                                goto .store
                            end
                        end
                        // Check built-in systems & vector intrinsics before erroring
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[t1 + defs.AstNode.ptr]
                        a1 = mem64[t1 + defs.AstNode.len]
                        invoke lookup_intrinsic
                        if r0 ~= 0 then
                            if r0 == defs.INTR_SELECT then
                                mem64[s_np + defs.AstNode.val] = r0
                            else
                                mem32[s_np + defs.AstNode.op] = r0:32
                            end
                            mem64[stack + frame.tmp2] = r0
                            a1 := r0
                            a0 := s_np
                            a2 := s_hint
                            invoke check_intrinsic_call
                            s_res := r0
                            t0 = mem64[stack + frame.tmp2]
                            if t0 >=u defs.INTR_ATOMIC_CAS_U32 then
                                if t0 <=u defs.INTR_ATOMIC_FETCH_ADD_U64 then
                                    t1 = mem64[state + defs.State.cur_fn_node]
                                    if t1 ~= 0 then
                                        a0 := t1
                                        invoke parser.node_ptr
                                        a0:32 = mem32[r0 + defs.AstNode.d]
                                        if a0 ~= 0 then
                                            invoke sym_ptr
                                            t1:32 = mem32[r0 + defs.Sym.flags]
                                            t1 |= defs.SFLG_WIDE_CLOBBERS
                                            mem32[r0 + defs.Sym.flags] = t1:32
                                        end
                                    end
                                    t0 = mem64[stack + frame.tmp2]
                                end
                            end
                            if t0 >=u defs.INTR_MUL_WIDE_U64 then
                                if t0 <=u defs.INTR_DIVMOD_I64 then
                                    t1 = mem64[stack + frame.allow_r2]
                                    if t1 == 0 then
                                        a0 = mem64[stack + frame.line]
                                        addr.near @a1, m_ignore_ret2
                                        invoke hsys.diag_err
                                    end
                                end
                            end
                            goto .store
                        end
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_callee
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    // Also allow calling a type alias to TY_VEC as a constructor (e.g. type Vec3 = f32x3; Vec3(...))
                    mem64[stack + frame.tmp2] = r0
                    a0 := r0
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_TYPE_ALIAS then
                        a0:32 = mem32[r0 + defs.Sym.type_id]
                        mem64[stack + frame.lt] = a0
                        invoke is_vec_type
                        if r0 ~= 0 then
                            t0 = defs.INTR_VEC_CTOR
                            mem32[s_np + defs.AstNode.op] = t0:32
                            a0 := s_np
                            a1 = mem64[stack + frame.lt]
                            a2 = mem64[stack + frame.line]
                            invoke check_vec_ctor
                            s_res := r0
                            goto .store
                        end
                    end
                    r0 = mem64[stack + frame.tmp2]
                    mem32[s_np + defs.AstNode.d] = r0:32
                    t1 = mem64[stack + frame.tmp1]
                    mem32[t1 + defs.AstNode.d] = r0:32
                    // Mark enclosing function HAS_CALLS (non-intrinsic call)
                    t0 = mem64[state + defs.State.cur_fn_node]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke parser.node_ptr
                        t1:32 = mem32[r0 + defs.AstNode.flags]
                        t1 |= defs.NFLG_HAS_CALLS
                        mem32[r0 + defs.AstNode.flags] = t1:32
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_HAS_CALLS
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    invoke sym_ptr
                    mem64[stack + frame.tmp1] = r0
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_FUNC then
                        goto .indirect_call
                    end
                elseif t0 == defs.NK_FIELD then
                    // Mark enclosing function HAS_CALLS
                    t0 = mem64[state + defs.State.cur_fn_node]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke parser.node_ptr
                        t1:32 = mem32[r0 + defs.AstNode.flags]
                        t1 |= defs.NFLG_HAS_CALLS
                        mem32[r0 + defs.AstNode.flags] = t1:32
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_HAS_CALLS
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                    r0 = mem64[stack + frame.tmp1]
                    // Qualified call: mod(.sub)*.fn(...), Type.method(...), or mod(.sub)*.Type.method(...)
                    a0:32 = mem32[r0 + defs.AstNode.a]
                    invoke sema_reexp.resolve_mod_chain
                    if r0 == 0 then
                        // Fall through to indirect call (e.g., obj.cb(...)) or error
                        r0 = mem64[stack + frame.tmp1]
                        a0:32 = mem32[r0 + defs.AstNode.a]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IDENT then
                            a1 = mem64[r0 + defs.AstNode.len]
                            a0 = mem64[r0 + defs.AstNode.ptr]
                            invoke lookup_sym
                            if r0 == 0 then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_unk_module
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                                goto .store
                            end
                        end
                        goto .indirect_call
                    end
                    mem64[stack + frame.tmp2] = r0
                    a0 := r0
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 == defs.SYMK_MODULE then
                        goto .qual_mod_call
                    elseif t0 == defs.SYMK_NAMESPACE then
                    .qual_mod_call:
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[stack + frame.tmp2]
                        a1 = mem64[t1 + defs.AstNode.ptr]
                        a2 = mem64[t1 + defs.AstNode.len]
                        invoke interop.lookup_mod_member
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_unk_member
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 ~= defs.SYMK_IMPORT_FUNC then
                            if t0 ~= defs.SYMK_FUNC then
                                a0 = mem64[stack + frame.line]
                                addr.near @a1, m_unk_member
                                invoke hsys.diag_err
                                s_res = defs.TY_ID_ERROR
                                goto .store
                            end
                        end
                        mem64[stack + frame.tmp1] = r0
                    elseif t0 == defs.SYMK_STRUCT then
                        goto .qual_method
                    elseif t0 == defs.SYMK_ENUM then
                        goto .qual_method
                    elseif t0 == defs.SYMK_TYPE_ALIAS then
                        a0:32 = mem32[r0 + defs.Sym.type_id]
                        if a0 ~= 0 then
                            invoke type_ptr
                            t1:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t1 == defs.TY_STRUCT then
                                t0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                                mem64[stack + frame.tmp2] = t0
                                goto .qual_method
                            elseif t1 == defs.TY_ENUM then
                                t0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                                mem64[stack + frame.tmp2] = t0
                                goto .qual_method
                            end
                        end
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_callee
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    elseif t0 == defs.SYMK_ENUM then
                    .qual_method:
                        t1 = mem64[stack + frame.tmp1]
                        a0 = mem64[stack + frame.tmp2]
                        a1 = mem64[t1 + defs.AstNode.ptr]
                        a2 = mem64[t1 + defs.AstNode.len]
                        invoke lookup_method
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_unk_method
                            invoke hsys.diag_err
                            s_res = defs.TY_ID_ERROR
                            goto .store
                        end
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        mem64[stack + frame.tmp1] = r0
                    else
                        goto .indirect_call
                    end
                else
                .indirect_call:
                    t0 = 0
                    mem32[s_np + defs.AstNode.d] = t0:32
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    mem64[stack + frame.tmp1] = r0
                    if r0 == defs.TY_ID_ERROR then
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 ~= defs.TY_FN then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_callee
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                    // Mark indirect call + enclosing function clobbers (abi.volatile)
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    movi @t1, defs.NFLG_INDIRECT_CALL
                    a1 = mem32[s_np + defs.AstNode.c]
                    if a1 == 7 then
                        t1 |= defs.NFLG_NATIVE_SEVEN
                    end
                    t0 |= t1
                    mem32[s_np + defs.AstNode.flags] = t0:32
                    t0 = mem64[state + defs.State.cur_fn_node]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke parser.node_ptr
                        t1:32 = mem32[r0 + defs.AstNode.flags]
                        t1 |= defs.NFLG_HAS_CALLS
                        a1:32 = mem32[s_np + defs.AstNode.c]
                        if a1 >=u 5 then
                            movi @t0, defs.NFLG_HAS_WIDE_CALL
                            t1 |= t0
                        end
                        mem32[r0 + defs.AstNode.flags] = t1:32
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            movi @t0, defs.SFLG_HAS_CALLS | defs.SFLG_WIDE_CLOBBERS | defs.SFLG_FP_CLOBBERS
                            t1 |= t0
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                    // Validate argument count & types against TY_FN
                    a0 = mem64[stack + frame.tmp1]
                    invoke type_ptr
                    t1:32 = mem32[r0 + defs.TypeDesc.count]
                    t0:32 = mem32[s_np + defs.AstNode.c]
                    if t0 ~= t1 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_bad_argc
                        invoke hsys.diag_err
                    end
                    t0 = 0
                    mem64[stack + frame.lt] = t0            // arg index i
                    t0:32 = mem32[s_np + defs.AstNode.b]    // first arg expr
                    mem64[stack + frame.rt] = t0
                .ind_arg_lp:
                    t0 = mem64[stack + frame.rt]
                    if t0 == 0 then
                        goto .ind_arg_dn
                    end
                    a0 = mem64[stack + frame.tmp1]
                    invoke type_ptr
                    t1:32 = mem32[r0 + defs.TypeDesc.count]
                    a1 = mem64[stack + frame.lt]
                    if a1 <u t1 then
                        a0 = mem64[r0 + defs.TypeDesc.name_ptr]
                        t1:32 = mem32[a0 + a1 * 4]
                        mem64[stack + frame.tmp2] = t1
                    else
                        t1 = defs.TY_ID_ERROR
                        mem64[stack + frame.tmp2] = t1
                    end
                    a0 = mem64[stack + frame.rt]
                    a1 = mem64[stack + frame.tmp2]
                    if a1 == defs.TY_ID_ERROR then
                        a1 = 0
                    end
                    invoke check_expr
                    a1 := r0
                    a0 = mem64[stack + frame.tmp2]
                    invoke types_compatible
                    if r0 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    else
                        a0 = mem64[stack + frame.rt]
                        a1 = mem64[stack + frame.tmp2]
                        if a1 ~= 0 then
                            if a1 ~= defs.TY_ID_ERROR then
                                invoke concretize_untyped
                            end
                        end
                    end
                    t0 = mem64[stack + frame.lt]
                    t0 += 1
                    mem64[stack + frame.lt] = t0
                    a0 = mem64[stack + frame.rt]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.rt] = t0
                    goto .ind_arg_lp
                .ind_arg_dn:
                    a0 = mem64[stack + frame.tmp1]
                    invoke type_ptr
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                    t1 = mem64[r0 + defs.TypeDesc.name_ptr]
                    t1:32 = mem32[t1 + defs.FN_RET2]
                    if t1 ~= 0 then
                        t0 = mem64[stack + frame.allow_r2]
                        if t0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_ignore_ret2
                            invoke hsys.diag_err
                        end
                    end
                    goto .store
                end

                // Keep the C boundary explicit: internal calls still use the pack.
                t0 = mem64[stack + frame.tmp1]
                t1 = mem64[t0 + defs.Sym.val]
                if t1 == 7 then
                    a0 = mem32[t0 + defs.Sym.flags]
                    a0 &= defs.SFLG_EXPORT_C | defs.SFLG_EXTERN_C
                    if a0 ~= 0 then
                        a0 = mem32[s_np + defs.AstNode.flags]
                        a0 |= defs.NFLG_NATIVE_SEVEN
                        mem32[s_np + defs.AstNode.flags] = a0:32
                    end
                end
                t0:32 = mem32[s_np + defs.AstNode.c]
                if t0 ~= t1 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_argc
                    invoke hsys.diag_err
                end

                // Check each arg against param type
                t0 = mem64[stack + frame.tmp1]
                a0:32 = mem32[t0 + defs.Sym.node_id]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.a]     // first NK_PARAM
                mem64[stack + frame.lt] = t0
                t0:32 = mem32[s_np + defs.AstNode.b]   // first arg expr
                mem64[stack + frame.rt] = t0

            .arg_chk:
                t0 = mem64[stack + frame.rt]
                if t0 == 0 then
                    goto .arg_done
                end
                t1 = mem64[stack + frame.lt]
                if t1 ~= 0 then
                    a0 := t1
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.type_id]
                    mem64[stack + frame.tmp2] = t1
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.lt] = t0
                else
                    t1 = defs.TY_ID_ERROR
                    mem64[stack + frame.tmp2] = t1
                end
                a0 = mem64[stack + frame.rt]
                a1 = mem64[stack + frame.tmp2]
                if a1 == defs.TY_ID_ERROR then
                    a1 = 0
                end
                invoke check_expr
                t1 := r0
                a0 = mem64[stack + frame.tmp2]
                a1 := t1
                invoke types_compatible
                if r0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                else
                    a0 = mem64[stack + frame.rt]
                    a1 = mem64[stack + frame.tmp2]
                    if a1 ~= 0 then
                        if a1 ~= defs.TY_ID_ERROR then
                            invoke concretize_untyped
                        end
                    end
                end
                a0 = mem64[stack + frame.rt]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.rt] = t0
                goto .arg_chk

            .arg_done:
                t0 = mem64[stack + frame.tmp1]
                t1:32 = mem32[t0 + defs.Sym.ret2_type_id]
                if t1 ~= defs.TY_ID_VOID then
                    t1 = mem64[stack + frame.allow_r2]
                    if t1 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_ignore_ret2
                        invoke hsys.diag_err
                        t0 = mem64[stack + frame.tmp1]
                    end
                end
                t1 = mem64[t0 + defs.Sym.val]
                if t1 >=u 5 then
                    t1 = mem64[state + defs.State.cur_fn_node]
                    if t1 ~= 0 then
                        a0 := t1
                        invoke parser.node_ptr
                        t1:32 = mem32[r0 + defs.AstNode.flags]
                        t1 |= defs.NFLG_HAS_WIDE_CALL
                        mem32[r0 + defs.AstNode.flags] = t1:32
                    end
                    t0 = mem64[stack + frame.tmp1]
                end
                s_res:32 = mem32[t0 + defs.Sym.type_id]
                goto .store
            end

            // Method call sugar: recv:method(args...) -> statically resolved & lowered to NK_CALL
            if s_kind == defs.NK_METHOD_CALL then
                // Mark enclosing function HAS_CALLS
                t0 = mem64[state + defs.State.cur_fn_node]
                if t0 ~= 0 then
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.flags]
                    t1 |= defs.NFLG_HAS_CALLS
                    mem32[r0 + defs.AstNode.flags] = t1:32
                    a0:32 = mem32[r0 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sym_ptr
                        t1:32 = mem32[r0 + defs.Sym.flags]
                        t1 |= defs.SFLG_HAS_CALLS
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
                end

                // Check receiver expr
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                mem64[stack + frame.lt] = r0            // recv_tid
                if r0 == defs.TY_ID_ERROR then
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end

                // Determine base type T (unwrap 1 pointer level if *T / *const T)
                t0 = 0
                mem64[stack + frame.tmp2] = t0          // recv_is_ptr
                a0 := r0
                invoke is_ptr_type
                if r0 ~= 0 then
                    t0 = 1
                    mem64[stack + frame.tmp2] = t0
                    a0 = mem64[stack + frame.lt]
                    invoke type_ptr
                    s_res:32 = mem32[r0 + defs.TypeDesc.elem]
                else
                    s_res = mem64[stack + frame.lt]
                end

                // Must be TY_STRUCT or TY_ENUM
                a0 := s_res
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                if t0 ~= defs.TY_STRUCT then
                    if t0 ~= defs.TY_ENUM then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_unk_method
                        invoke hsys.diag_err
                        s_res = defs.TY_ID_ERROR
                        goto .store
                    end
                end
                a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                invoke lookup_method
                if r0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_unk_method
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                mem32[s_np + defs.AstNode.d] = r0:32
                a0 := r0
                invoke sym_ptr
                mem64[stack + frame.tmp1] = r0          // method Sym*

                // Inspect param 0 of method to decide recv vs &recv
                a0:32 = mem32[r0 + defs.Sym.node_id]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.a]      // first NK_PARAM
                if t0 == 0 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_argc
                    invoke hsys.diag_err
                    s_res = defs.TY_ID_ERROR
                    goto .store
                end
                a0 := t0
                invoke parser.node_ptr
                s_res:32 = mem32[r0 + defs.AstNode.type_id] // param0_tid
                t1:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.rt] = t1            // next NK_PARAM (param 1)

                t0 = mem64[stack + frame.tmp2]          // recv_is_ptr
                if t0 ~= 0 then
                    // recv is already *T / *const T -> pass directly
                    a0 := s_res
                    a1 = mem64[stack + frame.lt]
                    invoke types_compatible
                    if r0 == 0 then
                        a0 = mem64[stack + frame.line]
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                    t0:32 = mem32[s_np + defs.AstNode.a] // arg0 = recv
                    mem64[stack + frame.tmp2] = t0
                else
                    // recv is value T -> if param0 expects pointer, take &recv
                    a0 := s_res
                    invoke is_ptr_type
                    if r0 ~= 0 then
                        // Verify recv is an addressable lvalue and mark base local SFLG_ADDR_TAKEN
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke mark_lval_addr_taken
                        if r0 == 3 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_reg
                            invoke hsys.diag_err
                        elseif r0 == 2 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_addr_pin
                            invoke hsys.diag_err
                        elseif r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_non_addr_recv
                            invoke hsys.diag_err
                        end
                        // Intern *T (or *const T if receiver chain traverses *const/readonly) and check compatibility
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke is_lval_const
                        a1 := r0
                        a0 = mem64[stack + frame.lt]
                        a2 = mem64[stack + frame.line]
                        invoke intern_ptr_type
                        mem64[stack + frame.lt] = r0    // *T
                        a1 := r0
                        a0 := s_res
                        invoke types_compatible
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_ty_mismatch
                            invoke hsys.diag_err
                        end
                        // Synthesize NK_UNARY(OP_ADDR, a=recv)
                        a0 = defs.NK_UNARY
                        a1 = mem64[stack + frame.line]
                        invoke parser.alloc_node
                        mem64[stack + frame.tmp2] = r0
                        if r0 ~= 0 then
                            a0 := r0
                            invoke parser.node_ptr
                            t0 = defs.OP_ADDR
                            mem32[r0 + defs.AstNode.op] = t0:32
                            t0:32 = mem32[s_np + defs.AstNode.a]
                            mem32[r0 + defs.AstNode.a] = t0:32
                            t0 = mem64[stack + frame.lt]
                            mem32[r0 + defs.AstNode.type_id] = t0:32
                        end
                    else
                        // Value receiver T
                        a0 := s_res
                        a1 = mem64[stack + frame.lt]
                        invoke types_compatible
                        if r0 == 0 then
                            a0 = mem64[stack + frame.line]
                            addr.near @a1, m_ty_mismatch
                            invoke hsys.diag_err
                        end
                        t0:32 = mem32[s_np + defs.AstNode.a] // arg0 = recv
                        mem64[stack + frame.tmp2] = t0
                    end
                end

                // Prepend arg0 to explicit args and rewrite node to NK_CALL
                a0 = mem64[stack + frame.tmp2]          // arg0 node_id
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t1:32 = mem32[s_np + defs.AstNode.b] // old explicit args head
                    mem32[r0 + defs.AstNode.next] = t1:32
                    t0 = mem64[stack + frame.tmp2]
                    mem32[s_np + defs.AstNode.b] = t0:32
                end
                t0:32 = mem32[s_np + defs.AstNode.c]
                t0 += 1
                mem32[s_np + defs.AstNode.c] = t0:32
                t1 = defs.NK_CALL
                mem32[s_np + defs.AstNode.kind] = t1:32

                // Check total arg count == param count
                t1 = mem64[stack + frame.tmp1]
                t1 = mem64[t1 + defs.Sym.val]
                if t0 ~= t1 then
                    a0 = mem64[stack + frame.line]
                    addr.near @a1, m_bad_argc
                    invoke hsys.diag_err
                end

                // Check remaining explicit args (param 1.. vs arg 1..)
                t0 = mem64[stack + frame.rt]            // param 1
                mem64[stack + frame.lt] = t0
                a0:32 = mem32[s_np + defs.AstNode.b]    // arg 0
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next] // arg 1
                else
                    t0 = 0
                end
                mem64[stack + frame.rt] = t0
                goto .arg_chk
            end

            s_res = 0
        .store:
            mem32[s_np + defs.AstNode.type_id] = s_res:32
            if s_res == defs.TY_ID_F32 then
                invoke mark_mod_uses_fp
            elseif s_res == defs.TY_ID_F64 then
                invoke mark_mod_uses_fp
            elseif s_res ~= 0 then
                a0 := s_res
                invoke is_vec_type
                if r0 ~= 0 then
                    invoke mark_mod_uses_fp
                end
            end
            r0 := s_res
        .ret:
        end
        ret
    end

// ---- Statement & Block Checker ----

// ---- Flow-Sensitive Definite Assignment & Definite-Return Helpers ----

// flow_ensure_cap(word_idx: arg0, state)
align 4
flow_ensure_cap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_widx @ abi.s0, s_ocap @ abi.s1, s_ncap @ abi.s2, s_optr @ abi.s3, s_nptr @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			s_widx := a0
			s_ocap = mem64[state + defs.State.flow_init_cap]
			if s_widx <u s_ocap then
				goto .ret
			end
			s_ncap := s_ocap
			if s_ncap == 0 then
				s_ncap = 2
			end
			while s_ncap <=u s_widx do
				s_ncap <<= 1
			end
			a0 := s_ncap
			a0 <<= 3
			invoke hsys.alloc
			s_nptr := r0
			s_optr = mem64[state + defs.State.flow_init_ptr]
			t0 = 0
			while t0 <u s_ocap do
				t1 = mem64[s_optr + t0 * 8]
				mem64[s_nptr + t0 * 8] = t1
				t0 += 1
			end
			t1 = 0
			while t0 <u s_ncap do
				mem64[s_nptr + t0 * 8] = t1
				t0 += 1
			end
			mem64[state + defs.State.flow_init_ptr] = s_nptr
			mem64[state + defs.State.flow_init_cap] = s_ncap
		.ret:
		end
		ret
	end

// flow_set_init(slot: arg0, state)
align 4
flow_set_init:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_slot @ abi.s0, s_widx @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_slot := a0
			s_widx := a0
			s_widx >>= 6
			a0 := s_widx
			invoke flow_ensure_cap
			t1 := s_slot
			t1 &= 63
			r0 = 1
			t0 := t1
			t0 &= 1
			if t0 ~= 0 then
				r0 <<= 1
			end
			t0 := t1
			t0 &= 2
			if t0 ~= 0 then
				r0 <<= 2
			end
			t0 := t1
			t0 &= 4
			if t0 ~= 0 then
				r0 <<= 4
			end
			t0 := t1
			t0 &= 8
			if t0 ~= 0 then
				r0 <<= 8
			end
			t0 := t1
			t0 &= 16
			if t0 ~= 0 then
				r0 <<= 16
			end
			t0 := t1
			t0 &= 32
			if t0 ~= 0 then
				r0 <<= 32
			end
			t0 = mem64[state + defs.State.flow_init_ptr]
			t1 = mem64[t0 + s_widx * 8]
			t1 |= r0
			mem64[t0 + s_widx * 8] = t1
		end
		ret
	end

// flow_is_init(slot: arg0, state) -> bool: ret0
align 4
flow_is_init:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		a1 := a0
		a1 >>= 6
		t0 = mem64[state + defs.State.flow_init_cap]
		if a1 >=u t0 then
			r0 = 0
			ret
		end
		t1 := a0
		t1 &= 63
		r0 = 1
		t0 := t1
		t0 &= 1
		if t0 ~= 0 then
			r0 <<= 1
		end
		t0 := t1
		t0 &= 2
		if t0 ~= 0 then
			r0 <<= 2
		end
		t0 := t1
		t0 &= 4
		if t0 ~= 0 then
			r0 <<= 4
		end
		t0 := t1
		t0 &= 8
		if t0 ~= 0 then
			r0 <<= 8
		end
		t0 := t1
		t0 &= 16
		if t0 ~= 0 then
			r0 <<= 16
		end
		t0 := t1
		t0 &= 32
		if t0 ~= 0 then
			r0 <<= 32
		end
		t0 = mem64[state + defs.State.flow_init_ptr]
		t1 = mem64[t0 + a1 * 8]
		t1 &= r0
		if t1 ~= 0 then
			r0 = 1
		else
			r0 = 0
		end
		ret
	end

// flow_snapshot(state) -> (ptr: ret0, words: ret1)
align 4
flow_snapshot:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1
		let t0 @ abi.t0, t1 @ abi.t1
		let s_words @ abi.s0, s_src @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_words = mem64[state + defs.State.flow_init_cap]
			if s_words == 0 then
				r0 = 0
				r1 = 0
				goto .ret
			end
			a0 := s_words
			a0 <<= 3
			invoke hsys.alloc
			s_src = mem64[state + defs.State.flow_init_ptr]
			t0 = 0
			while t0 <u s_words do
				t1 = mem64[s_src + t0 * 8]
				mem64[r0 + t0 * 8] = t1
				t0 += 1
			end
			r1 := s_words
		.ret:
		end
		ret
	end

// flow_restore(snap_ptr: arg0, snap_words: arg1, state)
align 4
flow_restore:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
		let t0 @ abi.t0, t1 @ abi.t1
		a2 = mem64[state + defs.State.flow_init_cap]
		if a2 == 0 then
			ret
		end
		t0 = mem64[state + defs.State.flow_init_ptr]
		if a0 == 0 then
			a1 = 0
		end
		t1 = 0
		while t1 <u a2 do
			if t1 <u a1 then
				t0 = mem64[a0 + t1 * 8]
			else
				t0 = 0
			end
			a2 = mem64[state + defs.State.flow_init_ptr]
			mem64[a2 + t1 * 8] = t0
			a2 = mem64[state + defs.State.flow_init_cap]
			t1 += 1
		end
		ret
	end

// flow_merge_branch(acc_ptr: arg0, acc_words: arg1, acc_valid: arg2, state) -> new_valid: ret0
align 4
flow_merge_branch:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 1
			ret
		end
		if a1 == 0 then
			r0 = 1
			ret
		end
		a3 = mem64[state + defs.State.flow_init_cap]
		a5 = mem64[state + defs.State.flow_init_ptr]
		t0 = 0
		while t0 <u a1 do
			if t0 <u a3 then
				t1 = mem64[a5 + t0 * 8]
			else
				t1 = 0
			end
			if a2 == 0 then
				mem64[a0 + t0 * 8] = t1
			else
				a4 = mem64[a0 + t0 * 8]
				t1 &= a4
				mem64[a0 + t0 * 8] = t1
			end
			t0 += 1
		end
		r0 = 1
		ret
	end

// flow_merge_snap(acc_ptr: arg0, snap_ptr: arg1, words: arg2, acc_valid: arg3) -> new_valid: ret0
align 4
flow_merge_snap:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		if a0 == 0 then
			r0 = 1
			ret
		end
		if a2 == 0 then
			r0 = 1
			ret
		end
		t0 = 0
		while t0 <u a2 do
			if a1 ~= 0 then
				t1 = mem64[a1 + t0 * 8]
			else
				t1 = 0
			end
			if a3 == 0 then
				mem64[a0 + t0 * 8] = t1
			else
				a4 = mem64[a0 + t0 * 8]
				t1 &= a4
				mem64[a0 + t0 * 8] = t1
			end
			t0 += 1
		end
		r0 = 1
		ret
	end

// is_const_true(node_id: arg0, state) -> bool: ret0 (side-effect-free, never emits diagnostics)
align 4
is_const_true:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		frame save abi.lr, align 16
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			invoke parser.node_ptr
			t0:32 = mem32[r0 + defs.AstNode.kind]
			if t0 == defs.NK_BOOL_LIT then
				t1 = mem64[r0 + defs.AstNode.val]
				if t1 ~= 0 then
					r0 = 1
				else
					r0 = 0
				end
				goto .ret
			elseif t0 == defs.NK_IDENT then
				a0:32 = mem32[r0 + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sym_ptr
					t0:32 = mem32[r0 + defs.Sym.kind]
					if t0 == defs.SYMK_CONST then
						t0:32 = mem32[r0 + defs.Sym.type_id]
						if t0 == defs.TY_ID_BOOL then
							t1:32 = mem32[r0 + defs.Sym.flags]
							t1 &= defs.SFLG_INIT
							if t1 ~= 0 then
								t1 = mem64[r0 + defs.Sym.val]
								if t1 ~= 0 then
									r0 = 1
									goto .ret
								end
							end
						end
					end
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

// block_has_top_break(node_id: arg0, state) -> bool: ret0 (ignores break inside nested while/for)
align 4
block_has_top_break:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
		let s_cur @ abi.s0, s_np @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, align 16
			if a0 == 0 then
				r0 = 0
				goto .ret
			end
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_BREAK then
				r0 = 1
				goto .ret
			end
			if t0 == defs.NK_WHILE then
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_FOR_RANGE then
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_BLOCK then
				s_cur:32 = mem32[s_np + defs.AstNode.a]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke block_has_top_break
					if r0 ~= 0 then
						goto .ret
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_cur:32 = mem32[r0 + defs.AstNode.next]
				end
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_IF then
				a0:32 = mem32[s_np + defs.AstNode.b]
				invoke block_has_top_break
				if r0 ~= 0 then
					goto .ret
				end
				a0:32 = mem32[s_np + defs.AstNode.c]
				invoke block_has_top_break
				goto .ret
			end
			if t0 == defs.NK_MATCH then
				s_cur:32 = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke parser.node_ptr
					a0:32 = mem32[r0 + defs.AstNode.b]
					invoke block_has_top_break
					if r0 ~= 0 then
						goto .ret
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_cur:32 = mem32[r0 + defs.AstNode.next]
				end
				a0:32 = mem32[s_np + defs.AstNode.c]
				invoke block_has_top_break
				goto .ret
			end
			if t0 == defs.NK_CONST_IF then
				t0 = mem64[s_np + defs.AstNode.val]
				if t0 == 1 then
					a0:32 = mem32[s_np + defs.AstNode.b]
					invoke block_has_top_break
					goto .ret
				elseif t0 == 2 then
					a0:32 = mem32[s_np + defs.AstNode.c]
					invoke block_has_top_break
					goto .ret
				end
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_CONST_FOR then
				s_cur:32 = mem32[s_np + defs.AstNode.d]
				while s_cur ~= 0 do
					a0 := s_cur
					invoke block_has_top_break
					if r0 ~= 0 then
						goto .ret
					end
					a0 := s_cur
					invoke parser.node_ptr
					s_cur:32 = mem32[r0 + defs.AstNode.next]
				end
				r0 = 0
				goto .ret
			end
			if t0 == defs.NK_DEFER then
				a0:32 = mem32[s_np + defs.AstNode.a]
				invoke block_has_top_break
				goto .ret
			end
			r0 = 0
		.ret:
		end
		ret
	end

// check_old_expr(node_id: arg0, line: arg1): reject local/result refs inside old(...)
contract check_old_expr
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
check_old_expr:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_np @ abi.s0, s_line @ abi.s1, s_cur @ abi.s2
		frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
			if a0 == 0 then
				goto .ret
			end
			s_line := a1
			invoke parser.node_ptr
			s_np := r0
			t0:32 = mem32[s_np + defs.AstNode.kind]
			if t0 == defs.NK_IDENT then
				a0:32 = mem32[s_np + defs.AstNode.d]
				if a0 ~= 0 then
					invoke sym_ptr
					t0:32 = mem32[r0 + defs.Sym.kind]
					t1:32 = mem32[r0 + defs.Sym.slot]
					movi @a0, 0xffffffff
					if t0 == defs.SYMK_LOCAL then
						a0 := s_line
						addr.near @a1, m_old_local
						invoke hsys.diag_err
					elseif t1 == a0 then
						a0 := s_line
						addr.near @a1, m_old_local
						invoke hsys.diag_err
					end
				end
				goto .ret
			end
			if t0 == defs.NK_UNARY then
				goto .one
			elseif t0 == defs.NK_CAST then
				goto .one
			elseif t0 == defs.NK_FIELD then
			.one:
				a0:32 = mem32[s_np + defs.AstNode.a]
				a1 := s_line
				invoke check_old_expr
				goto .ret
			end
			if t0 == defs.NK_BINARY then
				goto .two
			elseif t0 == defs.NK_INDEX then
			.two:
				a0:32 = mem32[s_np + defs.AstNode.a]
				a1 := s_line
				invoke check_old_expr
				a0:32 = mem32[s_np + defs.AstNode.b]
				a1 := s_line
				invoke check_old_expr
				goto .ret
			end
			if t0 == defs.NK_CALL then
				s_cur:32 = mem32[s_np + defs.AstNode.b]
				while s_cur ~= 0 do
					a0 := s_cur
					a1 := s_line
					invoke check_old_expr
					a0 := s_cur
					invoke parser.node_ptr
					s_cur:32 = mem32[r0 + defs.AstNode.next]
				end
			end
		.ret:
		end
		ret
	end

// mark_loop_specs(block_id: arg0): mark leading invariant/decreases nodes in a loop body
contract mark_loop_specs
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.ret0, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
mark_loop_specs:
	do
		let a0 @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let s_cur @ abi.s0
		frame save abi.lr, abi.s0, align 16
			if a0 == 0 then
				goto .ret
			end
			invoke parser.node_ptr
			s_cur:32 = mem32[r0 + defs.AstNode.a]
			while s_cur ~= 0 do
				a0 := s_cur
				invoke parser.node_ptr
				t0:32 = mem32[r0 + defs.AstNode.kind]
				if t0 ~= defs.NK_FN_CONTRACT then
					break
				end
				t1:32 = mem32[r0 + defs.AstNode.op]
				if t1 == defs.FNC_INVARIANT then
					goto .mark
				elseif t1 == defs.FNC_DECREASES then
				.mark:
					t0:32 = mem32[r0 + defs.AstNode.flags]
					movi @t1, 0x40000000
					t0 |= t1
					mem32[r0 + defs.AstNode.flags] = t0:32
				else
					break
				end
				s_cur:32 = mem32[r0 + defs.AstNode.next]
			end
		.ret:
		end
		ret
	end

contract check_secrets
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
check_secrets:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
		let clause @ abi.s0, fn_node @ abi.s1, name @ abi.s2, param @ abi.s3, word_index @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
			clause := a0
			a0 = mem64[state + defs.State.cur_fn_node]
			invoke parser.node_ptr
			fn_node := r0
			a0 = mem32[clause + defs.AstNode.a]
			while a0 ~= 0 do
				invoke parser.node_ptr
				name := r0
				a0 = mem64[name + defs.AstNode.ptr]
				a1 = mem64[name + defs.AstNode.len]
				invoke lookup_sym
				if r0 == 0 then
					goto .not_param
				end
				mem32[name + defs.AstNode.d] = r0:32
				a0 := r0
				invoke sym_ptr
				t0 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_PARAM then
					goto .not_param
				end
				// Spans consume two words; internal calls over six words pack from word five.
				word_index = 0
				a0 = mem32[fn_node + defs.AstNode.a]
			.find:
				if a0 == 0 then
					goto .not_param
				end
				if word_index >=u 6 then
					goto .not_gp
				end
				invoke parser.node_ptr
				param := r0
				t0 = mem32[param + defs.AstNode.d]
				t1 = mem32[name + defs.AstNode.d]
				if t0 ~= t1 then
					a0 = mem32[param + defs.AstNode.type_id]
					invoke is_span_type
					word_index += 1
					word_index += r0
					a0 = mem32[param + defs.AstNode.next]
					goto .find
				end
				t0 = mem64[state + defs.State.target_abi]
				if t0 == defs.ABI_WIN64_X64 then
					if word_index >=u 4 then
						goto .not_gp
					end
				end
				if word_index == 5 then
					t0 = mem32[param + defs.AstNode.next]
					if t0 ~= 0 then
						t0 = mem32[fn_node + defs.AstNode.flags]
						t0 &= defs.NFLG_EXPORT_C
						if t0 == 0 then
							goto .not_gp
						end
					end
				end
				a0 = mem32[param + defs.AstNode.type_id]
				mem32[name + defs.AstNode.type_id] = a0:32
				invoke unwrap_distinct
				a0 := r0
				invoke type_ptr
				t0 = mem32[r0 + defs.TypeDesc.kind]
				match t0
				when defs.TY_FLOAT, defs.TY_VEC, defs.TY_SPAN, defs.TY_CONST_SPAN goto .not_gp
				end
				t0 = mem32[clause + defs.AstNode.op]
				if t0 == defs.FNC_SECRET_MEM then
					a0 = mem32[param + defs.AstNode.type_id]
					invoke is_ptr_type
					if r0 == 0 then
						addr.near @a1, m_secret_ptr
						goto .error
					end
				end
				mem64[name + defs.AstNode.val] = word_index
				goto .next
			.not_param:
				addr.near @a1, m_secret_param
				goto .error
			.not_gp:
				addr.near @a1, m_secret_gp
			.error:
				a0 = mem32[name + defs.AstNode.line]
				invoke hsys.diag_err
			.next:
				a0 = mem32[name + defs.AstNode.next]
			end
		end
		ret
	end

// check_block(block_id: arg0)
check_block:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_cur @ abi.s0, s_term @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            t0 = 0
            mem64[state + defs.State.flow_term] = t0
            if a0 == 0 then
                goto .ret
            end
            s_cur := a0
            s_term = 0
            invoke open_scope
            a0 := s_cur
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.a]
        .loop:
            if s_cur == 0 then
                goto .done
            end
            t0 = 0
            mem64[state + defs.State.flow_term] = t0
            a0 := s_cur
            invoke check_stmt
            t0 = mem64[state + defs.State.flow_term]
            if t0 ~= 0 then
                s_term = 1
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_cur:32 = mem32[r0 + defs.AstNode.next]
            goto .loop
        .done:
            invoke close_scope
            mem64[state + defs.State.flow_term] = s_term
        .ret:
        end
        ret
    end

// check_stmt(node_id: arg0)
check_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_nid @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_line @ abi.s3, s_tid @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tmp1: u64, tmp2: u64, tmp3: u64, tmp4: u64, snap_p: u64, snap_w: u64, acc_p: u64, acc_v: u64), align 16
            s_nid := a0
            if s_nid == 0 then
                goto .ret
            end
            a0 := s_nid
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            s_line:32 = mem32[s_np + defs.AstNode.line]

            // local <name> [: <Type>] [= <expr>]
            if s_kind == defs.NK_LOCAL then
                s_tid = 0
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke resolve_type
                    s_tid := r0
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 ~= 0 then
                    a1 := s_tid
                    invoke check_expr
                    mem64[stack + frame.tmp1] = r0
                    if s_tid == 0 then
                        if r0 == defs.TY_ID_UNTYPED_INT then
                            s_tid = defs.TY_ID_U64
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 = defs.TY_ID_U64
                            invoke concretize_untyped
                        elseif r0 == defs.TY_ID_UNTYPED_FLOAT then
                            s_tid = defs.TY_ID_F64
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 = defs.TY_ID_F64
                            invoke concretize_untyped
                        elseif r0 == defs.TY_ID_NIL then
                            a0 := s_line
                            addr.near @a1, m_nil_noty
                            invoke hsys.diag_err
                            s_tid = defs.TY_ID_ERROR
                        elseif r0 == defs.TY_ID_VOID then
                            a0 := s_line
                            addr.near @a1, m_void_val
                            invoke hsys.diag_err
                            s_tid = defs.TY_ID_ERROR
                        else
                            s_tid := r0
                        end
                    else
                        a0 := s_tid
                        a1 = mem64[stack + frame.tmp1]
                        invoke types_compatible
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_ty_mismatch
                            invoke hsys.diag_err
                        else
                            a0:32 = mem32[s_np + defs.AstNode.b]
                            a1 := s_tid
                            if a1 ~= defs.TY_ID_ERROR then
                                invoke concretize_untyped
                            end
                        end
                    end
                else
                    if s_tid == 0 then
                        a0 := s_line
                        addr.near @a1, m_uninit_noty
                        invoke hsys.diag_err
                        s_tid = defs.TY_ID_ERROR
                    end
                end

                t0 = mem32[s_np + defs.AstNode.flags]
                movi @t1, defs.NFLG_REG_LOCAL
                t0 &= t1
                if t0 ~= 0 then
                    if s_tid ~= defs.TY_ID_ERROR then
                        a0 := s_tid
                        invoke reg_local_type
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_reg_type
                            invoke hsys.diag_err
                        end
                    end
                    invoke reg_local_budget
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_reg_budget
                        invoke hsys.diag_err
                    end
                end

                // Check duplicate in current scope
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                a2 = mem64[state + defs.State.cur_scope]
                invoke lookup_sym_in_scope
                if r0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_dup_local
                    invoke hsys.diag_err
                end

                a0 = defs.SYMK_LOCAL
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[s_np + defs.AstNode.ptr]
                a3 = mem64[s_np + defs.AstNode.len]
                a4 := s_line
                invoke alloc_sym
                mem64[stack + frame.tmp2] = r0
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    mem32[s_np + defs.AstNode.type_id] = s_tid:32
                    invoke alloc_fn_slot
                    mem64[stack + frame.tmp3] = r0
                    a0 := r0
                    a0 >>= 6
                    invoke flow_ensure_cap
                    a0 = mem64[stack + frame.tmp2]
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tid:32
                    t0 = mem64[stack + frame.tmp3]
                    mem32[r0 + defs.Sym.slot] = t0:32
                    mem32[r0 + defs.Sym.node_id] = s_nid:32
                    t0 = mem32[s_np + defs.AstNode.flags]
                    movi @t1, defs.NFLG_REG_LOCAL
                    t0 &= t1
                    if t0 ~= 0 then
                        movi @t1, defs.SFLG_REG_LOCAL
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
                    t0:32 = mem32[s_np + defs.AstNode.b]
                    if t0 ~= 0 then
                        t1 = mem32[r0 + defs.Sym.flags]
                        t1 |= defs.SFLG_INIT
                        mem32[r0 + defs.Sym.flags] = t1:32
                        a0 = mem64[stack + frame.tmp3]
                        invoke flow_set_init
                    end
                end
                goto .ret
            end

            // local a [: T1], b [: T2] = call(...)
            if s_kind == defs.NK_LOCAL2 then
                // Check init_expr is NK_CALL returning 2 values
                a0:32 = mem32[s_np + defs.AstNode.b]
                if a0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_destr_call
                    invoke hsys.diag_err
                    goto .ret
                end
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 ~= defs.NK_CALL then
                    if t0 ~= defs.NK_METHOD_CALL then
                        a0 := s_line
                        addr.near @a1, m_destr_call
                        invoke hsys.diag_err
                        goto .ret
                    end
                end

                t0 = 1
                mem64[state + defs.State.allow_ret2] = t0
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 = 0
                invoke check_expr
                mem64[stack + frame.tmp1] = r0         // ret1_tid
                t0 = 0
                mem64[state + defs.State.allow_ret2] = t0

                t0 = 0
                mem64[stack + frame.tmp2] = t0         // ret2_tid
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                t1 := r0
                a0:32 = mem32[t1 + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.ret2_type_id]
                    mem64[stack + frame.tmp2] = t0
                else
                    t0:32 = mem32[t1 + defs.AstNode.op]
                    if t0 == defs.INTR_MUL_WIDE_U64 then
                        t1 = defs.TY_ID_U64
                        mem64[stack + frame.tmp2] = t1
                    elseif t0 == defs.INTR_DIVMOD_U64 then
                        t1 = defs.TY_ID_U64
                        mem64[stack + frame.tmp2] = t1
                    elseif t0 == defs.INTR_MUL_WIDE_I64 then
                        t1 = defs.TY_ID_I64
                        mem64[stack + frame.tmp2] = t1
                    elseif t0 == defs.INTR_DIVMOD_I64 then
                        t1 = defs.TY_ID_I64
                        mem64[stack + frame.tmp2] = t1
                    else
                        t0:32 = mem32[t1 + defs.AstNode.flags]
                        movi @a0, defs.NFLG_INDIRECT_CALL
                        t0 &= a0
                        if t0 ~= 0 then
                            a0:32 = mem32[t1 + defs.AstNode.a]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.type_id]
                            if a0 ~= 0 then
                                invoke type_ptr
                                t0 = mem64[r0 + defs.TypeDesc.name_ptr]
                                t0:32 = mem32[t0 + defs.FN_RET2]
                                mem64[stack + frame.tmp2] = t0
                            end
                        end
                    end
                end
                t0 = mem64[stack + frame.tmp2]
                if t0 == defs.TY_ID_VOID then
                    a0 := s_line
                    addr.near @a1, m_destr_ret2
                    invoke hsys.diag_err
                end

                // Binding 1: resolve optional type, check compatibility, bind unless "_"
                s_tid = 0
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke resolve_type
                    s_tid := r0
                    a0 := s_tid
                    a1 = mem64[stack + frame.tmp1]
                    invoke types_compatible
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                else
                    s_tid = mem64[stack + frame.tmp1]
                end

                t0 = mem64[s_np + defs.AstNode.len]
                t1 = 0
                if t0 == 1 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a0 = mem8[a0]
                    if a0 == '_' then
                        t1 = 1
                    end
                end
                if t1 == 0 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    a2 = mem64[state + defs.State.cur_scope]
                    invoke lookup_sym_in_scope
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_dup_local
                        invoke hsys.diag_err
                    end
                    a0 = defs.SYMK_LOCAL
                    a1 = mem64[state + defs.State.cur_scope]
                    a2 = mem64[s_np + defs.AstNode.ptr]
                    a3 = mem64[s_np + defs.AstNode.len]
                    a4 := s_line
                    invoke alloc_sym
                    mem64[stack + frame.tmp3] = r0
                    if r0 ~= 0 then
                        mem32[s_np + defs.AstNode.d] = r0:32
                        mem32[s_np + defs.AstNode.type_id] = s_tid:32
                        invoke alloc_fn_slot
                        mem64[stack + frame.tmp4] = r0
                        a0 = mem64[stack + frame.tmp3]
                        invoke sym_ptr
                        mem32[r0 + defs.Sym.type_id] = s_tid:32
                        t0 = mem64[stack + frame.tmp4]
                        mem32[r0 + defs.Sym.slot] = t0:32
                        mem32[r0 + defs.Sym.node_id] = s_nid:32
                        t1 = defs.SFLG_INIT
                        mem32[r0 + defs.Sym.flags] = t1:32
                        a0 = mem64[stack + frame.tmp4]
                        invoke flow_set_init
                    end
                end

                // Binding 2 (stored in child NK_LOCAL node s_np.c)
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 == 0 then
                    goto .ret
                end
                s_nid := a0
                invoke parser.node_ptr
                s_np := r0

                s_tid = 0
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke resolve_type
                    s_tid := r0
                    a0 := s_tid
                    a1 = mem64[stack + frame.tmp2]
                    invoke types_compatible
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                else
                    s_tid = mem64[stack + frame.tmp2]
                end

                t0 = mem64[s_np + defs.AstNode.len]
                t1 = 0
                if t0 == 1 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a0 = mem8[a0]
                    if a0 == '_' then
                        t1 = 1
                    end
                end
                if t1 == 0 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    a2 = mem64[state + defs.State.cur_scope]
                    invoke lookup_sym_in_scope
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_dup_local
                        invoke hsys.diag_err
                    end
                    a0 = defs.SYMK_LOCAL
                    a1 = mem64[state + defs.State.cur_scope]
                    a2 = mem64[s_np + defs.AstNode.ptr]
                    a3 = mem64[s_np + defs.AstNode.len]
                    a4 := s_line
                    invoke alloc_sym
                    mem64[stack + frame.tmp3] = r0
                    if r0 ~= 0 then
                        mem32[s_np + defs.AstNode.d] = r0:32
                        mem32[s_np + defs.AstNode.type_id] = s_tid:32
                        invoke alloc_fn_slot
                        mem64[stack + frame.tmp4] = r0
                        a0 = mem64[stack + frame.tmp3]
                        invoke sym_ptr
                        mem32[r0 + defs.Sym.type_id] = s_tid:32
                        t0 = mem64[stack + frame.tmp4]
                        mem32[r0 + defs.Sym.slot] = t0:32
                        mem32[r0 + defs.Sym.node_id] = s_nid:32
                        t1 = defs.SFLG_INIT
                        mem32[r0 + defs.Sym.flags] = t1:32
                        a0 = mem64[stack + frame.tmp4]
                        invoke flow_set_init
                    end
                end
                goto .ret
            end

            // Assignment: lhs (= | += | ...) rhs
            if s_kind == defs.NK_ASSIGN then
                t0:32 = mem32[s_np + defs.AstNode.op]
                mem64[stack + frame.tmp1] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke parser.node_ptr
                mem64[stack + frame.tmp2] = r0
                t1:32 = mem32[r0 + defs.AstNode.kind]

                // Simple assignment to NK_IDENT initializes it (no uninit-read error)
                t0 = mem64[stack + frame.tmp1]
                if t0 == defs.TK_EQ then
                    if t1 == defs.NK_IDENT then
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke lookup_sym
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_unk_ident
                            invoke hsys.diag_err
                            goto .ret
                        end
                        mem64[stack + frame.tmp3] = r0
                        t1 = mem64[stack + frame.tmp2]
                        mem32[t1 + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        s_tid:32 = mem32[r0 + defs.Sym.type_id]
                        t1 = mem64[stack + frame.tmp2]
                        mem32[t1 + defs.AstNode.type_id] = s_tid:32
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 &= defs.SFLG_READONLY
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_readonly
                            invoke hsys.diag_err
                        end
                        a0 = mem64[stack + frame.tmp3]
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_PIN then
                            // Mark enclosing function SFLG_PIN_WRITE
                            t1 = mem64[state + defs.State.cur_fn_node]
                            if t1 ~= 0 then
                                a0 := t1
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.d]
                                if a0 ~= 0 then
                                    invoke sym_ptr
                                    t1:32 = mem32[r0 + defs.Sym.flags]
                                    t1 |= defs.SFLG_PIN_WRITE
                                    mem32[r0 + defs.Sym.flags] = t1:32
                                end
                            end
                        elseif t0 ~= defs.SYMK_LOCAL then
                            if t0 ~= defs.SYMK_PARAM then
                                a0 := s_line
                                addr.near @a1, m_not_lval
                                invoke hsys.diag_err
                            end
                        end
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke bounds_kill
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_tid
                        invoke check_expr
                        a1 := r0
                        a0 := s_tid
                        invoke types_compatible
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_ty_mismatch
                            invoke hsys.diag_err
                        end
                        // Mark initialized (both SFLG_INIT and flow_init bitset)
                        a0 = mem64[stack + frame.tmp3]
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 |= defs.SFLG_INIT
                        mem32[r0 + defs.Sym.flags] = t0:32
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_LOCAL then
                            a0:32 = mem32[r0 + defs.Sym.slot]
                            invoke flow_set_init
                        end
                        goto .ret
                    end
                end

                // General LHS check (compound assign or deref/field/index)
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                s_tid := r0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke bounds_kill

                t1 = mem64[stack + frame.tmp2]
                t0:32 = mem32[t1 + defs.AstNode.kind]
                if t0 == defs.NK_IDENT then
                    a0:32 = mem32[t1 + defs.AstNode.d]
                    if a0 ~= 0 then
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        mem64[stack + frame.tmp3] = t0
                        t0:32 = mem32[r0 + defs.Sym.flags]
                        t0 &= defs.SFLG_READONLY
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_readonly
                            invoke hsys.diag_err
                        end
                        t0 = mem64[stack + frame.tmp3]
                        if t0 == defs.SYMK_PIN then
                            t1 = mem64[state + defs.State.cur_fn_node]
                            if t1 ~= 0 then
                                a0 := t1
                                invoke parser.node_ptr
                                a0:32 = mem32[r0 + defs.AstNode.d]
                                if a0 ~= 0 then
                                    invoke sym_ptr
                                    t1:32 = mem32[r0 + defs.Sym.flags]
                                    movi @t0, defs.SFLG_PIN_READ | defs.SFLG_PIN_WRITE
                                    t1 |= t0
                                    mem32[r0 + defs.Sym.flags] = t1:32
                                end
                            end
                        elseif t0 ~= defs.SYMK_LOCAL then
                            if t0 ~= defs.SYMK_PARAM then
                                a0 := s_line
                                addr.near @a1, m_not_lval
                                invoke hsys.diag_err
                            end
                        end
                    end
                elseif t0 == defs.NK_UNARY then
                    t0:32 = mem32[t1 + defs.AstNode.op]
                    if t0 == defs.OP_DEREF then
                        a0:32 = mem32[t1 + defs.AstNode.a]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        if a0 ~= 0 then
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_CONST_PTR then
                                a0 := s_line
                                addr.near @a1, m_const_write
                                invoke hsys.diag_err
                            end
                        end
                    else
                        a0 := s_line
                        addr.near @a1, m_not_lval
                        invoke hsys.diag_err
                    end
                elseif t0 == defs.NK_INDEX then
                    mem64[stack + frame.tmp2] = t1
                    goto .chk_lval_chain
                elseif t0 == defs.NK_FIELD then
                    // Check vector swizzle lvalue legality (no duplicate lanes, no '0'/'1' const lanes)
                    t0:32 = mem32[t1 + defs.AstNode.op]
                    if t0 == 1 then
                        t0 = mem64[t1 + defs.AstNode.val]
                        a0 = 3
                        a0 <<= 20                           // (has_dup << 20) | (has_const << 21)
                        t0 &= a0
                        if t0 ~= 0 then
                            a0 := s_line
                            addr.near @a1, m_not_lval
                            invoke hsys.diag_err
                        end
                    else
                        a0:32 = mem32[t1 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_CONST then
                                a0 := s_line
                                addr.near @a1, m_not_lval
                                invoke hsys.diag_err
                            elseif t0 == defs.SYMK_ENUM_VAR then
                                a0 := s_line
                                addr.near @a1, m_not_lval
                                invoke hsys.diag_err
                            end
                        end
                    end
                    // Walk nested field/index/deref lvalue chain to catch transitive *const / readonly writes
                    goto .chk_lval_chain
                else
                    a0 := s_line
                    addr.near @a1, m_not_lval
                    invoke hsys.diag_err
                end
                goto .chk_lval_done

                .chk_lval_chain:
                t1 = mem64[stack + frame.tmp2]
                while t1 ~= 0 do
                    t0:32 = mem32[t1 + defs.AstNode.kind]
                    if t0 == defs.NK_FIELD then
						t0 = mem32[t1 + defs.AstNode.flags]
						t0 &= defs.NFLG_STATIC_ARRAY
						if t0 ~= 0 then
							goto .lvc_const
						end
                        goto .lvc_step
                    elseif t0 == defs.NK_INDEX then
                        goto .lvc_step
                    elseif t0 == defs.NK_UNARY then
                        t0:32 = mem32[t1 + defs.AstNode.op]
                        if t0 ~= defs.OP_DEREF then
                            break
                        end
                    .lvc_step:
                        a0:32 = mem32[t1 + defs.AstNode.a]
                        if a0 == 0 then
                            break
                        end
                        invoke parser.node_ptr
                        mem64[stack + frame.tmp2] = r0
                        a0:32 = mem32[r0 + defs.AstNode.type_id]
                        if a0 ~= 0 then
                            invoke type_ptr
                            t0:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t0 == defs.TY_CONST_PTR then
                                goto .lvc_const
                            elseif t0 == defs.TY_CONST_SPAN then
                            .lvc_const:
                                a0 := s_line
                                addr.near @a1, m_const_write
                                invoke hsys.diag_err
                                break
                            elseif t0 == defs.TY_SPAN then
                                break
                            elseif t0 == defs.TY_PTR then
                                // Reached a mutable pointer base — writes through it are mutable
                                break
                            end
                        end
                        t1 = mem64[stack + frame.tmp2]
                    elseif t0 == defs.NK_IDENT then
                        a0:32 = mem32[t1 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.kind]
                            if t0 == defs.SYMK_STRUCT then
                                goto .lvc_not_lval
                            elseif t0 == defs.SYMK_TYPE_ALIAS then
                            .lvc_not_lval:
                                a0 := s_line
                                addr.near @a1, m_not_lval
                                invoke hsys.diag_err
                                break
                            end
                            t0:32 = mem32[r0 + defs.Sym.flags]
                            t0 &= defs.SFLG_READONLY
                            if t0 ~= 0 then
                                a0 := s_line
                                addr.near @a1, m_readonly
                                invoke hsys.diag_err
                            end
                        end
                        break
                    else
                        a0 := s_line
                        addr.near @a1, m_not_lval
                        invoke hsys.diag_err
                        break
                    end
                end
                .chk_lval_done:

                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 := s_tid
                // For vector compound assign (`v += 1.0`), hint elem type so scalar literals concretize cleanly
                t0 = mem64[stack + frame.tmp1]
                if t0 ~= defs.TK_EQ then
                    if s_tid ~= 0 then
                        a0 := s_tid
                        invoke is_vec_type
                        if r0 ~= 0 then
                            a0 := s_tid
                            invoke type_ptr
                            a1:32 = mem32[r0 + defs.TypeDesc.elem]
                        else
                            a1 := s_tid
                        end
                        a0:32 = mem32[s_np + defs.AstNode.b]
                    end
                end
                invoke check_expr
                mem64[stack + frame.tmp3] = r0
                // Check RHS compatibility (for vector compound assign, allow V or V.elem)
                t0 = mem64[stack + frame.tmp1]
                if t0 ~= defs.TK_EQ then
                    a0 := s_tid
                    invoke is_vec_type
                    if r0 ~= 0 then
                        a0 := s_tid
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.elem]
                        if s_tid >=u defs.TY_ID_I16X8 then
                            a0 := s_line
                            addr.near @a1, m_bad_binary
                            invoke hsys.diag_err
                            goto .ret
                        elseif t0 == defs.TY_ID_U8 then
                            a0 := s_line
                            addr.near @a1, m_bad_byte_vec
                            invoke hsys.diag_err
                            goto .ret
                        end
                        // Allowed compound ops on TY_VEC: +=, -=, *=, /=
                        t0 = mem64[stack + frame.tmp1]
                        if t0 ~= defs.TK_PLUS_EQ then
                            if t0 ~= defs.TK_MINUS_EQ then
                                if t0 ~= defs.TK_STAR_EQ then
                                    if t0 ~= defs.TK_SLASH_EQ then
                                        a0 := s_line
                                        addr.near @a1, m_bad_binary
                                        invoke hsys.diag_err
                                    end
                                end
                            end
                        end
                        invoke mark_mod_uses_fp
                        a0 := s_tid
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.elem]
                        t1 = mem64[stack + frame.tmp3]
                        if t1 ~= defs.TY_ID_ERROR then
                            if t1 ~= s_tid then
                                if t1 == defs.TY_ID_UNTYPED_INT then
                                    if t0 == defs.TY_ID_I32 then
                                        goto .asgn_vec_fix_r
                                    elseif t0 == defs.TY_ID_U32 then
                                    .asgn_vec_fix_r:
                                        a0:32 = mem32[s_np + defs.AstNode.b]
                                        a1 := t0
                                        invoke concretize_untyped
                                        goto .ret
                                    end
                                elseif t1 == defs.TY_ID_UNTYPED_FLOAT then
                                    if t0 == defs.TY_ID_F32 then
                                        goto .asgn_vec_fix_r
                                    end
                                end
                                if t1 ~= t0 then
                                    a0 := s_line
                                    addr.near @a1, m_ty_mismatch
                                    invoke hsys.diag_err
                                end
                            end
                        end
                        goto .ret
                    end
                end
                a1 = mem64[stack + frame.tmp3]
                a0 := s_tid
                invoke types_compatible
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
                t0 = mem64[stack + frame.tmp1]
                if t0 ~= defs.TK_EQ then
                    if s_tid ~= 0 then
                        if t0 == defs.TK_SLASH_EQ then
                            a0 := s_tid
                            invoke is_int_type
                            if r0 == 0 then
                                a0 := s_tid
                                invoke is_float_type
                                if r0 == 0 then
                                    a0 := s_line
                                    addr.near @a1, m_bad_binary
                                    invoke hsys.diag_err
                                else
                                    invoke mark_mod_uses_fp
                                end
                            end
                        else
                            a0 := s_tid
                            invoke is_int_type
                            if r0 == 0 then
                                a0 := s_tid
                                invoke is_float_type
                                if r0 ~= 0 then
                                    t0 = mem64[stack + frame.tmp1]
                                    if t0 == defs.TK_PLUS_EQ then
                                        invoke mark_mod_uses_fp
                                    elseif t0 == defs.TK_MINUS_EQ then
                                        invoke mark_mod_uses_fp
                                    elseif t0 == defs.TK_STAR_EQ then
                                        invoke mark_mod_uses_fp
                                    else
                                        a0 := s_line
                                        addr.near @a1, m_bad_binary
                                        invoke hsys.diag_err
                                    end
                                else
                                    a0 := s_line
                                    addr.near @a1, m_bad_binary
                                    invoke hsys.diag_err
                                end
                            end
                        end
                    end
                end
                goto .ret
            end

            if s_kind == defs.NK_FN_CONTRACT then
                t0:32 = mem32[s_np + defs.AstNode.flags]
                movi @t1, defs.NFLG_PAREN
                t0 &= t1
                if t0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_contract
                    invoke hsys.diag_err
                end
                t0:32 = mem32[s_np + defs.AstNode.op]
                if t0 == defs.FNC_STACK_MAX then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_has_stack_max] = t1
                    t1 = mem64[s_np + defs.AstNode.val]
                    mem64[state + defs.State.cur_fn_stack_max] = t1
                elseif t0 == defs.FNC_SPILLS then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_has_spills_max] = t1
                    t1 = mem64[s_np + defs.AstNode.val]
                    mem64[state + defs.State.cur_fn_spills_max] = t1
                elseif t0 == defs.FNC_CALLS_NONE then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_calls_none] = t1
                elseif t0 == defs.FNC_ALLOCS_NONE then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_allocs_none] = t1
                elseif t0 == defs.FNC_SYSCALLS_NONE then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_syscalls_none] = t1
                elseif t0 == defs.FNC_TRUSTED then
                    t1 = 1
                    mem64[state + defs.State.cur_fn_trusted] = t1
				elseif t0 == defs.FNC_SECRET then
					goto .secrets
				elseif t0 == defs.FNC_SECRET_MEM then
				.secrets:
					a0 := s_np
					invoke check_secrets
                elseif t0 == defs.FNC_DISJOINT then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    a1 = 0
                    invoke check_expr
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    a1 = 0
                    invoke check_expr
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    a1 = 0
                    invoke check_expr
                elseif t0 == defs.FNC_READS then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        a1 = 0
                        invoke check_expr
                    end
                elseif t0 == defs.FNC_WRITES then
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    if a0 ~= 0 then
                        a1 = 0
                        invoke check_expr
                    end
                elseif t0 == defs.FNC_DECREASES then
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    movi @t1, 0x40000000
                    t0 &= t1
                    if t0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_misplaced_loop_spec
                        invoke hsys.diag_err
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = 0
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        a0 := r0
                        invoke is_int_type
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_contract
                            invoke hsys.diag_err
                        end
                    end
                else
                    // FNC_REQUIRES, FNC_ENSURES, FNC_INVARIANT, FNC_ASSUME -> bool predicate
                    if t0 == defs.FNC_INVARIANT then
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        movi @t1, 0x40000000
                        t0 &= t1
                        if t0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_misplaced_loop_spec
                            invoke hsys.diag_err
                        end
                        t0:32 = mem32[s_np + defs.AstNode.op]
                    end
                    t1 = 0
                    mem64[stack + frame.tmp1] = t1
                    if t0 == defs.FNC_ENSURES then
                        // Bind implicit `result` in ensures when enclosing function returns non-void
                        t0 = mem64[state + defs.State.cur_fn_node]
                        if t0 ~= 0 then
                            a0 := t0
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.type_id]
                            if t0 ~= defs.TY_ID_VOID then
                                if t0 ~= defs.TY_ID_ERROR then
                                    mem64[stack + frame.tmp2] = t0
                                    addr.near @a0, s_result
                                    a1 = 6
                                    invoke lookup_sym
                                    if r0 ~= 0 then
                                        a0 := r0
                                        invoke sym_ptr
                                        t0:32 = mem32[r0 + defs.Sym.kind]
                                        if t0 == defs.SYMK_PARAM then
                                            a0 := s_line
                                            addr.near @a1, m_result_param
                                            invoke hsys.diag_err
                                            goto .skip_bind_result
                                        elseif t0 == defs.SYMK_LOCAL then
                                            a0 := s_line
                                            addr.near @a1, m_result_param
                                            invoke hsys.diag_err
                                            goto .skip_bind_result
                                        end
                                    end
                                    invoke open_scope
                                    t1 = 1
                                    mem64[stack + frame.tmp1] = t1
                                    a0 = defs.SYMK_PARAM
                                    a1 = mem64[state + defs.State.cur_scope]
                                    addr.near @a2, s_result
                                    a3 = 6
                                    a4 := s_line
                                    invoke alloc_sym
                                    if r0 ~= 0 then
                                        a0 := r0
                                        invoke sym_ptr
                                        t0 = mem64[stack + frame.tmp2]
                                        mem32[r0 + defs.Sym.type_id] = t0:32
                                        t0 = 0
                                        t0 -= 1
                                        mem32[r0 + defs.Sym.slot] = t0:32
                                        t0 = defs.SFLG_INIT
                                        mem32[r0 + defs.Sym.flags] = t0:32
                                    end
                                .skip_bind_result:
                                end
                            end
                        end
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = defs.TY_ID_BOOL
                    invoke check_expr
                    if r0 ~= defs.TY_ID_ERROR then
                        if r0 ~= defs.TY_ID_BOOL then
                            a0 := s_line
                            addr.near @a1, m_contract
                            invoke hsys.diag_err
                        end
                    end
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= 0 then
                        invoke close_scope
                    end
                    t0:32 = mem32[s_np + defs.AstNode.op]
                    if t0 == defs.FNC_REQUIRES then
                        goto .contract_bounds
                    elseif t0 == defs.FNC_ASSUME then
                    .contract_bounds:
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        a1 = 0
                        a2 := s_line
                        invoke bounds_fact
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        a1 = 2
                        a2 := s_line
                        invoke bounds_fact
                    end
                end
                goto .ret
            end

            // if cond then block [elseif ... | else block] end
            if s_kind == defs.NK_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    if r0 ~= defs.TY_ID_BOOL then
                        a0 := s_line
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                end
                invoke flow_snapshot
                mem64[stack + frame.snap_p] = r0
                mem64[stack + frame.snap_w] = r1
                t0 = 0
                mem64[stack + frame.acc_p] = t0
                mem64[stack + frame.acc_v] = t0
                if r1 ~= 0 then
                    a0 := r1
                    a0 <<= 3
                    invoke hsys.alloc
                    mem64[stack + frame.acc_p] = r0
                end
                t0 = 0
                mem64[state + defs.State.flow_term] = t0
                t0 = mem64[state + defs.State.bounds_env_len]
                mem64[stack + frame.tmp4] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                a2 := s_line
                invoke bounds_fact
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke mark_loop_specs
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke check_block
                t0 = mem64[stack + frame.tmp4]
                mem64[state + defs.State.bounds_env_len] = t0
                t0 = mem64[state + defs.State.flow_term]
                if t0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    if a0 == 0 then
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        a1 = 1
                        a2 := s_line
                        invoke bounds_fact
                    end
                end
                t0 = mem64[state + defs.State.flow_term]
                if t0 == 0 then
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_w]
                    a2 = mem64[stack + frame.acc_v]
                    invoke flow_merge_branch
                    mem64[stack + frame.acc_v] = r0
                end
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    mem64[stack + frame.tmp1] = a0
                    t0 = 0
                    mem64[state + defs.State.flow_term] = t0
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    a0 = mem64[stack + frame.tmp1]
                    if t0 == defs.NK_IF then
                        invoke check_stmt
                    else
                        invoke check_block
                    end
                    t0 = mem64[state + defs.State.flow_term]
                    if t0 == 0 then
                        a0 = mem64[stack + frame.acc_p]
                        a1 = mem64[stack + frame.snap_w]
                        a2 = mem64[stack + frame.acc_v]
                        invoke flow_merge_branch
                        mem64[stack + frame.acc_v] = r0
                    end
                else
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_p]
                    a2 = mem64[stack + frame.snap_w]
                    a3 = mem64[stack + frame.acc_v]
                    invoke flow_merge_snap
                    mem64[stack + frame.acc_v] = r0
                end
                t0 = mem64[stack + frame.acc_v]
                if t0 ~= 0 then
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_w]
                    invoke flow_restore
                    t0 = 0
                    mem64[state + defs.State.flow_term] = t0
                else
                    t0 = 1
                    mem64[state + defs.State.flow_term] = t0
                end
                goto .ret
            end

            // while cond do block end
            if s_kind == defs.NK_WHILE then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    if r0 ~= defs.TY_ID_BOOL then
                        a0 := s_line
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                end
                invoke flow_snapshot
                mem64[stack + frame.snap_p] = r0
                mem64[stack + frame.snap_w] = r1
                t0 = mem64[state + defs.State.loop_depth]
                t0 += 1
                mem64[state + defs.State.loop_depth] = t0
                t0 = mem64[state + defs.State.bounds_env_len]
                mem64[stack + frame.tmp4] = t0
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke bounds_scan
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                a2 := s_line
                invoke bounds_fact
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke mark_loop_specs
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke check_block
                t0 = mem64[stack + frame.tmp4]
                mem64[state + defs.State.bounds_env_len] = t0
                t0 = mem64[state + defs.State.loop_depth]
                t0 -= 1
                mem64[state + defs.State.loop_depth] = t0
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                // Definite termination: `while true do ... end` with no top-level `break`
                t0 = 0
                mem64[state + defs.State.flow_term] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke is_const_true
                if r0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke block_has_top_break
                    if r0 == 0 then
                        t0 = 1
                        mem64[state + defs.State.flow_term] = t0
                    end
                end
                goto .ret
            end

            // for i in lo ..< hi do block end
            if s_kind == defs.NK_FOR_RANGE then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                mem64[stack + frame.tmp1] = r0

                a1 := r0
                if a1 == defs.TY_ID_UNTYPED_INT then
                    a1 = 0
                elseif a1 == defs.TY_ID_ERROR then
                    a1 = 0
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke check_expr
                mem64[stack + frame.tmp2] = r0

                t0 = mem64[stack + frame.tmp1]
                t1 = mem64[stack + frame.tmp2]
                if t0 == defs.TY_ID_UNTYPED_INT then
                    if t1 == defs.TY_ID_UNTYPED_INT then
                        s_tid = defs.TY_ID_U64
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        a1 = defs.TY_ID_U64
                        invoke concretize_untyped
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 = defs.TY_ID_U64
                        invoke concretize_untyped
                    else
                        s_tid := t1
                        if s_tid ~= defs.TY_ID_ERROR then
                            a0:32 = mem32[s_np + defs.AstNode.a]
                            a1 := s_tid
                            invoke concretize_untyped
                        end
                    end
                elseif t1 == defs.TY_ID_UNTYPED_INT then
                    s_tid := t0
                    if s_tid ~= defs.TY_ID_ERROR then
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        a1 := s_tid
                        invoke concretize_untyped
                    end
                else
                    s_tid := t0
                    if t0 ~= defs.TY_ID_ERROR then
                        if t1 ~= defs.TY_ID_ERROR then
                            if t0 ~= t1 then
                                a0 := s_line
                                addr.near @a1, m_for_int
                                invoke hsys.diag_err
                            end
                        end
                    end
                end

                if s_tid ~= defs.TY_ID_ERROR then
                    a0 := s_tid
                    invoke is_int_type
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_for_int
                        invoke hsys.diag_err
                    end
                end

                invoke flow_snapshot
                mem64[stack + frame.snap_p] = r0
                mem64[stack + frame.snap_w] = r1

                invoke open_scope
                a0 = defs.SYMK_LOCAL
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[s_np + defs.AstNode.ptr]
                a3 = mem64[s_np + defs.AstNode.len]
                a4 := s_line
                invoke alloc_sym
                mem64[stack + frame.tmp3] = r0
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    mem32[s_np + defs.AstNode.type_id] = s_tid:32
                    invoke alloc_fn_slot
                    mem64[stack + frame.tmp1] = r0
                    a0 = mem64[stack + frame.tmp3]
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tid:32
                    t0 = mem64[stack + frame.tmp1]
                    mem32[r0 + defs.Sym.slot] = t0:32
                    mem32[r0 + defs.Sym.node_id] = s_nid:32
                    t0 = defs.SFLG_INIT | defs.SFLG_READONLY
                    mem32[r0 + defs.Sym.flags] = t0:32
                    a0 = mem64[stack + frame.tmp1]
                    invoke flow_set_init
                end

                t0 = mem64[state + defs.State.loop_depth]
                t0 += 1
                mem64[state + defs.State.loop_depth] = t0
                t0 = mem64[state + defs.State.bounds_env_len]
                mem64[stack + frame.tmp4] = t0
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.kind]
                if t0 == defs.NK_FIELD then
                    a1 = mem64[r0 + defs.AstNode.len]
                    a0 = mem64[r0 + defs.AstNode.ptr]
                    addr.near @a2, s_len
                    invoke hsys.streq_cstr
                    if r0 ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.a]
                        invoke parser.node_ptr
                        t0:32 = mem32[r0 + defs.AstNode.kind]
                        if t0 == defs.NK_IDENT then
                            a1:32 = mem32[r0 + defs.AstNode.d]
                            a0:32 = mem32[s_np + defs.AstNode.d]
                            invoke bounds_add
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.c]
                invoke mark_loop_specs
                a0:32 = mem32[s_np + defs.AstNode.c]
                invoke check_block
                t0 = mem64[stack + frame.tmp4]
                mem64[state + defs.State.bounds_env_len] = t0
                t0 = mem64[state + defs.State.loop_depth]
                t0 -= 1
                mem64[state + defs.State.loop_depth] = t0
                invoke close_scope
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                t0 = 0
                mem64[state + defs.State.flow_term] = t0
                goto .ret
            end

            // defer <stmt> | defer do ... end
            if s_kind == defs.NK_DEFER then
                t0 = mem64[state + defs.State.defer_depth]
                if t0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_nested_defer
                    invoke hsys.diag_err
                    goto .ret
                end
                t0 = mem64[state + defs.State.cur_fn_node]
                if t0 ~= 0 then
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.flags]
                    movi @t0, defs.NFLG_HAS_DEFER
                    t1 |= t0
                    mem32[r0 + defs.AstNode.flags] = t1:32
                end
                invoke flow_snapshot
                mem64[stack + frame.snap_p] = r0
                mem64[stack + frame.snap_w] = r1
                t0 = mem64[state + defs.State.flow_term]
                mem64[stack + frame.acc_v] = t0
                t0 = mem64[state + defs.State.defer_depth]
                t0 += 1
                mem64[state + defs.State.defer_depth] = t0
                t1 = mem64[state + defs.State.defer_loop_base]
                mem64[stack + frame.tmp1] = t1
                t0 = mem64[state + defs.State.loop_depth]
                mem64[state + defs.State.defer_loop_base] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    mem64[stack + frame.tmp2] = a0
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    a0 = mem64[stack + frame.tmp2]
                    if t0 == defs.NK_BLOCK then
                        invoke check_block
                    else
                        invoke open_scope
                        a0 = mem64[stack + frame.tmp2]
                        invoke check_stmt
                        invoke close_scope
                    end
                end
                t1 = mem64[stack + frame.tmp1]
                mem64[state + defs.State.defer_loop_base] = t1
                t0 = mem64[state + defs.State.defer_depth]
                t0 -= 1
                mem64[state + defs.State.defer_depth] = t0
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                t0 = mem64[stack + frame.acc_v]
                mem64[state + defs.State.flow_term] = t0
                goto .ret
            end

            // break / continue
            if s_kind == defs.NK_BREAK then
                goto .chk_loop
            end
            if s_kind == defs.NK_CONTINUE then
            .chk_loop:
                t0 = mem64[state + defs.State.defer_depth]
                if t0 ~= 0 then
                    t0 = mem64[state + defs.State.loop_depth]
                    t1 = mem64[state + defs.State.defer_loop_base]
                    if t0 <=u t1 then
                        a0 := s_line
                        addr.near @a1, m_defer_esc
                        invoke hsys.diag_err
                        goto .ret
                    end
                end
                t0 = mem64[state + defs.State.loop_depth]
                if t0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_loop_ctrl
                    invoke hsys.diag_err
                end
                t0 = 1
                mem64[state + defs.State.flow_term] = t0
                goto .ret
            end

            // return [e1 [, e2]]
            if s_kind == defs.NK_RETURN then
                t0 = mem64[state + defs.State.defer_depth]
                if t0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_defer_esc
                    invoke hsys.diag_err
                    goto .ret
                end
                t0 = 1
                mem64[state + defs.State.flow_term] = t0
                t0 = mem64[state + defs.State.cur_fn_node]
                a0 := t0
                invoke parser.node_ptr
                a0:32 = mem32[r0 + defs.AstNode.d]
                invoke sym_ptr
                t0:32 = mem32[r0 + defs.Sym.type_id]
                mem64[stack + frame.tmp1] = t0         // ret1
                t0:32 = mem32[r0 + defs.Sym.ret2_type_id]
                mem64[stack + frame.tmp2] = t0         // ret2

                t0:32 = mem32[s_np + defs.AstNode.a]
                t1:32 = mem32[s_np + defs.AstNode.b]
                if t0 == 0 then
                    t1 = mem64[stack + frame.tmp1]
                    if t1 ~= defs.TY_ID_VOID then
                        a0 := s_line
                        addr.near @a1, m_ret_arity
                        invoke hsys.diag_err
                    end
                    goto .ret
                end
                if t1 == 0 then
                    t0 = mem64[stack + frame.tmp1]
                    if t0 == defs.TY_ID_VOID then
                        a0 := s_line
                        addr.near @a1, m_ret_arity
                        invoke hsys.diag_err
                    end
                    t0 = mem64[stack + frame.tmp2]
                    if t0 ~= defs.TY_ID_VOID then
                        a0 := s_line
                        addr.near @a1, m_ret_arity
                        invoke hsys.diag_err
                    end
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = mem64[stack + frame.tmp1]
                    invoke check_expr
                    a1 := r0
                    a0 = mem64[stack + frame.tmp1]
                    invoke types_compatible
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                    goto .ret
                end
                // 2 return values
                t0 = mem64[stack + frame.tmp2]
                if t0 == defs.TY_ID_VOID then
                    a0 := s_line
                    addr.near @a1, m_ret_arity
                    invoke hsys.diag_err
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = mem64[stack + frame.tmp1]
                invoke check_expr
                a1 := r0
                a0 = mem64[stack + frame.tmp1]
                invoke types_compatible
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
                a0:32 = mem32[s_np + defs.AstNode.b]
                a1 = mem64[stack + frame.tmp2]
                invoke check_expr
                a1 := r0
                a0 = mem64[stack + frame.tmp2]
                invoke types_compatible
                if r0 == 0 then
                    a0 := s_line
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
                goto .ret
            end

            // match expr when l1, l2 then block ... [else block] end
            if s_kind == defs.NK_MATCH then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                s_tid := r0
                if s_tid == defs.TY_ID_UNTYPED_INT then
                    s_tid = defs.TY_ID_U64
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    a1 = defs.TY_ID_U64
                    invoke concretize_untyped
                end
                if s_tid ~= defs.TY_ID_ERROR then
                    a0 := s_tid
                    invoke is_int_type
                    if r0 == 0 then
                        a0 := s_tid
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        if t0 ~= defs.TY_ENUM then
                            a0 := s_line
                            addr.near @a1, m_bad_match
                            invoke hsys.diag_err
                        end
                    end
                end

                invoke flow_snapshot
                mem64[stack + frame.snap_p] = r0
                mem64[stack + frame.snap_w] = r1
                t0 = 0
                mem64[stack + frame.acc_p] = t0
                mem64[stack + frame.acc_v] = t0
                if r1 ~= 0 then
                    a0 := r1
                    a0 <<= 3
                    invoke hsys.alloc
                    mem64[stack + frame.acc_p] = r0
                end

                // Walk arms
                t0:32 = mem32[s_np + defs.AstNode.b]
                mem64[stack + frame.tmp1] = t0          // cur_arm id
            .m_arm_lp:
                t0 = mem64[stack + frame.tmp1]
                if t0 == 0 then
                    goto .m_arm_dn
                end
                a0 := t0
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.a]      // first label id
                mem64[stack + frame.tmp2] = t0          // cur_lbl id
            .m_lbl_lp:
                t0 = mem64[stack + frame.tmp2]
                if t0 == 0 then
                    goto .m_lbl_dn
                end
                a0 := t0
                a1 := s_tid
                invoke check_expr
                t1 := r0
                a0 := s_tid
                a1 := t1
                invoke types_compatible
                if r0 == 0 then
                    a0 = mem64[stack + frame.tmp2]
                    invoke parser.node_ptr
                    a0:32 = mem32[r0 + defs.AstNode.line]
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
                a0 = mem64[stack + frame.tmp2]
                invoke eval_const_expr
                if r1 ~= 0 then
                    mem64[stack + frame.tmp3] = r0      // evaluated label val
                    a0 = mem64[stack + frame.tmp2]
                    invoke parser.node_ptr
                    t0 = mem64[stack + frame.tmp3]
                    mem64[r0 + defs.AstNode.val] = t0
                    t1:32 = mem32[r0 + defs.AstNode.flags]
                    movi @t0, 0x80000000
                    t1 |= t0
                    mem32[r0 + defs.AstNode.flags] = t1:32

                    // Check for duplicate label value against all earlier valid labels in this match
                    t0:32 = mem32[s_np + defs.AstNode.b]
                    mem64[stack + frame.tmp4] = t0      // scan_arm id
                .m_dup_arm:
                    t0 = mem64[stack + frame.tmp4]
                    if t0 == 0 then
                        goto .m_dup_ok
                    end
                    a0 := t0
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.a]  // scan_lbl id
                .m_dup_lbl:
                    if t1 == 0 then
                        goto .m_dup_nxt_arm
                    end
                    t0 = mem64[stack + frame.tmp2]
                    if t1 == t0 then
                        goto .m_dup_ok
                    end
                    a0 := t1
                    invoke parser.node_ptr
                    t1:32 = mem32[r0 + defs.AstNode.next]
                    a1:32 = mem32[r0 + defs.AstNode.flags]
                    movi @t0, 0x80000000
                    a1 &= t0
                    if a1 == 0 then
                        goto .m_dup_lbl
                    end
                    t0 = mem64[r0 + defs.AstNode.val]
                    a0 = mem64[stack + frame.tmp3]
                    if t0 == a0 then
                        a0 = mem64[stack + frame.tmp2]
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.line]
                        addr.near @a1, m_dup_when
                        invoke hsys.diag_err
                        goto .m_dup_ok
                    end
                    goto .m_dup_lbl
                .m_dup_nxt_arm:
                    a0 = mem64[stack + frame.tmp4]
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.next]
                    mem64[stack + frame.tmp4] = t0
                    goto .m_dup_arm
                .m_dup_ok:
                end
                a0 = mem64[stack + frame.tmp2]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.tmp2] = t0
                goto .m_lbl_lp
            .m_lbl_dn:
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                t0 = 0
                mem64[state + defs.State.flow_term] = t0
                a0 = mem64[stack + frame.tmp1]
                invoke parser.node_ptr
                t0:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.tmp2] = t0          // save next arm
                a0:32 = mem32[r0 + defs.AstNode.b]
                invoke check_block
                t0 = mem64[state + defs.State.flow_term]
                if t0 == 0 then
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_w]
                    a2 = mem64[stack + frame.acc_v]
                    invoke flow_merge_branch
                    mem64[stack + frame.acc_v] = r0
                end
                t0 = mem64[stack + frame.tmp2]
                mem64[stack + frame.tmp1] = t0
                goto .m_arm_lp
            .m_arm_dn:
                a0 = mem64[stack + frame.snap_p]
                a1 = mem64[stack + frame.snap_w]
                invoke flow_restore
                a0:32 = mem32[s_np + defs.AstNode.c]
                if a0 ~= 0 then
                    t0 = 0
                    mem64[state + defs.State.flow_term] = t0
                    invoke check_block
                    t0 = mem64[state + defs.State.flow_term]
                    if t0 == 0 then
                        a0 = mem64[stack + frame.acc_p]
                        a1 = mem64[stack + frame.snap_w]
                        a2 = mem64[stack + frame.acc_v]
                        invoke flow_merge_branch
                        mem64[stack + frame.acc_v] = r0
                    end
                else
                    // Without an `else` arm, raw/wire enum values can still fall through at runtime
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_p]
                    a2 = mem64[stack + frame.snap_w]
                    a3 = mem64[stack + frame.acc_v]
                    invoke flow_merge_snap
                    mem64[stack + frame.acc_v] = r0
                end
                t0 = mem64[stack + frame.acc_v]
                if t0 ~= 0 then
                    a0 = mem64[stack + frame.acc_p]
                    a1 = mem64[stack + frame.snap_w]
                    invoke flow_restore
                    t0 = 0
                    mem64[state + defs.State.flow_term] = t0
                else
                    t0 = 1
                    mem64[state + defs.State.flow_term] = t0
                end
                goto .ret
            end

            // const if <const_bool_expr> then block [elseif ... | else block] end
            if s_kind == defs.NK_CONST_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    if r0 ~= defs.TY_ID_BOOL then
                        a0 := s_line
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 ~= 0 then
                    if r0 ~= 0 then
                        t0 = 1
                        mem64[s_np + defs.AstNode.val] = t0
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke check_block
                    else
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            t0 = 2
                            mem64[s_np + defs.AstNode.val] = t0
                            mem64[stack + frame.tmp1] = a0
                            invoke parser.node_ptr
                            t0:32 = mem32[r0 + defs.AstNode.kind]
                            a0 = mem64[stack + frame.tmp1]
                            if t0 == defs.NK_CONST_IF then
                                invoke check_stmt
                            else
                                invoke check_block
                            end
                        else
                            t0 = 0
                            mem64[s_np + defs.AstNode.val] = t0
                        end
                    end
                end
                goto .ret
            end

            // const for <ident> in <lo> ..< <hi> do block end
            if s_kind == defs.NK_CONST_FOR then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                mem64[stack + frame.tmp1] = r0          // cur = lo
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke eval_const_expr
                if r1 == 0 then
                    goto .ret
                end
                mem64[stack + frame.tmp2] = r0          // hi

                t0 = mem64[stack + frame.tmp1]          // lo
                t1 = mem64[stack + frame.tmp2]          // hi
                if t0 >=s t1 then
                    t0 = 0
                    mem32[s_np + defs.AstNode.d] = t0:32
                    goto .ret
                end
                t1 -= t0
                if t1 >u 256 then
                    a0 := s_line
                    addr.near @a1, m_cfor_bound
                    invoke hsys.diag_err
                    goto .ret
                end

                t0 = 0
                mem64[stack + frame.tmp3] = t0          // unrolled head
                mem64[stack + frame.tmp4] = t0          // unrolled tail
            .cfor_lp:
                t0 = mem64[stack + frame.tmp1]          // cur
                t1 = mem64[stack + frame.tmp2]          // hi
                if t0 >=s t1 then
                    t0 = mem64[stack + frame.tmp3]
                    mem32[s_np + defs.AstNode.d] = t0:32
                    goto .ret
                end
                invoke open_scope
                a0 = defs.SYMK_CONST
                a1 = mem64[state + defs.State.cur_scope]
                a2 = mem64[s_np + defs.AstNode.ptr]
                a3 = mem64[s_np + defs.AstNode.len]
                a4 := s_line
                invoke alloc_sym
                if r0 ~= 0 then
                    a0 := r0
                    invoke sym_ptr
                    t0 = defs.TY_ID_UNTYPED_INT
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[stack + frame.tmp1]
                    mem64[r0 + defs.Sym.val] = t0
                    t0 = defs.SFLG_INIT | defs.SFLG_READONLY
                    mem32[r0 + defs.Sym.flags] = t0:32
                end
                a0:32 = mem32[s_np + defs.AstNode.c]
                invoke clone_ast
                s_tid := r0                             // cloned NK_BLOCK
                if s_tid ~= 0 then
                    t0 = mem64[stack + frame.tmp3]
                    if t0 == 0 then
                        mem64[stack + frame.tmp3] = s_tid
                        mem64[stack + frame.tmp4] = s_tid
                    else
                        a0 = mem64[stack + frame.tmp4]
                        invoke parser.node_ptr
                        mem32[r0 + defs.AstNode.next] = s_tid:32
                        mem64[stack + frame.tmp4] = s_tid
                    end
                    a0 := s_tid
                    invoke check_block
                end
                invoke close_scope
                t0 = mem64[stack + frame.tmp1]
                t0 += 1
                mem64[stack + frame.tmp1] = t0
                goto .cfor_lp
            end

            // const assert(expr)
            if s_kind == defs.NK_CONST_ASSERT then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_BOOL then
                    if r0 ~= defs.TY_ID_ERROR then
                        a0 := s_line
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                    goto .ret
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 ~= 0 then
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_cassert_fail
                        invoke hsys.diag_err
                    end
                end
                goto .ret
            end

            // Expression statement
            if s_kind == defs.NK_EXPR_STMT then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                if r0 == defs.TY_ID_VOID then
                    a0 = mem32[s_np + defs.AstNode.a]
                    invoke parser.node_ptr
                    t0 = mem32[r0 + defs.AstNode.kind]
                    if t0 == defs.NK_CALL then
                        t0 = mem32[r0 + defs.AstNode.op]
                        if t0 == defs.INTR_STORE_U8X16 then
                            goto .byte_store
                        elseif t0 == defs.INTR_STORE_U8X32 then
                            .byte_store:
                            // Reuse the call node as the typed assignment destination.
                            t0 = mem64[r0 + defs.AstNode.val]
                            mem32[r0 + defs.AstNode.type_id] = t0:32
                            t0 = defs.NK_UNARY
                            mem32[r0 + defs.AstNode.kind] = t0:32
                            t0 = defs.OP_DEREF
                            mem32[r0 + defs.AstNode.op] = t0:32
                            t1 = mem32[r0 + defs.AstNode.b]
                            mem32[r0 + defs.AstNode.a] = t1:32
                            t0 = 0
                            mem32[r0 + defs.AstNode.b] = t0:32
                            mem32[r0 + defs.AstNode.c] = t0:32
                            a0 := t1
                            invoke parser.node_ptr
                            t0 = mem32[r0 + defs.AstNode.next]
                            mem32[s_np + defs.AstNode.b] = t0:32
                            t0 = 0
                            mem32[r0 + defs.AstNode.next] = t0:32
                            t0 = defs.NK_ASSIGN
                            mem32[s_np + defs.AstNode.kind] = t0:32
                            t0 = defs.TK_EQ
                            mem32[s_np + defs.AstNode.op] = t0:32
                        end
                    end
                end
                goto .ret
            end

            if s_kind == defs.NK_ASM_TARGET then
                t0 = mem64[state + defs.State.cur_fn_node]
                if t0 ~= 0 then
                    a0 := t0
                    invoke parser.node_ptr
                    mem64[stack + frame.tmp2] = r0
                    a0:32 = mem32[s_np + defs.AstNode.op]
                    invoke asm_target_mask
                    t0 = 1
                    t0 <<= 32
                    r0 <<= 33
                    t0 |= r0
                    r0 = mem64[stack + frame.tmp2]
                    t1 = mem64[r0 + defs.AstNode.val]
                    t1 |= t0
                    mem64[r0 + defs.AstNode.val] = t1
                end
                goto .asm_check
            end
            if s_kind == defs.NK_ASM_PORTABLE then
            .asm_check:
				a0 := s_np
				invoke check_asm_payload
                a0 = 0
                invoke bounds_kill
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke asm_pin_check
                if r0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_asm_pin
                    invoke hsys.diag_err
                end
                t0 = mem64[state + defs.State.cur_fn_syscalls_none]
                if t0 ~= 0 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke asm_syscall_check
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_syscalls_none
                        invoke hsys.diag_err
                    end
                end
                // Check input bindings
                t0:32 = mem32[s_np + defs.AstNode.a]
                mem64[stack + frame.tmp1] = t0
            .asm_in_loop:
                t0 = mem64[stack + frame.tmp1]
                if t0 == 0 then
                    goto .asm_in_done
                end
                a0 := t0
                invoke parser.node_ptr
                t1:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.tmp1] = t1
                t0 = mem64[r0 + defs.AstNode.val]
                if t0 == defs.ASM_ROLE_ARG4 then
                    goto .asm_in_chk_abi
                elseif t0 == defs.ASM_ROLE_ARG5 then
                .asm_in_chk_abi:
                    t1 = mem64[state + defs.State.target_abi]
                    if t1 == defs.ABI_PORTABLE then
                        goto .asm_in_bad_role
                    elseif t1 == defs.ABI_WIN64_X64 then
                    .asm_in_bad_role:
                        mem64[stack + frame.tmp2] = r0
                        a0 := s_line
                        addr.near @a1, m_asm_arg45
                        invoke hsys.diag_err
                        r0 = mem64[stack + frame.tmp2]
                    end
                end
                a0:32 = mem32[r0 + defs.AstNode.a]
                a1 = 0
                invoke check_expr
                if r0 == defs.TY_ID_VOID then
                    a0 := s_line
                    addr.near @a1, m_void_val
                    invoke hsys.diag_err
                elseif r0 ~= defs.TY_ID_ERROR then
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_STRUCT then
                        goto .asm_in_bad
                    elseif t0 == defs.TY_ARRAY then
                        goto .asm_in_bad
                    elseif t0 == defs.TY_VEC then
                    .asm_in_bad:
                        a0 := s_line
                        addr.near @a1, m_agg_asm
                        invoke hsys.diag_err
                    end
                end
                goto .asm_in_loop
            .asm_in_done:
                // Check output bindings (must be writable local/param; marks SFLG_INIT)
                t0:32 = mem32[s_np + defs.AstNode.b]
                mem64[stack + frame.tmp1] = t0
            .asm_out_loop:
                t0 = mem64[stack + frame.tmp1]
                if t0 == 0 then
                    goto .asm_out_done
                end
                mem64[stack + frame.tmp3] = t0
                a0 := t0
                invoke parser.node_ptr
                t1:32 = mem32[r0 + defs.AstNode.next]
                mem64[stack + frame.tmp1] = t1
                t0 = mem64[r0 + defs.AstNode.val]
                if t0 == defs.ASM_ROLE_ARG4 then
                    goto .asm_out_chk_abi
                elseif t0 == defs.ASM_ROLE_ARG5 then
                .asm_out_chk_abi:
                    t1 = mem64[state + defs.State.target_abi]
                    if t1 == defs.ABI_PORTABLE then
                        goto .asm_out_bad_role
                    elseif t1 == defs.ABI_WIN64_X64 then
                    .asm_out_bad_role:
                        mem64[stack + frame.tmp2] = r0
                        a0 := s_line
                        addr.near @a1, m_asm_arg45
                        invoke hsys.diag_err
                        r0 = mem64[stack + frame.tmp2]
                    end
                end
                a0:32 = mem32[r0 + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    t0:32 = mem32[r0 + defs.AstNode.kind]
                    if t0 ~= defs.NK_IDENT then
                        a0 := s_line
                        addr.near @a1, m_not_lval
                        invoke hsys.diag_err
                    else
                        mem64[stack + frame.tmp2] = r0
                        a1 = mem64[r0 + defs.AstNode.len]
                        a0 = mem64[r0 + defs.AstNode.ptr]
                        invoke lookup_sym
                        if r0 == 0 then
                            a0 := s_line
                            addr.near @a1, m_unk_ident
                            invoke hsys.diag_err
                        else
                            t1 = mem64[stack + frame.tmp2]
                            mem32[t1 + defs.AstNode.d] = r0:32
                            a0 := r0
                            invoke sym_ptr
                            t0:32 = mem32[r0 + defs.Sym.type_id]
                            t1 = mem64[stack + frame.tmp2]
                            mem32[t1 + defs.AstNode.type_id] = t0:32
                            mem64[stack + frame.tmp2] = r0
                            if t0 ~= 0 then
                                a0 := t0
                                invoke type_ptr
                                t0:32 = mem32[r0 + defs.TypeDesc.kind]
                                if t0 == defs.TY_STRUCT then
                                    goto .asm_out_bad
                                elseif t0 == defs.TY_ARRAY then
                                    goto .asm_out_bad
                                elseif t0 == defs.TY_VEC then
                                .asm_out_bad:
                                    a0 := s_line
                                    addr.near @a1, m_agg_asm
                                    invoke hsys.diag_err
                                end
                            end
                            r0 = mem64[stack + frame.tmp2]
                            t1:32 = mem32[r0 + defs.Sym.kind]
                            if t1 == defs.SYMK_PIN then
                                t0 = mem64[state + defs.State.cur_fn_node]
                                if t0 ~= 0 then
                                    a0 := t0
                                    invoke parser.node_ptr
                                    a0:32 = mem32[r0 + defs.AstNode.d]
                                    if a0 ~= 0 then
                                        invoke sym_ptr
                                        t0:32 = mem32[r0 + defs.Sym.flags]
                                        t0 |= defs.SFLG_PIN_WRITE
                                        mem32[r0 + defs.Sym.flags] = t0:32
                                    end
                                end
                                r0 = mem64[stack + frame.tmp2]
                            elseif t1 ~= defs.SYMK_LOCAL then
                                if t1 ~= defs.SYMK_PARAM then
                                    a0 := s_line
                                    addr.near @a1, m_not_lval
                                    invoke hsys.diag_err
                                    goto .asm_out_loop
                                end
                            end
                            a0 = mem64[stack + frame.tmp3]
                            invoke parser.node_ptr
                            a0:32 = mem32[r0 + defs.AstNode.a]
                            invoke bounds_kill
                            r0 = mem64[stack + frame.tmp2]
                            t0:32 = mem32[r0 + defs.Sym.flags]
                            t1 := t0
                            t1 &= defs.SFLG_READONLY
                            if t1 ~= 0 then
                                a0 := s_line
                                addr.near @a1, m_readonly
                                invoke hsys.diag_err
                            else
                                t0 |= defs.SFLG_INIT
                                mem32[r0 + defs.Sym.flags] = t0:32
                                t1:32 = mem32[r0 + defs.Sym.kind]
                                if t1 == defs.SYMK_LOCAL then
                                    a0:32 = mem32[r0 + defs.Sym.slot]
                                    invoke flow_set_init
                                end
                            end
                        end
                    end
                end
                goto .asm_out_loop
            .asm_out_done:
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t1 := t0
                t1 &= defs.NFLG_ASM_FP
                if t1 ~= 0 then
                    invoke mark_mod_uses_fp
                end
                t1:32 = mem32[s_np + defs.AstNode.flags]
                t1 &= defs.NFLG_ASM_WIDE
                if t1 ~= 0 then
                    t0 = mem64[state + defs.State.cur_fn_node]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_WIDE_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    end
                end
                goto .ret
            end

            if s_kind == defs.NK_RAW_ASM then
				a0 = 0
				invoke bounds_kill
				a0 := s_np
				invoke check_asm_payload
				mem64[state + defs.State.flow_term] = r0
                t0 = mem64[state + defs.State.cur_fn_syscalls_none]
                if t0 ~= 0 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    invoke asm_syscall_check
                    if r0 ~= 0 then
                        a0 := s_line
                        addr.near @a1, m_syscalls_none
                        invoke hsys.diag_err
                    end
                end
            end
        .ret:
        end
        ret
    end

// ---- Top-Level Pass Helpers (recurse into NK_REGION_DECL) ----

// collect_types(head_id: arg0): register structs, consts, funcs, and import aliases in scope 0
collect_types:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_tmp @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]

            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke collect_types
            elseif s_kind == defs.NK_NAMESPACE then
                t0 = mem64[state + defs.State.cur_ns_sym]
                if t0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_nested_ns
                    invoke hsys.diag_err
                else
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 = mem64[s_np + defs.AstNode.len]
                    a2 = 0
                    invoke lookup_sym_in_scope
                    if r0 ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_dup_top
                        invoke hsys.diag_err
                    end
                    a0 = defs.SYMK_NAMESPACE
                    a1 = 0
                    a2 = mem64[s_np + defs.AstNode.ptr]
                    a3 = mem64[s_np + defs.AstNode.len]
                    a4:32 = mem32[s_np + defs.AstNode.line]
                    invoke alloc_sym
                    s_aux := r0
                    if s_aux ~= 0 then
                        mem32[s_np + defs.AstNode.d] = s_aux:32
                        a0 := s_aux
                        invoke sym_ptr
                        mem32[r0 + defs.Sym.node_id] = s_cur:32
                        mem64[state + defs.State.cur_ns_sym] = s_aux
                        a0:32 = mem32[s_np + defs.AstNode.a]
                        invoke collect_types
                        t0 = 0
                        mem64[state + defs.State.cur_ns_sym] = t0
                    end
                end
            elseif s_kind == defs.NK_CONST_IF then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_ERROR then
                    if r0 ~= defs.TY_ID_BOOL then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke eval_const_expr
                if r1 ~= 0 then
                    if r0 ~= 0 then
                        t0 = 1
                        mem64[s_np + defs.AstNode.val] = t0
                        a0:32 = mem32[s_np + defs.AstNode.b]
                        invoke collect_types
                    else
                        a0:32 = mem32[s_np + defs.AstNode.c]
                        if a0 ~= 0 then
                            t0 = 2
                            mem64[s_np + defs.AstNode.val] = t0
                            invoke collect_types
                        else
                            t0 = 0
                            mem64[s_np + defs.AstNode.val] = t0
                        end
                    end
                end
            elseif s_kind == defs.NK_ENUM_DECL then
                a0 = defs.TY_ENUM
                a1 = 4
                a2 = 4
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke alloc_type
                s_tmp := r0
                a0 = defs.SYMK_ENUM
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke register_decl_sym
                s_aux := r0
                if s_aux ~= 0 then
                    mem32[s_np + defs.AstNode.d] = s_aux:32
                    mem32[s_np + defs.AstNode.type_id] = s_tmp:32
                    a0 := s_aux
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tmp:32
                    mem32[r0 + defs.Sym.node_id] = s_cur:32
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t0 &= defs.NFLG_EXPORT
                    if t0 ~= 0 then
                        t1 = defs.SFLG_EXPORT
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
                end
                if s_tmp ~= 0 then
                    a0 := s_tmp
                    invoke type_ptr
                    mem32[r0 + defs.TypeDesc.sym_id] = s_aux:32
                    t0 = mem64[s_np + defs.AstNode.ptr]
                    mem64[r0 + defs.TypeDesc.name_ptr] = t0
                end
            elseif s_kind == defs.NK_IMPORT_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke parser.node_ptr
                    s_tmp := r0
                    t0:32 = mem32[s_np + defs.AstNode.op]
                    if t0 == 1 then
                        // `export from`: allocate closed SYMK_MODULE (never pollutes local lexical scope)
                        a0 = defs.SYMK_MODULE
                        movi @a1, defs.SCOPE_CLOSED
                        a2 = mem64[s_tmp + defs.AstNode.ptr]
                        a3 = mem64[s_tmp + defs.AstNode.len]
                        a4:32 = mem32[s_np + defs.AstNode.line]
                        invoke alloc_sym
                        if r0 ~= 0 then
                            mem32[s_np + defs.AstNode.d] = r0:32
                            a0 := r0
                            invoke sym_ptr
                            mem32[r0 + defs.Sym.node_id] = s_cur:32
                            t1:32 = mem32[r0 + defs.Sym.flags]
                            t1 |= defs.SFLG_EXPORT
                            t0 = mem64[state + defs.State.import_depth]
                            if t0 == 0 then
                                movi @t0, defs.SFLG_ROOT_MOD
                                t1 |= t0
                            end
                            mem32[r0 + defs.Sym.flags] = t1:32
                        end
                    else
                        a0 = mem64[s_tmp + defs.AstNode.ptr]
                        a1 = mem64[s_tmp + defs.AstNode.len]
                        a2 = 0
                        invoke lookup_sym_in_scope
                        if r0 ~= 0 then
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_dup_top
                            invoke hsys.diag_err
                        else
                            a0 = defs.SYMK_MODULE
                            a1 = 0
                            a2 = mem64[s_tmp + defs.AstNode.ptr]
                            a3 = mem64[s_tmp + defs.AstNode.len]
                            a4:32 = mem32[s_np + defs.AstNode.line]
                            invoke alloc_sym
                            if r0 ~= 0 then
                                mem32[s_np + defs.AstNode.d] = r0:32
                                a0 := r0
                                invoke sym_ptr
                                mem32[r0 + defs.Sym.node_id] = s_cur:32
                                t1:32 = mem32[r0 + defs.Sym.flags]
                                t0:32 = mem32[s_np + defs.AstNode.flags]
                                t0 &= defs.NFLG_EXPORT
                                if t0 ~= 0 then
                                    t1 |= defs.SFLG_EXPORT
                                end
                                t0 = mem64[state + defs.State.import_depth]
                                if t0 == 0 then
                                    movi @t0, defs.SFLG_ROOT_MOD
                                    t1 |= t0
                                end
                                mem32[r0 + defs.Sym.flags] = t1:32
                            end
                        end
                    end
                end
            elseif s_kind == defs.NK_STRUCT_DECL then
                a0 = defs.TY_STRUCT
                a1 = 0
                a2 = 1
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke alloc_type
                s_tmp := r0
                a0 = defs.SYMK_STRUCT
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke register_decl_sym
                s_aux := r0
                if s_aux ~= 0 then
                    mem32[s_np + defs.AstNode.d] = s_aux:32
                    mem32[s_np + defs.AstNode.type_id] = s_tmp:32
                    a0 := s_aux
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tmp:32
                    mem32[r0 + defs.Sym.node_id] = s_cur:32
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t1 = 0
                    a1 := t0
                    a1 &= defs.NFLG_EXPORT
                    if a1 ~= 0 then
                        t1 |= defs.SFLG_EXPORT
                    end
                    movi @a1, defs.NFLG_UNION
                    a1 &= t0
                    if a1 ~= 0 then
                        t1 |= defs.SFLG_UNION
                    end
                    movi @a1, defs.NFLG_PACKED
                    a1 &= t0
                    if a1 ~= 0 then
                        movi @a1, defs.SFLG_PACKED
                        t1 |= a1
                    end
                    mem32[r0 + defs.Sym.flags] = t1:32
                end
                if s_tmp ~= 0 then
                    a0 := s_tmp
                    invoke type_ptr
                    mem32[r0 + defs.TypeDesc.sym_id] = s_aux:32
                    t0 = mem64[s_np + defs.AstNode.ptr]
                    mem64[r0 + defs.TypeDesc.name_ptr] = t0
                end
            elseif s_kind == defs.NK_PIN_DECL then
                a0 = defs.SYMK_PIN
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke register_decl_sym
                s_aux := r0
                if s_aux ~= 0 then
                    mem32[s_np + defs.AstNode.d] = s_aux:32
                    a0 := s_aux
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.node_id] = s_cur:32
                    t1 = defs.SFLG_INIT
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t0 &= defs.NFLG_EXPORT
                    if t0 ~= 0 then
                        t1 |= defs.SFLG_EXPORT
                    end
                    mem32[r0 + defs.Sym.flags] = t1:32
                    t0 = mem64[state + defs.State.pin_head]
                    mem64[r0 + defs.Sym.aux] = t0
                    mem64[state + defs.State.pin_head] = s_aux
                end
            elseif s_kind == defs.NK_TYPE_ALIAS then
                a0 = defs.SYMK_TYPE_ALIAS
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke register_decl_sym
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.node_id] = s_cur:32
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t1 = 0
                    a1 := t0
                    a1 &= defs.NFLG_EXPORT
                    if a1 ~= 0 then
                        t1 = defs.SFLG_EXPORT
                    end
                    a1 := t0
                    movi @a2, defs.NFLG_DISTINCT
                    a1 &= a2
                    if a1 ~= 0 then
                        movi @a2, defs.SFLG_DISTINCT
                        t1 |= a2
                    end
                    mem32[r0 + defs.Sym.flags] = t1:32
                end
            elseif s_kind == defs.NK_CONST_DECL then
                a0 = defs.SYMK_CONST
                a1 = mem64[s_np + defs.AstNode.ptr]
                a2 = mem64[s_np + defs.AstNode.len]
                a3:32 = mem32[s_np + defs.AstNode.line]
                invoke register_decl_sym
                if r0 ~= 0 then
                    mem32[s_np + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.node_id] = s_cur:32
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t0 &= defs.NFLG_EXPORT
                    if t0 ~= 0 then
                        t1 = defs.SFLG_EXPORT
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
					t0 = mem32[s_np + defs.AstNode.op]
					if t0 ~= 0 then
						t1 = mem32[r0 + defs.Sym.flags]
						t1 |= defs.SFLG_STATIC_ARRAY
						mem32[r0 + defs.Sym.flags] = t1:32
					end
                end
            elseif s_kind == defs.NK_FUNC_DECL then
                // Methods (function Type.method) are attached to owner type in collect_decls
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_METHOD
                if t0 == 0 then
                    a0 = defs.SYMK_FUNC
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    a3:32 = mem32[s_np + defs.AstNode.line]
                    invoke register_decl_sym
                    if r0 ~= 0 then
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        mem32[r0 + defs.Sym.node_id] = s_cur:32
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        t1 = 0
                        a1 := t0
                        a1 &= defs.NFLG_EXPORT_C
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXPORT_C
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXPORT
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXPORT
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXTERN_C
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXTERN_C
                            t1 |= defs.SFLG_WIDE_CLOBBERS
                            t1 |= defs.SFLG_FP_CLOBBERS
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXTERN_ASM
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXTERN_ASM
                            t1 |= defs.SFLG_WIDE_CLOBBERS
                        end
                        a1 := t0
                        a1 &= defs.NFLG_INLINE
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_INLINE
                        end
                        a1 := t0
                        a1 &= defs.NFLG_NOINLINE
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_NOINLINE
                        end
                        mem32[r0 + defs.Sym.flags] = t1:32
                    end
                end
            elseif s_kind == defs.NK_SHADER_DECL then
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                a2 = 0
                invoke lookup_sym_in_scope
                if r0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_dup_top
                    invoke hsys.diag_err
                else
                    a0 = defs.SYMK_SHADER
                    a1 = 0
                    a2 = mem64[s_np + defs.AstNode.ptr]
                    a3 = mem64[s_np + defs.AstNode.len]
                    a4:32 = mem32[s_np + defs.AstNode.line]
                    invoke alloc_sym
                    if r0 ~= 0 then
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        t0 = defs.TY_ID_VOID
                        mem32[r0 + defs.Sym.type_id] = t0:32
                        mem32[r0 + defs.Sym.node_id] = s_cur:32
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        t0 &= defs.NFLG_EXPORT
                        if t0 ~= 0 then
                            t0 = defs.SFLG_EXPORT
                            mem32[r0 + defs.Sym.flags] = t0:32
                        end
                    end
                end
            elseif s_kind == defs.NK_SHADER_EMIT then
                t0 = mem64[s_np + defs.AstNode.len]
                if t0 ~= 0 then
                    a0 = mem64[s_np + defs.AstNode.ptr]
                    a1 := t0
                    a2 = 0
                    invoke lookup_sym_in_scope
                    if r0 ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_dup_top
                        invoke hsys.diag_err
                    else
                        a0 = defs.SYMK_SH_EMIT
                        a1 = 0
                        a2 = mem64[s_np + defs.AstNode.ptr]
                        a3 = mem64[s_np + defs.AstNode.len]
                        a4:32 = mem32[s_np + defs.AstNode.line]
                        invoke alloc_sym
                        if r0 ~= 0 then
                            a0 := r0
                            invoke sym_ptr
                            t0 = defs.TY_ID_U8
                            mem32[r0 + defs.Sym.type_id] = t0:32
                            t0 = defs.SFLG_READONLY
                            mem32[r0 + defs.Sym.flags] = t0:32
                            mem32[r0 + defs.Sym.node_id] = s_cur:32
                        end
                    end
                end
            end

            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// resolve_imports(head_id: arg0): load imported .asm modules (structs + functions) before collect_decls
resolve_imports:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_cur @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_imports
            elseif s_kind == defs.NK_CONST_IF then
                t0 = mem64[s_np + defs.AstNode.val]
                if t0 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke resolve_imports
                elseif t0 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    invoke resolve_imports
                end
            elseif s_kind == defs.NK_IMPORT_DECL then
                a1:32 = mem32[s_np + defs.AstNode.d]
                if a1 ~= 0 then
                    a0 := s_cur
                    invoke interop.load_import
                    a1:32 = mem32[s_np + defs.AstNode.d]
                    a0 := s_cur
                    invoke sema_reexp.process_import_reexport
                end
            end
            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// collect_decls(head_id: arg0): compute layout=c field offsets, align, and size for every struct
collect_decls:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_tmp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fcur: u64, off: u64, maxal: u64, fcnt: u64, fhead: u64, ftail: u64, stid: u64, fsize: u64, falign: u64, fn_sym: u64, fsym: u64), align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke collect_decls
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_NAMESPACE then
                t0:32 = mem32[s_np + defs.AstNode.d]
                mem64[state + defs.State.cur_ns_sym] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke collect_decls
                t0 = 0
                mem64[state + defs.State.cur_ns_sym] = t0
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_CONST_IF then
                t0 = mem64[s_np + defs.AstNode.val]
                if t0 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke collect_decls
                elseif t0 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    invoke collect_decls
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_ENUM_DECL then
                // Resolve underlying integer type
                t0:32 = mem32[s_np + defs.AstNode.type_id]
                mem64[stack + frame.stid] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                mem64[stack + frame.fn_sym] = r0        // underlying tid
                a0 := r0
                invoke is_int_type
                if r0 == 0 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_bad_enum_ty
                    invoke hsys.diag_err
                    t0 = defs.TY_ID_U32
                    mem64[stack + frame.fn_sym] = t0
                end
                a0 = mem64[stack + frame.fn_sym]
                invoke type_ptr
                t0:32 = mem32[r0 + defs.TypeDesc.size]
                mem64[stack + frame.fsize] = t0
                t1:32 = mem32[r0 + defs.TypeDesc.align]
                mem64[stack + frame.falign] = t1
                a0 = mem64[stack + frame.stid]
                invoke type_ptr
                t0 = mem64[stack + frame.fsize]
                mem32[r0 + defs.TypeDesc.size] = t0:32
                t0 = mem64[stack + frame.falign]
                mem32[r0 + defs.TypeDesc.align] = t0:32
                t0 = mem64[stack + frame.fn_sym]
                mem32[r0 + defs.TypeDesc.count] = t0:32

                // Evaluate variants (explicit or auto-incrementing from 0)
                t0 = 0
                mem64[stack + frame.off] = t0           // next_val
                mem64[stack + frame.fhead] = t0
                mem64[stack + frame.ftail] = t0
                t0:32 = mem32[s_np + defs.AstNode.b]
                mem64[stack + frame.fcur] = t0
            .evar_loop:
                t0 = mem64[stack + frame.fcur]
                if t0 == 0 then
                    goto .evar_done
                end
                a0 := t0
                invoke parser.node_ptr
                s_tmp := r0
                a0:32 = mem32[s_tmp + defs.AstNode.a]
                if a0 ~= 0 then
                    invoke eval_const_expr
                    mem64[stack + frame.off] = r0
                end
                t0 = mem64[stack + frame.off]
                mem64[s_tmp + defs.AstNode.val] = t0

                // Duplicate variant check
                a0 = mem64[stack + frame.stid]
                invoke type_ptr
                t1 = mem64[stack + frame.fhead]
                mem32[r0 + defs.TypeDesc.elem] = t1:32
                a0 = mem64[stack + frame.stid]
                a1 = mem64[s_tmp + defs.AstNode.ptr]
                a2 = mem64[s_tmp + defs.AstNode.len]
                invoke lookup_field
                if r0 ~= 0 then
                    a0:32 = mem32[s_tmp + defs.AstNode.line]
                    addr.near @a1, m_dup_variant
                    invoke hsys.diag_err
                end

                // Allocate SYMK_ENUM_VAR
                a0 = defs.SYMK_ENUM_VAR
                movi @a1, SCOPE_CLOSED
                a2 = mem64[s_tmp + defs.AstNode.ptr]
                a3 = mem64[s_tmp + defs.AstNode.len]
                a4:32 = mem32[s_tmp + defs.AstNode.line]
                invoke alloc_sym
                mem64[stack + frame.fsym] = r0
                if r0 ~= 0 then
                    mem32[s_tmp + defs.AstNode.d] = r0:32
                    a0 := r0
                    invoke sym_ptr
                    t0 = mem64[stack + frame.stid]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[stack + frame.off]
                    mem64[r0 + defs.Sym.val] = t0
                    t0 = mem64[stack + frame.fcur]
                    mem32[r0 + defs.Sym.node_id] = t0:32
                    t0 = mem64[stack + frame.fhead]
                    if t0 == 0 then
                        t1 = mem64[stack + frame.fsym]
                        mem64[stack + frame.fhead] = t1
                        mem64[stack + frame.ftail] = t1
                    else
                        a0 = mem64[stack + frame.ftail]
                        invoke sym_ptr
                        t1 = mem64[stack + frame.fsym]
                        mem32[r0 + defs.Sym.next_field] = t1:32
                        mem64[stack + frame.ftail] = t1
                    end
                end

                t0 = mem64[stack + frame.off]
                t0 += 1
                mem64[stack + frame.off] = t0
                t0:32 = mem32[s_tmp + defs.AstNode.next]
                mem64[stack + frame.fcur] = t0
                goto .evar_loop
            .evar_done:
                a0 = mem64[stack + frame.stid]
                invoke type_ptr
                t0 = mem64[stack + frame.fhead]
                mem32[r0 + defs.TypeDesc.elem] = t0:32
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_FUNC_DECL then
                // Register method declarations (function Type.method) onto their owner type
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_METHOD
                if t0 ~= 0 then
                    a0 = mem64[s_np + defs.AstNode.val] // NK_TY_NAME node for Type
                    invoke resolve_type
                    mem64[stack + frame.stid] = r0
                    if r0 == 0 then
                        s_cur:32 = mem32[s_np + defs.AstNode.next]
                        goto .loop
                    end
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 ~= defs.TY_STRUCT then
                        if t0 ~= defs.TY_ENUM then
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_bad_method_ty
                            invoke hsys.diag_err
                            s_cur:32 = mem32[s_np + defs.AstNode.next]
                            goto .loop
                        end
                    end
                    t0:32 = mem32[r0 + defs.TypeDesc.sym_id]
                    mem64[stack + frame.fn_sym] = t0    // owner_sym_id
                    a0 := t0
                    a1 = mem64[s_np + defs.AstNode.ptr]
                    a2 = mem64[s_np + defs.AstNode.len]
                    invoke lookup_method
                    if r0 ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_dup_top
                        invoke hsys.diag_err
                    end
                    a0 = defs.SYMK_METHOD
                    movi @a1, SCOPE_CLOSED
                    a2 = mem64[s_np + defs.AstNode.ptr]
                    a3 = mem64[s_np + defs.AstNode.len]
                    a4:32 = mem32[s_np + defs.AstNode.line]
                    invoke alloc_sym
                    mem64[stack + frame.fsym] = r0
                    if r0 ~= 0 then
                        mem32[s_np + defs.AstNode.d] = r0:32
                        a0 := r0
                        invoke sym_ptr
                        s_tmp := r0
                        mem32[s_tmp + defs.Sym.node_id] = s_cur:32
                        t0 = mem64[stack + frame.fn_sym]
                        mem32[s_tmp + defs.Sym.slot] = t0:32
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        t1 = 0
                        a1 := t0
                        a1 &= defs.NFLG_EXPORT_C
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXPORT_C
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXPORT
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXPORT
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXTERN_C
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXTERN_C
                            t1 |= defs.SFLG_WIDE_CLOBBERS
                            t1 |= defs.SFLG_FP_CLOBBERS
                        end
                        a1 := t0
                        a1 &= defs.NFLG_EXTERN_ASM
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_EXTERN_ASM
                            t1 |= defs.SFLG_WIDE_CLOBBERS
                        end
                        a1 := t0
                        a1 &= defs.NFLG_INLINE
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_INLINE
                        end
                        a1 := t0
                        a1 &= defs.NFLG_NOINLINE
                        if a1 ~= 0 then
                            t1 |= defs.SFLG_NOINLINE
                        end
                        mem32[s_tmp + defs.Sym.flags] = t1:32
                        // Link at head of owner_sym.val
                        a0 = mem64[stack + frame.fn_sym]
                        invoke sym_ptr
                        t0 = mem64[r0 + defs.Sym.val]
                        mem32[s_tmp + defs.Sym.next_field] = t0:32
                        t1 = mem64[stack + frame.fsym]
                        mem64[r0 + defs.Sym.val] = t1
                    end
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_TYPE_ALIAS then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                s_tmp := r0
                t0:32 = mem32[s_np + defs.AstNode.flags]
                movi @t1, defs.NFLG_DISTINCT
                t0 &= t1
                if t0 ~= 0 then
                    a0:32 = mem32[s_np + defs.AstNode.d]
                    a1:32 = mem32[s_np + defs.AstNode.line]
                    a2 := s_tmp
                    invoke resolve_distinct
                    s_tmp := r0
                end
                mem32[s_np + defs.AstNode.type_id] = s_tmp:32
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tmp:32
                end
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_EXPORT
                if t0 ~= 0 then
                    a0 := s_tmp
                    a1:32 = mem32[s_np + defs.AstNode.line]
                    invoke check_type_exported
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind ~= defs.NK_STRUCT_DECL then
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end

            a0:32 = mem32[s_np + defs.AstNode.d]
            if a0 ~= 0 then
                invoke layout_one_struct
            end

            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// layout_one_struct(struct_sym_id: arg0, state): on-demand cycle-checked struct/union layout
align 4
layout_one_struct:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
		let t0 @ abi.t0, t1 @ abi.t1
		let s_symid @ abi.s0, s_symp @ abi.s1, s_np @ abi.s2, s_tmp @ abi.s3, s_stid @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(off: u64, maxal: u64, fcur: u64, fhead: u64, ftail: u64, fcnt: u64, fsize: u64, falign: u64, ftid: u64, fsym: u64, saved_ns: u64), align 16
			s_symid := a0
			if s_symid == 0 then
				goto .ret
			end
			invoke sym_ptr
			s_symp := r0
			t0:32 = mem32[s_symp + defs.Sym.flags]
			movi @t1, defs.SFLG_LAID_OUT
			t1 &= t0
			if t1 ~= 0 then
				goto .ret
			end
			s_stid:32 = mem32[s_symp + defs.Sym.type_id]
			if s_stid == 0 then
				goto .ret
			end
			// Imported structs (node_id == 0 or already-sized) are already laid out
			a0:32 = mem32[s_symp + defs.Sym.node_id]
			if a0 == 0 then
				movi @t1, defs.SFLG_LAID_OUT
				t0 |= t1
				mem32[s_symp + defs.Sym.flags] = t0:32
				goto .ret
			end
			a0 := s_stid
			invoke type_ptr
			t1:32 = mem32[r0 + defs.TypeDesc.size]
			if t1 >u 0 then
				t0:32 = mem32[s_symp + defs.Sym.flags]
				movi @t1, defs.SFLG_LAID_OUT
				t0 |= t1
				mem32[s_symp + defs.Sym.flags] = t0:32
				goto .ret
			end
			t0:32 = mem32[s_symp + defs.Sym.flags]
			movi @t1, defs.SFLG_EVALUATING
			t1 &= t0
			if t1 ~= 0 then
				a0:32 = mem32[s_symp + defs.Sym.node_id]
				invoke parser.node_ptr
				a0:32 = mem32[r0 + defs.AstNode.line]
				addr.near @a1, m_struct_cycle
				invoke hsys.diag_err
				goto .ret
			end
			movi @t1, defs.SFLG_EVALUATING
			t0 |= t1
			mem32[s_symp + defs.Sym.flags] = t0:32

			// Save cur_ns_sym and switch to owning namespace if struct lives in a namespace
			t0 = mem64[state + defs.State.cur_ns_sym]
			mem64[stack + frame.saved_ns] = t0
			t0:32 = mem32[s_symp + defs.Sym.slot]
			if t0 ~= 0 then
				a0 := t0
				invoke sym_ptr
				t1:32 = mem32[r0 + defs.Sym.kind]
				if t1 == defs.SYMK_NAMESPACE then
					t0:32 = mem32[s_symp + defs.Sym.slot]
					mem64[state + defs.State.cur_ns_sym] = t0
				end
			end

			a0:32 = mem32[s_symp + defs.Sym.node_id]
			invoke parser.node_ptr
			s_np := r0

			t0 = 0
			mem64[stack + frame.off] = t0
			mem64[stack + frame.fcnt] = t0
			mem64[stack + frame.fhead] = t0
			mem64[stack + frame.ftail] = t0
			t0 = 1
			mem64[stack + frame.maxal] = t0

			t0:32 = mem32[s_np + defs.AstNode.a]
			mem64[stack + frame.fcur] = t0
		.fld_loop:
			t0 = mem64[stack + frame.fcur]
			if t0 == 0 then
				goto .fld_done
			end
			a0 := t0
			invoke parser.node_ptr
			s_tmp := r0                         // field AstNode*

			a0:32 = mem32[s_tmp + defs.AstNode.a]
			invoke resolve_type
			mem64[stack + frame.ftid] = r0      // field type_id
			mem32[s_tmp + defs.AstNode.type_id] = r0:32

			// Ensure by-value struct field (including arrays of structs) is laid out (with cycle check) before reading size/align
			if r0 ~= 0 then
				if r0 ~= defs.TY_ID_ERROR then
					a0 := r0
				.chk_val_agg:
					invoke type_ptr
					t0:32 = mem32[r0 + defs.TypeDesc.kind]
					if t0 == defs.TY_ARRAY then
						a0:32 = mem32[r0 + defs.TypeDesc.elem]
						if a0 ~= 0 then
							goto .chk_val_agg
						end
					elseif t0 == defs.TY_STRUCT then
						a0:32 = mem32[r0 + defs.TypeDesc.sym_id]
						if a0 ~= 0 then
							invoke layout_one_struct
						end
					end
				end
			end

			// Exported struct/union must not expose private local types in fields
			t0:32 = mem32[s_np + defs.AstNode.flags]
			t0 &= defs.NFLG_EXPORT
			if t0 ~= 0 then
				a0 = mem64[stack + frame.ftid]
				a1:32 = mem32[s_tmp + defs.AstNode.line]
				invoke check_type_exported
			end

			a0 = mem64[stack + frame.ftid]
			invoke type_ptr
			t0:32 = mem32[r0 + defs.TypeDesc.size]
			mem64[stack + frame.fsize] = t0
			t1:32 = mem32[r0 + defs.TypeDesc.align]
			if t1 == 0 then
				t1 = 1
			end
			t0:32 = mem32[s_np + defs.AstNode.flags]
			t0 &= defs.NFLG_PACKED
			if t0 ~= 0 then
				t1 = 1
			end
			mem64[stack + frame.falign] = t1

			// Align off up to falign (or offset 0 for union)
			t0:32 = mem32[s_np + defs.AstNode.flags]
			movi @a0, defs.NFLG_UNION
			t0 &= a0
			if t0 ~= 0 then
				t0 = 0
				mem64[s_tmp + defs.AstNode.val] = t0
			else
				t0 = mem64[stack + frame.off]
				t1 -= 1
				t0 += t1
				t1 = ~t1
				t0 &= t1
				mem64[stack + frame.off] = t0
				mem64[s_tmp + defs.AstNode.val] = t0
			end

			// Check duplicate field name
			a0 := s_stid
			invoke type_ptr
			t1 = mem64[stack + frame.fhead]
			mem32[r0 + defs.TypeDesc.elem] = t1:32
			a0 := s_stid
			a1 = mem64[s_tmp + defs.AstNode.ptr]
			a2 = mem64[s_tmp + defs.AstNode.len]
			invoke lookup_field
			if r0 ~= 0 then
				a0:32 = mem32[s_tmp + defs.AstNode.line]
				addr.near @a1, m_dup_field
				invoke hsys.diag_err
			end

			// Allocate SYMK_FIELD symbol (scope = SCOPE_CLOSED so not in lexical scope)
			a0 = defs.SYMK_FIELD
			movi @a1, SCOPE_CLOSED
			a2 = mem64[s_tmp + defs.AstNode.ptr]
			a3 = mem64[s_tmp + defs.AstNode.len]
			a4:32 = mem32[s_tmp + defs.AstNode.line]
			invoke alloc_sym
			mem64[stack + frame.fsym] = r0
			if r0 ~= 0 then
				a0 := r0
				invoke sym_ptr
				t0 = mem64[stack + frame.ftid]
				mem32[r0 + defs.Sym.type_id] = t0:32
				t0 = mem64[s_tmp + defs.AstNode.val]
				mem32[r0 + defs.Sym.slot] = t0:32
				t0 = mem64[stack + frame.fcur]
				mem32[r0 + defs.Sym.node_id] = t0:32
				t0 = mem64[stack + frame.fsize]
				mem64[r0 + defs.Sym.aux] = t0
				t0 = mem64[stack + frame.fhead]
				if t0 == 0 then
					t1 = mem64[stack + frame.fsym]
					mem64[stack + frame.fhead] = t1
					mem64[stack + frame.ftail] = t1
				else
					a0 = mem64[stack + frame.ftail]
					invoke sym_ptr
					t1 = mem64[stack + frame.fsym]
					mem32[r0 + defs.Sym.next_field] = t1:32
					mem64[stack + frame.ftail] = t1
				end
			end

			// Advance offset (or track max field size for union) & update max_align
			t0:32 = mem32[s_np + defs.AstNode.flags]
			movi @a0, defs.NFLG_UNION
			t0 &= a0
			if t0 ~= 0 then
				t0 = mem64[stack + frame.off]
				t1 = mem64[stack + frame.fsize]
				if t1 >u t0 then
					mem64[stack + frame.off] = t1
				end
			else
				t0 = mem64[stack + frame.off]
				t1 = mem64[stack + frame.fsize]
				t0 += t1
				mem64[stack + frame.off] = t0
			end
			t0 = mem64[stack + frame.falign]
			t1 = mem64[stack + frame.maxal]
			if t0 >u t1 then
				mem64[stack + frame.maxal] = t0
			end
			t0 = mem64[stack + frame.fcnt]
			t0 += 1
			mem64[stack + frame.fcnt] = t0

			t0:32 = mem32[s_tmp + defs.AstNode.next]
			mem64[stack + frame.fcur] = t0
			goto .fld_loop

		.fld_done:
			// Tail-pad struct size to max_align
			t0 = mem64[stack + frame.off]
			t1 = mem64[stack + frame.maxal]
			t1 -= 1
			t0 += t1
			t1 = ~t1
			t0 &= t1
			mem64[stack + frame.off] = t0

			a0 := s_stid
			invoke type_ptr
			t0 = mem64[stack + frame.off]
			mem32[r0 + defs.TypeDesc.size] = t0:32
			t0 = mem64[stack + frame.maxal]
			mem32[r0 + defs.TypeDesc.align] = t0:32
			t0 = mem64[stack + frame.fhead]
			mem32[r0 + defs.TypeDesc.elem] = t0:32
			t0 = mem64[stack + frame.fcnt]
			mem32[r0 + defs.TypeDesc.count] = t0:32

			t0 = mem64[stack + frame.saved_ns]
			mem64[state + defs.State.cur_ns_sym] = t0
			t0:32 = mem32[s_symp + defs.Sym.flags]
			movi @t1, defs.SFLG_EVALUATING
			t1 = ~t1
			t0 &= t1
			movi @t1, defs.SFLG_LAID_OUT
			t0 |= t1
			mem32[s_symp + defs.Sym.flags] = t0:32
		.ret:
		end
		ret
	end

contract _typed_const
	inputs abi.arg0, abi.arg1, state
	outputs abi.ret0
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_typed_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let item @ abi.s0, ty @ abi.s1, sign @ abi.s2, saved_ns @ abi.s3
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
			item := a0
			ty := a1
			a0 := ty
			invoke is_float_type
			if r0 == 0 then
				a0 := item
				invoke eval_const_expr
				a0 := r0
				a1 := ty
				invoke norm_const_val
				goto .done
			end
			a0 := item
			a1 := ty
			invoke concretize_untyped
			a0 := item
			invoke parser.node_ptr
			item := r0
			sign = 0
			t0 = mem32[item + defs.AstNode.kind]
			if t0 == defs.NK_UNARY then
				t0 = mem32[item + defs.AstNode.op]
				if t0 ~= defs.OP_NEG then
					goto .bad
				end
				movi @sign, 0x8000000000000000
				if ty == defs.TY_ID_F32 then
					sign >>= 32
				end
				a0 = mem32[item + defs.AstNode.a]
				invoke parser.node_ptr
				item := r0
				t0 = mem32[item + defs.AstNode.kind]
			end
			if t0 == defs.NK_FLOAT_LIT then
				if ty == defs.TY_ID_F32 then
					r0 = mem32[item + defs.AstNode.a]
				else
					r0 = mem64[item + defs.AstNode.val]
				end
			elseif t0 == defs.NK_IDENT then
				goto .named
			elseif t0 == defs.NK_FIELD then
			.named:
				a0 = mem32[item + defs.AstNode.d]
				if a0 == 0 then
					goto .bad
				end
				invoke sym_ptr
				t0 = mem32[r0 + defs.Sym.kind]
				if t0 ~= defs.SYMK_CONST then
					goto .bad
				end
				t0 = mem32[r0 + defs.Sym.flags]
				t0 &= defs.SFLG_INIT
				if t0 == 0 then
					t0 = mem32[r0 + defs.Sym.flags]
					t0 &= defs.SFLG_EVALUATING
					if t0 ~= 0 then
						a0 = mem32[item + defs.AstNode.line]
						addr.near @a1, m_const_cycle
						invoke hsys.diag_err
						r0 = 0
						goto .done
					end
					item := r0
					a0 = mem32[item + defs.Sym.node_id]
					if a0 ~= 0 then
						invoke parser.node_ptr
						a0 := r0
						// Resolve the initializer in its declaration's namespace.
						saved_ns = mem64[state + defs.State.cur_ns_sym]
						t0 = mem32[item + defs.Sym.slot]
						mem64[state + defs.State.cur_ns_sym] = t0
						invoke _layout_const
						mem64[state + defs.State.cur_ns_sym] = saved_ns
					end
					r0 := item
				end
				t0 = mem32[r0 + defs.Sym.type_id]
				if t0 == defs.TY_ID_UNTYPED_FLOAT then
					if ty == defs.TY_ID_F32 then
						r0 = mem64[r0 + defs.Sym.aux]
						goto .signed
					end
				end
				r0 = mem64[r0 + defs.Sym.val]
			else
			.bad:
				a0 = mem32[item + defs.AstNode.line]
				addr.near @a1, m_not_const
				invoke hsys.diag_err
				r0 = 0
				goto .done
			end
		.signed:
			r0 ^= sign
		.done:
		end
		ret
	end

contract _const_array
	inputs abi.arg0, abi.arg1, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_const_array:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let decl @ abi.s0, elem @ abi.s1, width @ abi.s2, dest @ abi.s3, cur @ abi.s4
		frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(limit: u64), align 16
			decl := a0
			mem32[decl + defs.AstNode.type_id] = a1:32
			if a1 == 0 then
				goto .bad
			end
			a0 := a1
			invoke type_ptr
			t0 = mem32[r0 + defs.TypeDesc.kind]
			if t0 ~= defs.TY_ARRAY then
				goto .bad
			end
			elem = mem32[r0 + defs.TypeDesc.elem]
			if elem <u defs.TY_ID_BOOL then
				goto .bad
			elseif elem >u defs.TY_ID_F64 then
				goto .bad
			end
			width = mem32[r0 + defs.TypeDesc.align]
			mem32[decl + defs.AstNode.op] = width:32
			a0 = mem32[r0 + defs.TypeDesc.size]
			mem32[decl + defs.AstNode.c] = a0:32
			// Zeroed arena storage also supplies the omitted suffix.
			invoke hsys.alloc
			dest := r0
			mem64[decl + defs.AstNode.val] = dest
			t0 = mem32[decl + defs.AstNode.c]
			t0 += dest
			mem64[stack + frame.limit] = t0
			cur = mem32[decl + defs.AstNode.b]
			while cur ~= 0 do
				t0 = mem64[stack + frame.limit]
				if dest >=u t0 then
					a0 = mem32[decl + defs.AstNode.line]
					addr.near @a1, .excess
					invoke hsys.diag_err
					goto .done
				end
				a0 := cur
				a1 := elem
				invoke check_expr
				if r0 == defs.TY_ID_ERROR then
					goto .done
				end
				a1 := r0
				a0 := elem
				invoke types_compatible
				if r0 == 0 then
					a0 := cur
					invoke parser.node_ptr
					a0 = mem32[r0 + defs.AstNode.line]
					addr.near @a1, m_ty_mismatch
					invoke hsys.diag_err
					goto .done
				end
				a0 := cur
				a1 := elem
				invoke _typed_const
				if width == 1 then
					mem8[dest] = r0
				elseif width == 2 then
					mem16[dest] = r0
				elseif width == 4 then
					mem32[dest] = r0:32
				else
					mem64[dest] = r0
				end
				dest += width
				a0 := cur
				invoke parser.node_ptr
				cur = mem32[r0 + defs.AstNode.next]
			end
			goto .done
		.bad:
			a0 = mem32[decl + defs.AstNode.line]
			addr.near @a1, .invalid
			invoke hsys.diag_err
		.done:
		end
		ret
	end
.invalid: byte "constant array requires [N]T with integer, bool or float elements", 0
.excess: byte "too many constant array elements", 0

contract _layout_const
	inputs abi.arg0, state
	outputs none
	clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
	stack_net 0
end
align 4
_layout_const:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
		let s_np @ abi.s0, s_tmp @ abi.s1
		frame save abi.lr, abi.s0, abi.s1, locals(off: u64, fsize: u64, falign: u64), align 16
			s_np := a0
			// Forward float references may have already laid out this declaration.
			t0 = mem32[s_np + defs.AstNode.type_id]
			if t0 ~= 0 then
				goto .done
			end
			t0 = mem32[s_np + defs.AstNode.op]
			if t0 ~= 0 then
				a0 = mem32[s_np + defs.AstNode.a]
				invoke resolve_type
				s_tmp := r0
				a0 := s_np
				a1 := s_tmp
				invoke _const_array
				t0 = 0
				mem64[stack + frame.off] = t0
				goto .const_symbol
			end
			s_tmp = 0
			a0:32 = mem32[s_np + defs.AstNode.a]
			if a0 ~= 0 then
				invoke resolve_type
				s_tmp := r0
				if s_tmp ~= 0 then
					if s_tmp ~= defs.TY_ID_ERROR then
						a0 := s_tmp
						invoke is_int_type
						if r0 == 0 then
							a0 := s_tmp
							invoke type_ptr
							t0:32 = mem32[r0 + defs.TypeDesc.kind]
							if t0 ~= defs.TY_BOOL then
								if t0 ~= defs.TY_ENUM then
									if t0 ~= defs.TY_FLOAT then
										a0:32 = mem32[s_np + defs.AstNode.line]
										addr.near @a1, m_agg_const
										invoke hsys.diag_err
										s_tmp = defs.TY_ID_ERROR
									end
								end
							end
						end
					end
				end
			end
			// Type-check initializer with declared type hint (with SFLG_EVALUATING guard)
			a0:32 = mem32[s_np + defs.AstNode.d]
			if a0 ~= 0 then
				invoke sym_ptr
				t0:32 = mem32[r0 + defs.Sym.flags]
				movi @a1, defs.SFLG_EVALUATING
				t0 |= a1
				mem32[r0 + defs.Sym.flags] = t0:32
			end
			a0:32 = mem32[s_np + defs.AstNode.b]
			a1 := s_tmp
			invoke check_expr
			mem64[stack + frame.fsize] = r0         // expr_tid
			t0 = 0
			mem64[stack + frame.off] = t0
			mem64[stack + frame.falign] = t0
			if s_tmp ~= 0 then
				// Declared type present: verify compatibility
				a0 := s_tmp
				a1 = mem64[stack + frame.fsize]
				invoke types_compatible
				if r0 == 0 then
					a0:32 = mem32[s_np + defs.AstNode.line]
					addr.near @a1, m_ty_mismatch
					invoke hsys.diag_err
					goto .const_clear_eval
				end
				if s_tmp == defs.TY_ID_ERROR then
					goto .const_clear_eval
				end
				a0 = mem32[s_np + defs.AstNode.b]
				a1 := s_tmp
				invoke _typed_const
				mem64[stack + frame.off] = r0
				goto .const_clear_eval
			else
				// Inferred const type from check_expr result
				t0 = mem64[stack + frame.fsize]
				if t0 == defs.TY_ID_ERROR then
					s_tmp = defs.TY_ID_ERROR
					goto .const_clear_eval
				elseif t0 == defs.TY_ID_BOOL then
					s_tmp = defs.TY_ID_BOOL
					a0:32 = mem32[s_np + defs.AstNode.b]
					invoke eval_const_expr
					a0 := r0
					a1 := s_tmp
					invoke norm_const_val
					mem64[stack + frame.off] = r0
					goto .const_clear_eval
				elseif t0 == defs.TY_ID_UNTYPED_FLOAT then
					s_tmp = defs.TY_ID_UNTYPED_FLOAT
					goto .const_infer_flt
				elseif t0 == defs.TY_ID_F32 then
					s_tmp = defs.TY_ID_F32
					goto .const_infer_flt
				elseif t0 == defs.TY_ID_F64 then
					s_tmp = defs.TY_ID_F64
				.const_infer_flt:
					a0:32 = mem32[s_np + defs.AstNode.b]
					invoke parser.node_ptr
					t0:32 = mem32[r0 + defs.AstNode.kind]
					if t0 == defs.NK_FLOAT_LIT then
						if s_tmp == defs.TY_ID_F32 then
							t0:32 = mem32[r0 + defs.AstNode.a]
						else
							if s_tmp == defs.TY_ID_UNTYPED_FLOAT then
								t0:32 = mem32[r0 + defs.AstNode.a]
								mem64[stack + frame.falign] = t0
							end
							t0 = mem64[r0 + defs.AstNode.val]
						end
						mem64[stack + frame.off] = t0
						goto .const_clear_eval
					elseif t0 == defs.NK_UNARY then
						t0:32 = mem32[r0 + defs.AstNode.op]
						if t0 == defs.OP_NEG then
							a0:32 = mem32[r0 + defs.AstNode.a]
							invoke parser.node_ptr
							t0:32 = mem32[r0 + defs.AstNode.kind]
							if t0 == defs.NK_FLOAT_LIT then
								if s_tmp == defs.TY_ID_F32 then
									t0:32 = mem32[r0 + defs.AstNode.a]
									movi @a0, 0x80000000
									t0 ^= a0
								else
									if s_tmp == defs.TY_ID_UNTYPED_FLOAT then
										t0:32 = mem32[r0 + defs.AstNode.a]
										movi @a1, 0x80000000
										t0 ^= a1
										mem64[stack + frame.falign] = t0
									end
									t0 = mem64[r0 + defs.AstNode.val]
									movi @a0, 0x8000000000000000
									t0 ^= a0
								end
								mem64[stack + frame.off] = t0
								goto .const_clear_eval
							end
						end
					end
					a0:32 = mem32[s_np + defs.AstNode.line]
					addr.near @a1, m_not_const
					invoke hsys.diag_err
					goto .const_clear_eval
				elseif t0 == defs.TY_ID_UNTYPED_INT then
					s_tmp = defs.TY_ID_UNTYPED_INT
					a0:32 = mem32[s_np + defs.AstNode.b]
					invoke eval_const_expr
					mem64[stack + frame.off] = r0
					goto .const_clear_eval
				else
					a0 := t0
					invoke is_int_type
					if r0 == 0 then
						a0 = mem64[stack + frame.fsize]
						invoke type_ptr
						t0:32 = mem32[r0 + defs.TypeDesc.kind]
						if t0 ~= defs.TY_ENUM then
							a0:32 = mem32[s_np + defs.AstNode.line]
							addr.near @a1, m_agg_const
							invoke hsys.diag_err
							s_tmp = defs.TY_ID_ERROR
							goto .const_clear_eval
						end
					end
					s_tmp = mem64[stack + frame.fsize]
					a0:32 = mem32[s_np + defs.AstNode.b]
					invoke eval_const_expr
					a0 := r0
					a1 := s_tmp
					invoke norm_const_val
					mem64[stack + frame.off] = r0
				end
			end
			.const_clear_eval:
			mem32[s_np + defs.AstNode.type_id] = s_tmp:32
			t0 = mem64[stack + frame.off]
			mem64[s_np + defs.AstNode.val] = t0
		.const_symbol:
			a0:32 = mem32[s_np + defs.AstNode.d]
			if a0 ~= 0 then
				invoke sym_ptr
				mem32[r0 + defs.Sym.type_id] = s_tmp:32
				t0 = mem64[stack + frame.off]
				mem64[r0 + defs.Sym.val] = t0
				if s_tmp == defs.TY_ID_UNTYPED_FLOAT then
					t0 = mem64[stack + frame.falign]
					mem64[r0 + defs.Sym.aux] = t0
				end
				t0:32 = mem32[r0 + defs.Sym.flags]
				movi @a1, defs.SFLG_EVALUATING
				a1 = ~a1
				t0 &= a1
				t0 |= defs.SFLG_INIT | defs.SFLG_READONLY
				mem32[r0 + defs.Sym.flags] = t0:32
			end
		.done:
		end
		ret
	end

align 4
// layout_structs(head_id: arg0): evaluate consts, const asserts, function signatures, imports, emits
layout_structs:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0
        let s_cur @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_tmp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fcur: u64, fcnt: u64, fsize: u64, falign: u64), align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]

            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke layout_structs
            elseif s_kind == defs.NK_NAMESPACE then
                t0:32 = mem32[s_np + defs.AstNode.d]
                if t0 ~= 0 then
                    a0 := t0
                    invoke check_ns_collisions
                    t0:32 = mem32[s_np + defs.AstNode.d]
                    mem64[state + defs.State.cur_ns_sym] = t0
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke layout_structs
                    t0 = 0
                    mem64[state + defs.State.cur_ns_sym] = t0
                end
            elseif s_kind == defs.NK_CONST_IF then
                t0 = mem64[s_np + defs.AstNode.val]
                if t0 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke layout_structs
                elseif t0 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    invoke layout_structs
                end
            elseif s_kind == defs.NK_IMPORT_DECL then
                // Already loaded by resolve_imports before collect_decls
            elseif s_kind == defs.NK_EMIT_DECL then
				t0 = mem32[s_np + defs.AstNode.a]
				if t0 == 0 then
					goto .next_decl
				end
                a0 = mem64[s_np + defs.AstNode.ptr]
                a1 = mem64[s_np + defs.AstNode.len]
                invoke lookup_sym
                if r0 == 0 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_unk_module
                    invoke hsys.diag_err
                else
                    s_tmp := r0
                    a0 := r0
                    invoke sym_ptr
                    t0:32 = mem32[r0 + defs.Sym.kind]
                    if t0 ~= defs.SYMK_MODULE then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_unk_module
                        invoke hsys.diag_err
                    else
                        mem32[s_np + defs.AstNode.d] = s_tmp:32
						t0 = mem32[s_np + defs.AstNode.op]
						if t0 == defs.LINK_SYMBOL then
							let length @ abi.arg2
							a0 = mem32[s_np + defs.AstNode.a]
							invoke parser.node_ptr
							a1 = mem64[r0 + defs.AstNode.ptr]
							length = mem64[r0 + defs.AstNode.len]
							a0 := s_tmp
							invoke interop_reexp.lookup_priv_sym
							if r0 ~= 0 then
								a0 = mem32[s_np + defs.AstNode.line]
								addr.near @a1, m_link_private
								invoke hsys.diag_err
							end
						elseif t0 == defs.LINK_C_ALIAS then
							let a2 @ abi.arg2
							a0 = mem32[s_np + defs.AstNode.a]
							invoke parser.node_ptr
							a1 = mem64[r0 + defs.AstNode.ptr]
							a2 = mem64[r0 + defs.AstNode.len]
							a0 := s_tmp
							invoke interop.lookup_mod_member
							if r0 == 0 then
								goto .bad_c_alias
							end
							a0 := r0
							invoke sym_ptr
							t0 = mem32[r0 + defs.Sym.kind]
							if t0 ~= defs.SYMK_IMPORT_FUNC then
								goto .bad_c_alias
							end
							t0 = mem32[r0 + defs.Sym.flags]
							t0 &= defs.SFLG_EXPORT_C
							if t0 == 0 then
							.bad_c_alias:
								a0 = mem32[s_np + defs.AstNode.line]
								addr.near @a1, m_c_alias
								invoke hsys.diag_err
							end
						end
                    end
                end
            elseif s_kind == defs.NK_PIN_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke resolve_type
                s_tmp := r0
                mem32[s_np + defs.AstNode.type_id] = s_tmp:32
                if s_tmp ~= 0 then
                    if s_tmp ~= defs.TY_ID_ERROR then
                        a0 := s_tmp
                        invoke is_scalar_type
                        if r0 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_bad_pin_ty
                            invoke hsys.diag_err
                        else
                            a0 := s_tmp
                            invoke is_float_type
                            if r0 ~= 0 then
                                a0:32 = mem32[s_np + defs.AstNode.line]
                                addr.near @a1, m_bad_pin_ty
                                invoke hsys.diag_err
                            end
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_ptr
                    mem32[r0 + defs.Sym.type_id] = s_tmp:32
                end
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_EXPORT
                if t0 ~= 0 then
                    a0 := s_tmp
                    a1:32 = mem32[s_np + defs.AstNode.line]
                    invoke check_type_exported
                end
            elseif s_kind == defs.NK_SHADER_DECL then
                a0 := s_cur
                invoke sh.check_header
            elseif s_kind == defs.NK_SHADER_EMIT then
                a0 := s_cur
                invoke sh.check_emit
            elseif s_kind == defs.NK_CONST_DECL then
				a0 := s_np
				invoke _layout_const
            elseif s_kind == defs.NK_CONST_ASSERT then
                a0:32 = mem32[s_np + defs.AstNode.a]
                a1 = defs.TY_ID_BOOL
                invoke check_expr
                if r0 ~= defs.TY_ID_BOOL then
                    if r0 ~= defs.TY_ID_ERROR then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_cond_bool
                        invoke hsys.diag_err
                    end
                else
                    a0:32 = mem32[s_np + defs.AstNode.a]
                    invoke eval_const_expr
                    if r1 ~= 0 then
                        if r0 == 0 then
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_cassert_fail
                            invoke hsys.diag_err
                        end
                    end
                end
            elseif s_kind == defs.NK_FUNC_DECL then
                // Resolve return types (reject aggregate struct/array by-value returns)
                a0:32 = mem32[s_np + defs.AstNode.b]
                invoke resolve_type
                mem64[stack + frame.fsize] = r0         // ret1
                if r0 == defs.TY_ID_U8X32 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_byte_vec_ret
                    invoke hsys.diag_err
                end
                r0 = mem64[stack + frame.fsize]
                if r0 ~= 0 then
                    a0 := r0
                    invoke unwrap_distinct
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_STRUCT then
                        goto .bad_ret1_agg
                    elseif t0 == defs.TY_ARRAY then
                    .bad_ret1_agg:
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_agg_sig
                        invoke hsys.diag_err
                    elseif t0 == defs.TY_FLOAT then
                        goto .mark_ret1_fp
                    elseif t0 == defs.TY_VEC then
                    .mark_ret1_fp:
                        a0:32 = mem32[s_np + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            a1:32 = mem32[r0 + defs.Sym.flags]
                            a1 |= defs.SFLG_FP_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = a1:32
                        end
                    end
                end
                a0:32 = mem32[s_np + defs.AstNode.op]
                invoke resolve_type
                mem64[stack + frame.falign] = r0        // ret2
                if r0 == defs.TY_ID_U8X32 then
                    a0:32 = mem32[s_np + defs.AstNode.line]
                    addr.near @a1, m_byte_vec_ret
                    invoke hsys.diag_err
                end
                r0 = mem64[stack + frame.falign]
                if r0 ~= 0 then
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_STRUCT then
                        goto .bad_ret2_agg
                    elseif t0 == defs.TY_ARRAY then
                    .bad_ret2_agg:
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_agg_sig
                        invoke hsys.diag_err
                    elseif t0 == defs.TY_FLOAT then
                        goto .mark_ret2_fp
                    elseif t0 == defs.TY_VEC then
                    .mark_ret2_fp:
                        a0:32 = mem32[s_np + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            a1:32 = mem32[r0 + defs.Sym.flags]
                            a1 |= defs.SFLG_FP_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = a1:32
                        end
                    end
                end

                // Spans and wide vectors already use ret0+ret1.
                r0 = mem64[stack + frame.falign]
                if r0 ~= defs.TY_ID_VOID then
                    a0 = mem64[stack + frame.fsize]
                    if a0 ~= 0 then
                        invoke is_span_type
                        if r0 ~= 0 then
                            goto .span_ret2
                        end
                    end
                    a0 = mem64[stack + frame.falign]
                    if a0 ~= 0 then
                        invoke is_span_type
                        if r0 ~= 0 then
                        .span_ret2:
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_span_ret2
                            invoke hsys.diag_err
                        end
                    end
                    a0 = mem64[stack + frame.fsize]
                    if a0 ~= 0 then
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        a1:32 = mem32[r0 + defs.TypeDesc.size]
                        if t0 == defs.TY_VEC then
                            if a1 >u 8 then
                                a0:32 = mem32[s_np + defs.AstNode.line]
                                addr.near @a1, m_vec_ret2
                                invoke hsys.diag_err
                            end
                        end
                    end
                    a0 = mem64[stack + frame.falign]
                    if a0 ~= 0 then
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        a1:32 = mem32[r0 + defs.TypeDesc.size]
                        if t0 == defs.TY_VEC then
                            if a1 >u 8 then
                                a0:32 = mem32[s_np + defs.AstNode.line]
                                addr.near @a1, m_vec_ret2
                                invoke hsys.diag_err
                            end
                        end
                    end
                end

                // Reject 2 returns and f32/f64/vec returns on export "c" / extern "c"
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C
                if t0 ~= 0 then
                    r0 = mem64[stack + frame.falign]
                    if r0 ~= defs.TY_ID_VOID then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_c_ret2
                        invoke hsys.diag_err
                    end
                    a0 = mem64[stack + frame.fsize]
                    if a0 ~= 0 then
                        invoke is_span_type
                        if r0 ~= 0 then
                        .span_c_ret:
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_span_c
                            invoke hsys.diag_err
                            goto .c_ret_done
                        end
                        a0 = mem64[stack + frame.fsize]
                        invoke unwrap_distinct
                        a0 := r0
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.kind]
                        if t0 == defs.TY_FLOAT then
                            goto .bad_c_ret_fp
                        elseif t0 == defs.TY_VEC then
                        .bad_c_ret_fp:
                            a0:32 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_c_float
                            invoke hsys.diag_err
                        end
                    .c_ret_done:
                    end
                end

                // Resolve param types and count params (reject aggregate struct/array by-value params, and f32/f64/vec on C ABI)
                t0 = 0
                mem64[stack + frame.fcnt] = t0
                t0:32 = mem32[s_np + defs.AstNode.a]
                mem64[stack + frame.fcur] = t0
            .prm_loop:
                t0 = mem64[stack + frame.fcur]
                if t0 == 0 then
                    goto .prm_done
                end
                a0 := t0
                invoke parser.node_ptr
                s_tmp := r0
                a0:32 = mem32[s_tmp + defs.AstNode.a]
                invoke resolve_type
                mem32[s_tmp + defs.AstNode.type_id] = r0:32
                if r0 ~= 0 then
                    a0 := r0
                    invoke is_span_type
                    if r0 ~= 0 then
                    .span_c_param:
                        a1:32 = mem32[s_np + defs.AstNode.flags]
                        a1 &= defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C
                        if a1 ~= 0 then
                            a0:32 = mem32[s_tmp + defs.AstNode.line]
                            addr.near @a1, m_span_c
                            invoke hsys.diag_err
                        end
                        goto .prm_next
                    end
                    a0:32 = mem32[s_tmp + defs.AstNode.type_id]
                    invoke unwrap_distinct
                    a0 := r0
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 == defs.TY_STRUCT then
                        goto .bad_prm_agg
                    elseif t0 == defs.TY_ARRAY then
                    .bad_prm_agg:
                        a0:32 = mem32[s_tmp + defs.AstNode.line]
                        addr.near @a1, m_agg_sig
                        invoke hsys.diag_err
                    elseif t0 == defs.TY_FLOAT then
                        goto .mark_prm_fp
                    elseif t0 == defs.TY_VEC then
                    .mark_prm_fp:
                        // Mark function sym SFLG_FP_CLOBBERS when any param is TY_VEC or TY_FLOAT
                        a0:32 = mem32[s_np + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            a1:32 = mem32[r0 + defs.Sym.flags]
                            a1 |= defs.SFLG_FP_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = a1:32
                        end
                        t0:32 = mem32[s_np + defs.AstNode.flags]
                        t0 &= defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C
                        if t0 ~= 0 then
                            a0:32 = mem32[s_tmp + defs.AstNode.line]
                            addr.near @a1, m_c_float
                            invoke hsys.diag_err
                        end
                    end
                end
            .prm_next:
                t0 = mem64[stack + frame.fcnt]
                t0 += 1
                mem64[stack + frame.fcnt] = t0
                t0:32 = mem32[s_tmp + defs.AstNode.next]
                mem64[stack + frame.fcur] = t0
                goto .prm_loop
            .prm_done:
                t0 = mem64[stack + frame.fcnt]
                if t0 >u 6 then
                    a1 = mem32[s_np + defs.AstNode.flags]
                    a1 &= defs.NFLG_EXPORT_C | defs.NFLG_EXTERN_C
                    if a1 ~= 0 then
                        if t0 >u defs.FN_PARAMS then
                            a0 = mem32[s_np + defs.AstNode.line]
                            addr.near @a1, m_c_args
                            invoke hsys.diag_err
                        end
                    else
                        t0 = mem32[s_np + defs.AstNode.flags]
                        t0 &= defs.NFLG_EXTERN_ASM
                        if t0 == 0 then
                            goto .arity_done
                        end
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_too_many_prm
                        invoke hsys.diag_err
                    end
                end
            .arity_done:
                t0 = mem64[stack + frame.fsize]
                mem32[s_np + defs.AstNode.type_id] = t0:32
                a0:32 = mem32[s_np + defs.AstNode.d]
                if a0 ~= 0 then
                    invoke sym_ptr
                    t0 = mem64[stack + frame.fsize]
                    mem32[r0 + defs.Sym.type_id] = t0:32
                    t0 = mem64[stack + frame.falign]
                    mem32[r0 + defs.Sym.ret2_type_id] = t0:32
                    t0 = mem64[stack + frame.fcnt]
                    mem64[r0 + defs.Sym.val] = t0
                    if t0 == 7 then
                        // Propagate x6 setup to callers outside the tight x0..x5 mask.
                        t0 = mem32[r0 + defs.Sym.flags]
                        a1 := t0
                        a1 &= defs.SFLG_EXPORT_C
                        if a1 ~= 0 then
                            t0 |= defs.SFLG_WIDE_CLOBBERS
                            mem32[r0 + defs.Sym.flags] = t0:32
                        end
                    end
                end

                // Exported functions/methods must not expose private local structs/enums
                t0:32 = mem32[s_np + defs.AstNode.flags]
                t0 &= defs.NFLG_EXPORT
                if t0 ~= 0 then
                    a0 = mem64[stack + frame.fsize]
                    a1:32 = mem32[s_np + defs.AstNode.line]
                    invoke check_type_exported
                    a0 = mem64[stack + frame.falign]
                    a1:32 = mem32[s_np + defs.AstNode.line]
                    invoke check_type_exported
                    t0:32 = mem32[s_np + defs.AstNode.a]
                    mem64[stack + frame.fcur] = t0
                .exp_prm_chk:
                    t0 = mem64[stack + frame.fcur]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke parser.node_ptr
                        s_tmp := r0
                        a0:32 = mem32[s_tmp + defs.AstNode.type_id]
                        a1:32 = mem32[s_np + defs.AstNode.line]
                        invoke check_type_exported
                        t0:32 = mem32[s_tmp + defs.AstNode.next]
                        mem64[stack + frame.fcur] = t0
                        goto .exp_prm_chk
                    end
                    // Exported method must belong to an exported owner type
                    t0:32 = mem32[s_np + defs.AstNode.flags]
                    t0 &= defs.NFLG_METHOD
                    if t0 ~= 0 then
                        a0:32 = mem32[s_np + defs.AstNode.d]
                        if a0 ~= 0 then
                            invoke sym_ptr
                            a0:32 = mem32[r0 + defs.Sym.slot]
                            if a0 ~= 0 then
                                invoke sym_ptr
                                a0:32 = mem32[r0 + defs.Sym.type_id]
                                a1:32 = mem32[s_np + defs.AstNode.line]
                                invoke check_type_exported
                            end
                        end
                    end
                end
            end

		.next_decl:
            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// check_bodies(head_id: arg0): type-check all non-extern function bodies
check_bodies:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_cur @ abi.s0, s_np @ abi.s1, s_kind @ abi.s2, s_tmp @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(fcur: u64, off: u64, fn_sym: u64), align 16
            s_cur := a0
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke parser.node_ptr
            s_np := r0
            s_kind:32 = mem32[s_np + defs.AstNode.kind]
            if s_kind == defs.NK_REGION_DECL then
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke check_bodies
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_NAMESPACE then
                t0:32 = mem32[s_np + defs.AstNode.d]
                mem64[state + defs.State.cur_ns_sym] = t0
                a0:32 = mem32[s_np + defs.AstNode.a]
                invoke check_bodies
                t0 = 0
                mem64[state + defs.State.cur_ns_sym] = t0
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind == defs.NK_CONST_IF then
                t0 = mem64[s_np + defs.AstNode.val]
                if t0 == 1 then
                    a0:32 = mem32[s_np + defs.AstNode.b]
                    invoke check_bodies
                elseif t0 == 2 then
                    a0:32 = mem32[s_np + defs.AstNode.c]
                    invoke check_bodies
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
			if s_kind == defs.NK_RAW_ASM then
				a0 := s_np
				invoke check_asm_payload
			end
            if s_kind == defs.NK_SHADER_DECL then
                t0:32 = mem32[s_np + defs.AstNode.b]
                if t0 ~= 0 then
                    a0 := s_cur
                    invoke sh.check_body
                end
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            if s_kind ~= defs.NK_FUNC_DECL then
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end
            t0:32 = mem32[s_np + defs.AstNode.c]
            if t0 == 0 then
                // Extern function (no body)
                s_cur:32 = mem32[s_np + defs.AstNode.next]
                goto .loop
            end

            mem64[state + defs.State.cur_fn_node] = s_cur
            t0 = mem64[state + defs.State.sym_cnt]
            mem64[state + defs.State.reg_local_start] = t0
            t0 = 0
            mem64[state + defs.State.bounds_env_len] = t0
            mem64[state + defs.State.cur_fn_has_stack_max] = t0
            mem64[state + defs.State.cur_fn_has_spills_max] = t0
            mem64[state + defs.State.cur_fn_calls_none] = t0
            mem64[state + defs.State.cur_fn_allocs_none] = t0
            mem64[state + defs.State.cur_fn_syscalls_none] = t0
            mem64[state + defs.State.cur_fn_trusted] = t0
            mem64[state + defs.State.loop_depth] = t0
            mem64[state + defs.State.flow_term] = t0
            a0 = 0
            a1 = 0
            invoke flow_restore
            a0:32 = mem32[s_np + defs.AstNode.d]
            if a0 ~= 0 then
                invoke sym_ptr
                t0 = 0
                mem64[r0 + defs.Sym.aux] = t0
            end

            invoke open_scope
            // Register params in scope 1
            t0:32 = mem32[s_np + defs.AstNode.a]
            mem64[stack + frame.fcur] = t0
        .p2_prm:
            t0 = mem64[stack + frame.fcur]
            if t0 == 0 then
                goto .p2_body
            end
            a0 := t0
            invoke parser.node_ptr
            s_tmp := r0
            a0 = mem64[s_tmp + defs.AstNode.ptr]
            a1 = mem64[s_tmp + defs.AstNode.len]
            a2 = mem64[state + defs.State.cur_scope]
            invoke lookup_sym_in_scope
            if r0 ~= 0 then
                a0:32 = mem32[s_tmp + defs.AstNode.line]
                addr.near @a1, m_dup_local
                invoke hsys.diag_err
            end
            a0 = defs.SYMK_PARAM
            a1 = mem64[state + defs.State.cur_scope]
            a2 = mem64[s_tmp + defs.AstNode.ptr]
            a3 = mem64[s_tmp + defs.AstNode.len]
            a4:32 = mem32[s_tmp + defs.AstNode.line]
            invoke alloc_sym
            mem64[stack + frame.fn_sym] = r0
            if r0 ~= 0 then
                mem32[s_tmp + defs.AstNode.d] = r0:32
                invoke alloc_fn_slot
                mem64[stack + frame.off] = r0
                a0 = mem64[stack + frame.fn_sym]
                invoke sym_ptr
                t0:32 = mem32[s_tmp + defs.AstNode.type_id]
                mem32[r0 + defs.Sym.type_id] = t0:32
                t0 = mem64[stack + frame.off]
                mem32[r0 + defs.Sym.slot] = t0:32
                t0 = mem64[stack + frame.fcur]
                mem32[r0 + defs.Sym.node_id] = t0:32
                t0 = defs.SFLG_INIT
                mem32[r0 + defs.Sym.flags] = t0:32
                a0 = mem64[stack + frame.off]
                invoke flow_set_init
            end
            t0:32 = mem32[s_tmp + defs.AstNode.next]
            mem64[stack + frame.fcur] = t0
            goto .p2_prm

        .p2_body:
            a0:32 = mem32[s_np + defs.AstNode.c]
            invoke check_block
            t0 = mem64[s_np + defs.AstNode.val]
            t0 >>= 32
            if t0 ~= 0 then
                t1 = mem64[state + defs.State.target_abi]
                if t1 == defs.ABI_PORTABLE then
                    t0 >>= 1
                    t1 = 42
                    a0 := t0
                    a0 &= t1
                    if a0 ~= t1 then
                        goto .missing_asm
                    end
                    t1 = 21
                    t0 &= t1
                    if t0 ~= t1 then
                        goto .missing_asm
                    end
                else
                    t0 >>= 1
                    t1 -= 1
                    a0 = 1
                    a0 <<= t1
                    t0 &= a0
                    if t0 == 0 then
                    .missing_asm:
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_asm_coverage
                        invoke hsys.diag_err
                    end
                end
            end
            // Definite-return check for non-void functions
            t0:32 = mem32[s_np + defs.AstNode.type_id]
            if t0 ~= defs.TY_ID_VOID then
                if t0 ~= defs.TY_ID_ERROR then
                    t0 = mem64[state + defs.State.flow_term]
                    if t0 == 0 then
                        a0:32 = mem32[s_np + defs.AstNode.line]
                        addr.near @a1, m_missing_ret
                        invoke hsys.diag_err
                    end
                end
            end
            invoke close_scope
            t0 = 0
            mem64[state + defs.State.cur_fn_node] = t0

            s_cur:32 = mem32[s_np + defs.AstNode.next]
            goto .loop
        .ret:
        end
        ret
    end

// register_decl_sym(kind: arg0, name_ptr: arg1, name_len: arg2, line: arg3) -> sym_id: ret0
// Registers a top-level declaration in scope 0 or, when inside `namespace <name>`, onto cur_ns_sym.val.
register_decl_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_kind @ abi.s0, s_ptr @ abi.s1, s_len @ abi.s2, s_line @ abi.s3, s_ns @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(new_id: u64, new_ptr: u64), align 16
            s_kind := a0
            s_ptr := a1
            s_len := a2
            s_line := a3
            s_ns = mem64[state + defs.State.cur_ns_sym]
            if s_ns == 0 then
                a0 := s_ptr
                a1 := s_len
                a2 = 0
                invoke lookup_sym_in_scope
                if r0 ~= 0 then
                    a0 := s_line
                    addr.near @a1, m_dup_top
                    invoke hsys.diag_err
                end
                a0 := s_kind
                a1 = 0
                a2 := s_ptr
                a3 := s_len
                a4 := s_line
                invoke alloc_sym
                goto .ret
            end
            // Inside namespace: check duplicate member in cur_ns_sym
            a0 := s_ns
            a1 := s_ptr
            a2 := s_len
            invoke interop.lookup_mod_member
            if r0 ~= 0 then
                a0 := s_line
                addr.near @a1, m_dup_top
                invoke hsys.diag_err
            end
            a0 := s_kind
            movi @a1, SCOPE_CLOSED
            a2 := s_ptr
            a3 := s_len
            a4 := s_line
            invoke alloc_sym
            mem64[stack + frame.new_id] = r0
            if r0 ~= 0 then
                a0 := r0
                invoke sym_ptr
                mem64[stack + frame.new_ptr] = r0
                mem32[r0 + defs.Sym.slot] = s_ns:32
                a0 := s_ns
                invoke sym_ptr
                t0 = mem64[r0 + defs.Sym.val]
                t1 = mem64[stack + frame.new_ptr]
                mem32[t1 + defs.Sym.next_field] = t0:32
                t0 = mem64[stack + frame.new_id]
                mem64[r0 + defs.Sym.val] = t0
            end
            r0 = mem64[stack + frame.new_id]
        .ret:
        end
        ret
    end

// check_ns_collisions(ns_sym_id: arg0): rejects if any `<ns>__<member>` collides with a top-level symbol
check_ns_collisions:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ns @ abi.s0, s_cur @ abi.s1, s_mp @ abi.s2, s_buf @ abi.s3, s_nlen @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf: u8[256], nptr: u64), align 16
            invoke sym_ptr
            s_ns := r0
            t0 = mem64[s_ns + defs.Sym.name_ptr]
            mem64[stack + frame.nptr] = t0
            s_nlen = mem64[s_ns + defs.Sym.name_len]
            s_cur = mem64[s_ns + defs.Sym.val]
            addr_stack @s_buf, frame.buf
        .loop:
            if s_cur == 0 then
                goto .ret
            end
            a0 := s_cur
            invoke sym_ptr
            s_mp := r0
            t0 = mem64[s_mp + defs.Sym.name_len]
            t1 := s_nlen
            t1 += 2
            t1 += t0
            if t1 <u 250 then
                a0 := s_buf
                a1 = mem64[stack + frame.nptr]
                a2 := s_nlen
                invoke interop.copy_bytes
                t0 = '_'
                mem8[r0] = t0
                mem8[r0 + 1] = t0
                a0 := r0
                a0 += 2
                a1 = mem64[s_mp + defs.Sym.name_ptr]
                a2 = mem64[s_mp + defs.Sym.name_len]
                invoke interop.copy_bytes
                a1 := r0
                a0 := s_buf
                a1 -= s_buf
                a2 = 0
                invoke lookup_sym_in_scope
                if r0 ~= 0 then
                    a0:32 = mem32[s_mp + defs.Sym.node_id]
                    if a0 ~= 0 then
                        invoke parser.node_ptr
                        a0:32 = mem32[r0 + defs.AstNode.line]
                    end
                    addr.near @a1, m_ns_collision
                    invoke hsys.diag_err
                end
            end
            s_cur:32 = mem32[s_mp + defs.Sym.next_field]
            goto .loop
        .ret:
        end
        ret
    end

// check_type_exported(tid: arg0, line: arg1): rejects local non-exported struct/enum in exported signatures
check_type_exported:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0
        let s_tid @ abi.s0, s_line @ abi.s1, s_i @ abi.s2, s_cnt @ abi.s3, s_td @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_tid := a0
            s_line := a1
        .unwrap:
            if s_tid == 0 then
                goto .ret
            end
            a0 := s_tid
            invoke type_ptr
            s_td := r0
            t0:32 = mem32[s_td + defs.TypeDesc.kind]
            if t0 == defs.TY_PTR then
                s_tid:32 = mem32[s_td + defs.TypeDesc.elem]
                goto .unwrap
            elseif t0 == defs.TY_CONST_PTR then
                s_tid:32 = mem32[s_td + defs.TypeDesc.elem]
                goto .unwrap
            elseif t0 == defs.TY_ARRAY then
                s_tid:32 = mem32[s_td + defs.TypeDesc.elem]
                goto .unwrap
            elseif t0 == defs.TY_FN then
                s_cnt:32 = mem32[s_td + defs.TypeDesc.count]
                s_i = 0
                while s_i <u s_cnt do
                    a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                    a0:32 = mem32[a0 + s_i * 4]
                    a1 := s_line
                    invoke check_type_exported
                    s_i += 1
                end
                a0 = mem64[s_td + defs.TypeDesc.name_ptr]
                a0:32 = mem32[a0 + defs.FN_RET2]
                if a0 ~= 0 then
                    a1 := s_line
                    invoke check_type_exported
                end
                s_tid:32 = mem32[s_td + defs.TypeDesc.elem]
                goto .unwrap
            elseif t0 == defs.TY_STRUCT then
                goto .chk_owner
            elseif t0 == defs.TY_ENUM then
            .chk_owner:
                a0:32 = mem32[s_td + defs.TypeDesc.sym_id]
                if a0 ~= 0 then
                    invoke sym_ptr
                    s_i := r0
                    t0:32 = mem32[s_i + defs.Sym.slot]
                    if t0 ~= 0 then
                        a0 := t0
                        invoke sym_ptr
                        t0:32 = mem32[r0 + defs.Sym.kind]
                        if t0 == defs.SYMK_MODULE then
                            goto .ret
                        end
                    end
                    t0:32 = mem32[s_i + defs.Sym.flags]
                    t0 &= defs.SFLG_EXPORT
                    if t0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_priv_export_ty
                        invoke hsys.diag_err
                    end
                end
            end
        .ret:
        end
        ret
    end

// ---- Built-in Systems Intrinsics Lookup & Type Checking ----

// lookup_intrinsic(ptr: arg0, len: arg1) -> INTR_* (0 if not an intrinsic)
lookup_intrinsic:
	do
		let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
		let t0 @ abi.t0
		let s_ptr @ abi.s0, s_len @ abi.s1
		// Fast-path length filter (shortest is "dot"/"min"/"max" = 3, longest is "atomic_fetch_add_u64" = 20)
		if a1 <u 3 then
			r0 = 0
			ret
		end
		if a1 >u 20 then
			r0 = 0
			ret
		end
		frame save abi.lr, abi.s0, abi.s1, align 16
			s_ptr := a0
			s_len := a1
			t0 = mem8[s_ptr]
			match t0
			when 'a' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_load_acq_u32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_LOAD_ACQ_U32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_load_acq_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_LOAD_ACQ_U64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_store_rel_u32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_STORE_REL_U32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_store_rel_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_STORE_REL_U64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_cas_u32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_CAS_U32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_cas_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_CAS_U64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_fetch_add_u32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_FETCH_ADD_U32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_atomic_fetch_add_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ATOMIC_FETCH_ADD_U64
					goto .ret
				end
			when 'b' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_bswap16
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_BSWAP16
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_bswap32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_BSWAP32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_bswap64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_BSWAP64
					goto .ret
				end
			when 'c' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_cmpeq
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CMPEQ
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_clear_lowest_bit32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CLEAR_LOWEST_BIT32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_clear_lowest_bit64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CLEAR_LOWEST_BIT64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_clamp
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_VEC_CLAMP
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_clz32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CLZ32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_clz64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CLZ64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_ctz32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CTZ32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_ctz64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_CTZ64
					goto .ret
				end
			when 'd' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_dot
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_VEC_DOT
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_divmod_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_DIVMOD_U64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_divmod_i64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_DIVMOD_I64
					goto .ret
				end
			when 'f' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_fence_r
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_FENCE_R
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_fence_w
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_FENCE_W
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_fence_rw
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_FENCE_RW
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_fence_io
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_FENCE_IO
					goto .ret
				end
			when 'm' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_movemask
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MOVEMASK
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_min
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_VEC_MIN
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_max
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_VEC_MAX
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mul_wide_u64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MUL_WIDE_U64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mul_wide_i64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MUL_WIDE_I64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_read8
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_READ8
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_read16
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_READ16
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_read32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_READ32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_read64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_READ64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_write8
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_WRITE8
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_write16
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_WRITE16
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_write32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_WRITE32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_mmio_write64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_MMIO_WRITE64
					goto .ret
				end
			when 'p' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_popcnt32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_POPCNT32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_popcnt64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_POPCNT64
					goto .ret
				end
			when 'l' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_load16
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_LOAD_U8X16
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_load32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_LOAD_U8X32
					goto .ret
				end
			when 's' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_select
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_SELECT
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_store16
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_STORE_U8X16
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_store32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_STORE_U8X32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_shuffle
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_SHUFFLE
					goto .ret
				end
			when 't' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_tbl
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_TBL
					goto .ret
				end
			when 'r' then
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_rol32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ROL32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_rol64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ROL64
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_ror32
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ROR32
					goto .ret
				end
				a0 := s_ptr
				a1 := s_len
				addr.near @a2, i_ror64
				invoke hsys.streq_cstr
				if r0 ~= 0 then
					r0 = defs.INTR_ROR64
					goto .ret
				end
			end
			r0 = 0
		.ret:
		end
		ret
	end

contract check_select
    inputs abi.arg0, abi.arg1, abi.arg2, state
    outputs abi.ret0
    clobbers abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_net 0
end
align 4
check_select:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, tmp @ abi.t0, other @ abi.t1
        let item @ abi.s0, hint @ abi.s1, line @ abi.s2, left @ abi.s3, right @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lt: u64, rt: u64), align 16
            item = a0
            hint = a1
            line = a2
            tmp = mem32[item + defs.AstNode.c]
            if tmp ~= 3 then
                addr.near @a1, m_bad_argc
                goto .error
            end
            a0 = mem32[item + defs.AstNode.b]
            a1 = defs.TY_ID_BOOL
            invoke check_expr
            if r0 == defs.TY_ID_ERROR then
                goto .done
            elseif r0 ~= defs.TY_ID_BOOL then
                addr.near @a1, m_select_cond
                goto .error
            end
            a0 = mem32[item + defs.AstNode.b]
            invoke parser.node_ptr
            left = mem32[r0 + defs.AstNode.next]
            a0 = left
            invoke parser.node_ptr
            right = mem32[r0 + defs.AstNode.next]
            if hint == 0 then
                a0 = left
                invoke parser.node_ptr
                tmp = mem32[r0 + defs.AstNode.kind]
                if tmp == defs.NK_ENUM_DOT then
                    a0 = right
                    a1 = 0
                    invoke check_expr
                    hint = r0
                end
            end
            a0 = left
            a1 = hint
            invoke check_expr
            mem64[stack + frame.lt] = r0
            if r0 == defs.TY_ID_ERROR then
                goto .done
            end
            a0 = right
            a1 = hint
            tmp = mem64[stack + frame.lt]
            if tmp ~= defs.TY_ID_UNTYPED_INT then
                if tmp ~= defs.TY_ID_UNTYPED_FLOAT then
                    if tmp ~= defs.TY_ID_NIL then
                        a1 = tmp
                    end
                end
            end
            invoke check_expr
            mem64[stack + frame.rt] = r0
            if r0 == defs.TY_ID_ERROR then
                goto .done
            end
            tmp = mem64[stack + frame.lt]
            other = mem64[stack + frame.rt]
            if tmp == defs.TY_ID_UNTYPED_INT then
                if other == defs.TY_ID_UNTYPED_INT then
                    if hint ~= 0 then
                        a0 = hint
                        invoke unwrap_distinct
                        a0 := r0
                        invoke is_int_type
                        if r0 ~= 0 then
                            goto .int_hint
                        end
                    end
                    hint = defs.TY_ID_U64
                    .int_hint:
                    a0 = left
                    a1 = hint
                    invoke concretize_untyped
                    a0 = right
                    a1 = hint
                    invoke concretize_untyped
                    tmp = hint
                    other = hint
                elseif other == defs.TY_ID_UNTYPED_FLOAT then
                    goto .bad_type
                else
                    a0 = other
                    a1 = tmp
                    invoke types_compatible
                    if r0 == 0 then
                        goto .bad_type
                    end
                    other = mem64[stack + frame.rt]
                    a0 = left
                    a1 = other
                    invoke concretize_untyped
                    other = mem64[stack + frame.rt]
                    tmp = other
                end
            elseif tmp == defs.TY_ID_UNTYPED_FLOAT then
                if other == defs.TY_ID_UNTYPED_FLOAT then
                    if hint ~= 0 then
                        a0 = hint
                        invoke is_float_type
                        if r0 ~= 0 then
                            goto .float_hint
                        end
                    end
                    hint = defs.TY_ID_F64
                    .float_hint:
                    a0 = left
                    a1 = hint
                    invoke concretize_untyped
                    a0 = right
                    a1 = hint
                    invoke concretize_untyped
                    tmp = hint
                    other = hint
                elseif other == defs.TY_ID_UNTYPED_INT then
                    goto .bad_type
                else
                    a0 = other
                    a1 = tmp
                    invoke types_compatible
                    if r0 == 0 then
                        goto .bad_type
                    end
                    other = mem64[stack + frame.rt]
                    a0 = left
                    a1 = other
                    invoke concretize_untyped
                    other = mem64[stack + frame.rt]
                    tmp = other
                end
            elseif tmp == defs.TY_ID_NIL then
                a0 = other
                invoke is_ptr_type
                if r0 == 0 then
                    goto .bad_type
                end
                a0 = left
                invoke parser.node_ptr
                other = mem64[stack + frame.rt]
                mem32[r0 + defs.AstNode.type_id] = other:32
                tmp = other
            end
            if other == defs.TY_ID_UNTYPED_INT then
                a0 = tmp
                a1 = other
                invoke types_compatible
                if r0 == 0 then
                    goto .bad_type
                end
                tmp = mem64[stack + frame.lt]
                a0 = right
                a1 = tmp
                invoke concretize_untyped
                tmp = mem64[stack + frame.lt]
                other = tmp
            elseif other == defs.TY_ID_UNTYPED_FLOAT then
                a0 = tmp
                a1 = other
                invoke types_compatible
                if r0 == 0 then
                    goto .bad_type
                end
                tmp = mem64[stack + frame.lt]
                a0 = right
                a1 = tmp
                invoke concretize_untyped
                tmp = mem64[stack + frame.lt]
                other = tmp
            elseif other == defs.TY_ID_NIL then
                a0 = tmp
                invoke is_ptr_type
                if r0 == 0 then
                    goto .bad_type
                end
                a0 = right
                invoke parser.node_ptr
                tmp = mem64[stack + frame.lt]
                mem32[r0 + defs.AstNode.type_id] = tmp:32
                other = tmp
            end
            if tmp ~= other then
                goto .bad_type
            end
            left = tmp
            a0 = tmp
            invoke unwrap_distinct
            if r0 == 0 then
                goto .bad_type
            end
            a0 := r0
            invoke type_ptr
            other = mem32[r0 + defs.TypeDesc.kind]
            match other
                when defs.TY_FLOAT then
                    invoke mark_mod_uses_fp
                    r0 = left
                    goto .done
                when defs.TY_BOOL, defs.TY_UINT, defs.TY_INT, defs.TY_PTR, defs.TY_CONST_PTR, defs.TY_ENUM then
                    r0 = left
                    goto .done
            end
            .bad_type:
            addr.near @a1, m_select_type
            .error:
            a0 = line
            invoke hsys.diag_err
            r0 = defs.TY_ID_ERROR
            .done:
        end
        ret
    end

// check_intrinsic_call(call_np: arg0, intr_id: arg1, hint: arg2) -> ret_type_id: ret0
check_intrinsic_call:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_intr @ abi.s1, s_line @ abi.s2, s_ret @ abi.s3, s_arg @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(argc: u64, a0k: u64, a1t: u64, a2t: u64, aty: u64), align 16
            s_np := a0
            s_intr := a1
            s_line = mem32[s_np + defs.AstNode.line]
            if s_intr == defs.INTR_SELECT then
                a1 := a2
                a2 := s_line
                invoke check_select
                goto .ret
            end
            t0 = 0
            mem64[stack + frame.argc] = t0
            mem64[stack + frame.a0k] = t0
            mem64[stack + frame.a1t] = t0
            mem64[stack + frame.a2t] = t0
            s_ret = defs.TY_ID_VOID

            if s_intr >=u defs.INTR_LOAD_U8X16 then
                if s_intr <=u defs.INTR_STORE_U8X32 then
                    invoke mark_mod_uses_fp
                    s_ret = defs.TY_ID_U8X16
                    if s_intr == defs.INTR_LOAD_U8X32 then
                        s_ret = defs.TY_ID_U8X32
                    elseif s_intr == defs.INTR_STORE_U8X32 then
                        s_ret = defs.TY_ID_U8X32
                    end
                    t0 = 1
                    if s_intr >=u defs.INTR_STORE_U8X16 then
                        t0 = 2
                    end
                    t1 = mem32[s_np + defs.AstNode.c]
                    if t1 ~= t0 then
                        addr.near @a1, m_bad_argc
                        goto .memory_error
                    end
                    s_arg = mem32[s_np + defs.AstNode.b]
                    a0 := s_arg
                    a1 = 0
                    invoke check_expr
                    if r0 == 0 then
                        goto .bad_memory
                    end
                    a0 := r0
                    invoke type_ptr
                    t0 = mem32[r0 + defs.TypeDesc.elem]
                    if t0 ~= defs.TY_ID_U8 then
                        goto .bad_memory
                    end
                    t0 = mem32[r0 + defs.TypeDesc.kind]
                    if t0 ~= defs.TY_PTR then
                        if t0 ~= defs.TY_CONST_PTR then
                            goto .bad_memory
                        elseif s_intr >=u defs.INTR_STORE_U8X16 then
                            goto .bad_memory
                        end
                    end
                    if s_intr >=u defs.INTR_STORE_U8X16 then
                        a0 := s_arg
                        invoke parser.node_ptr
                        a0 = mem32[r0 + defs.AstNode.next]
                        a1 := s_ret
                        invoke check_expr
                        if r0 ~= s_ret then
                            .bad_memory:
                            addr.near @a1, m_ty_mismatch
                            .memory_error:
                            a0 := s_line
                            invoke hsys.diag_err
                            r0 = defs.TY_ID_ERROR
                            goto .ret
                        end
                        mem64[s_np + defs.AstNode.val] = s_ret
                        r0 = defs.TY_ID_VOID
                        goto .ret
                    end
                    t0 = defs.NK_UNARY
                    mem32[s_np + defs.AstNode.kind] = t0:32
                    t0 = defs.OP_DEREF
                    mem32[s_np + defs.AstNode.op] = t0:32
                    mem32[s_np + defs.AstNode.a] = s_arg:32
                    t0 = 0
                    mem32[s_np + defs.AstNode.b] = t0:32
                    mem32[s_np + defs.AstNode.c] = t0:32
                    r0 := s_ret
                    goto .ret
                end
            end
            if s_intr == defs.INTR_CMPEQ then
                goto .byte_call
            elseif s_intr >=u defs.INTR_SHUFFLE then
                if s_intr <=u defs.INTR_MOVEMASK then
                    .byte_call:
                    invoke mark_mod_uses_fp
                    invoke mark_mod_uses_fp
                    if s_intr == defs.INTR_MOVEMASK then
                        t1 = 1
                    else
                        t1 = 2
                    end
                    mem64[stack + frame.argc] = t1
                    t0:32 = mem32[s_np + defs.AstNode.c]
                    if t0 ~= t1 then
                        a0 := s_line
                        addr.near @a1, m_bad_argc
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    s_arg:32 = mem32[s_np + defs.AstNode.b]
                    a0 := s_arg
                    a1 = 0
                    invoke check_expr
                    mem64[stack + frame.aty] = r0
                    if r0 == defs.TY_ID_U8X16 then
                        t0 = defs.TY_ID_U8X16
                    elseif r0 == defs.TY_ID_U8X32 then
                        t0 = defs.TY_ID_U8X32
                    else
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    if s_intr == defs.INTR_MOVEMASK then
                        s_ret = defs.TY_ID_U32
                    else
                        s_ret = mem64[stack + frame.aty]
                        a0 := s_arg
                        invoke parser.node_ptr
                        s_arg:32 = mem32[r0 + defs.AstNode.next]
                        a0 := s_arg
                        a1 = mem64[stack + frame.aty]
                        invoke check_expr
                        t0 = mem64[stack + frame.aty]
                        if r0 ~= t0 then
                            a0 := s_line
                            addr.near @a1, m_ty_mismatch
                            invoke hsys.diag_err
                            r0 = 0
                            goto .ret
                        end
                    end
                    r0 := s_ret
                    goto .ret
                end
            end

            // Vector builtins: dot(a, b), min(a, b), max(a, b), clamp(v, lo, hi)
            if s_intr >=u defs.INTR_VEC_DOT then
                if s_intr <=u defs.INTR_VEC_CLAMP then
                    invoke mark_mod_uses_fp
                    if s_intr == defs.INTR_VEC_CLAMP then
                        t1 = 3
                    else
                        t1 = 2
                    end
                    mem64[stack + frame.argc] = t1
                    t0:32 = mem32[s_np + defs.AstNode.c]
                    if t0 ~= t1 then
                        a0 := s_line
                        addr.near @a1, m_bad_argc
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    // Arg 0: must be TY_VEC
                    s_arg:32 = mem32[s_np + defs.AstNode.b]
                    a0 := s_arg
                    a1 = 0
                    invoke check_expr
                    mem64[stack + frame.aty] = r0
                    if r0 == 0 then
                        r0 = 0
                        goto .ret
                    end
                    a0 := r0
                    invoke is_vec_type
                    if r0 == 0 then
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    a0 = mem64[stack + frame.aty]
                    invoke type_ptr
                    t0:32 = mem32[r0 + defs.TypeDesc.elem]
                    mem64[stack + frame.a1t] = t0           // elem_tid
                    t1 = mem64[stack + frame.aty]
                    if t1 >=u defs.TY_ID_U8X16 then
                        if t1 ~= defs.TY_ID_U8X32 then
                            if t1 ~= defs.TY_ID_I64X2 then
                                match s_intr
                                    when defs.INTR_VEC_MIN, defs.INTR_VEC_MAX goto .vec_minmax
                                end
                            end
                        end
                        a0 := s_line
                        addr.near @a1, m_bad_binary
                        invoke hsys.diag_err
                        r0 = 0
                        goto .ret
                    end
                    .vec_minmax:
                    if s_intr == defs.INTR_VEC_DOT then
                        s_ret := t0
                    else
                        s_ret = mem64[stack + frame.aty]
                    end

                    // Arg 1: for dot/min/max must be exact V; for clamp may be V or scalar elem
                    a0 := s_arg
                    invoke parser.node_ptr
                    s_arg:32 = mem32[r0 + defs.AstNode.next]
                    a0 := s_arg
                    if s_intr == defs.INTR_VEC_CLAMP then
                        a1 = mem64[stack + frame.a1t]
                    else
                        a1 = mem64[stack + frame.aty]
                    end
                    invoke check_expr
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.aty]
                        if r0 ~= t0 then
                            if s_intr == defs.INTR_VEC_CLAMP then
                                t1 = mem64[stack + frame.a1t]
                                if r0 == defs.TY_ID_UNTYPED_INT then
                                    if t1 == defs.TY_ID_I32 then
                                        goto .vec_c1_fix
                                    elseif t1 == defs.TY_ID_U32 then
                                    .vec_c1_fix:
                                        a0 := s_arg
                                        a1 = mem64[stack + frame.a1t]
                                        invoke concretize_untyped
                                        goto .vec_c1_ok
                                    end
                                elseif r0 == defs.TY_ID_UNTYPED_FLOAT then
                                    if t1 == defs.TY_ID_F32 then
                                        goto .vec_c1_fix
                                    end
                                end
                                if r0 ~= t1 then
                                    a0 := s_line
                                    addr.near @a1, m_ty_mismatch
                                    invoke hsys.diag_err
                                end
                            .vec_c1_ok:
                            else
                                a0 := s_line
                                addr.near @a1, m_ty_mismatch
                                invoke hsys.diag_err
                            end
                        end
                    end

                    // Arg 2 (clamp only): V or scalar elem
                    if s_intr == defs.INTR_VEC_CLAMP then
                        a0 := s_arg
                        invoke parser.node_ptr
                        s_arg:32 = mem32[r0 + defs.AstNode.next]
                        a0 := s_arg
                        a1 = mem64[stack + frame.a1t]
                        invoke check_expr
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.aty]
                            if r0 ~= t0 then
                                t1 = mem64[stack + frame.a1t]
                                if r0 == defs.TY_ID_UNTYPED_INT then
                                    if t1 == defs.TY_ID_I32 then
                                        goto .vec_c2_fix
                                    elseif t1 == defs.TY_ID_U32 then
                                    .vec_c2_fix:
                                        a0 := s_arg
                                        a1 = mem64[stack + frame.a1t]
                                        invoke concretize_untyped
                                        goto .vec_c2_ok
                                    end
                                elseif r0 == defs.TY_ID_UNTYPED_FLOAT then
                                    if t1 == defs.TY_ID_F32 then
                                        goto .vec_c2_fix
                                    end
                                end
                                if r0 ~= t1 then
                                    a0 := s_line
                                    addr.near @a1, m_ty_mismatch
                                    invoke hsys.diag_err
                                end
                            .vec_c2_ok:
                            end
                        end
                    end

                    r0 := s_ret
                    goto .ret
                end
            end

            match s_intr
            when defs.INTR_CLEAR_LOWEST_BIT32 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_CLEAR_LOWEST_BIT64 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_BSWAP16 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U16
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U16
            when defs.INTR_BSWAP32, defs.INTR_CLZ32, defs.INTR_CTZ32 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_BSWAP64, defs.INTR_CLZ64, defs.INTR_CTZ64 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_POPCNT32 then
                invoke mark_mod_uses_fp
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_POPCNT64 then
                invoke mark_mod_uses_fp
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_ROL32, defs.INTR_ROR32 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a0k] = t0
                t0 = 200
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_ROL64, defs.INTR_ROR64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a0k] = t0
                t0 = 201
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_MUL_WIDE_U64, defs.INTR_DIVMOD_U64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a0k] = t0
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_MUL_WIDE_I64, defs.INTR_DIVMOD_I64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = defs.TY_ID_I64
                mem64[stack + frame.a0k] = t0
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_I64
            when defs.INTR_MMIO_READ8 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 100
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U8
            when defs.INTR_MMIO_READ16 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 100
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U16
            when defs.INTR_MMIO_READ32 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 100
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_MMIO_READ64 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 100
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_MMIO_WRITE8 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 101
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U8
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_MMIO_WRITE16 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 101
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U16
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_MMIO_WRITE32 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 101
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_MMIO_WRITE64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 101
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_FENCE_R, defs.INTR_FENCE_W, defs.INTR_FENCE_RW, defs.INTR_FENCE_IO then
                s_ret = defs.TY_ID_VOID
            when defs.INTR_ATOMIC_LOAD_ACQ_U32 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 102
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_ATOMIC_LOAD_ACQ_U64 then
                t0 = 1
                mem64[stack + frame.argc] = t0
                t0 = 103
                mem64[stack + frame.a0k] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_ATOMIC_STORE_REL_U32 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 104
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_ATOMIC_STORE_REL_U64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 105
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_VOID
            when defs.INTR_ATOMIC_CAS_U32 then
                t0 = 3
                mem64[stack + frame.argc] = t0
                t0 = 104
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a1t] = t0
                mem64[stack + frame.a2t] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_ATOMIC_CAS_U64 then
                t0 = 3
                mem64[stack + frame.argc] = t0
                t0 = 105
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a1t] = t0
                mem64[stack + frame.a2t] = t0
                s_ret = defs.TY_ID_U64
            when defs.INTR_ATOMIC_FETCH_ADD_U32 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 104
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U32
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_U32
            when defs.INTR_ATOMIC_FETCH_ADD_U64 then
                t0 = 2
                mem64[stack + frame.argc] = t0
                t0 = 105
                mem64[stack + frame.a0k] = t0
                t0 = defs.TY_ID_U64
                mem64[stack + frame.a1t] = t0
                s_ret = defs.TY_ID_U64
            end

            // Check arity
            t0:32 = mem32[s_np + defs.AstNode.c]
            t1 = mem64[stack + frame.argc]
            if t0 ~= t1 then
                a0 := s_line
                addr.near @a1, m_bad_argc
                invoke hsys.diag_err
                r0 := s_ret
                goto .ret
            end

            s_arg:32 = mem32[s_np + defs.AstNode.b]
            if t1 == 0 then
                r0 := s_ret
                goto .ret
            end

            // Arg 0
            t0 = mem64[stack + frame.a0k]
            if t0 <u 100 then
                a0 := s_arg
                a1 := t0
                invoke check_expr
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.a0k]
                    if r0 ~= t0 then
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    end
                end
            else
                a0 := s_arg
                if t0 == 100 then
                    a1 = defs.TY_ID_USIZE
                elseif t0 == 101 then
                    a1 = defs.TY_ID_USIZE
                else
                    a1 = 0
                end
                invoke check_expr
                mem64[stack + frame.aty] = r0
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.a0k]
                    if t0 == 100 then
                        // Any pointer or usize
                        if r0 ~= defs.TY_ID_USIZE then
                            a0 := r0
                            invoke is_ptr_type
                            if r0 == 0 then
                                a0 := s_line
                                addr.near @a1, m_ty_mismatch
                                invoke hsys.diag_err
                            end
                        end
                    elseif t0 == 101 then
                        // Mutable pointer or usize
                        if r0 ~= defs.TY_ID_USIZE then
                            a0 := r0
                            invoke type_ptr
                            t1:32 = mem32[r0 + defs.TypeDesc.kind]
                            if t1 ~= defs.TY_PTR then
                                a0 := s_line
                                addr.near @a1, m_ty_mismatch
                                invoke hsys.diag_err
                            end
                        end
                    else
                        // Atomic pointer checks: 102=*const/*u32, 103=*const/*u64, 104=*u32, 105=*u64
                        a0 := r0
                        invoke type_ptr
                        t1:32 = mem32[r0 + defs.TypeDesc.kind]
                        t0 = mem64[stack + frame.a0k]
                        if t0 == 102 then
                            if t1 ~= defs.TY_PTR then
                                if t1 ~= defs.TY_CONST_PTR then
                                    goto .bad_a0
                                end
                            end
                            t1:32 = mem32[r0 + defs.TypeDesc.elem]
                            if t1 ~= defs.TY_ID_U32 then
                                goto .bad_a0
                            end
                        elseif t0 == 103 then
                            if t1 ~= defs.TY_PTR then
                                if t1 ~= defs.TY_CONST_PTR then
                                    goto .bad_a0
                                end
                            end
                            t1:32 = mem32[r0 + defs.TypeDesc.elem]
                            if t1 ~= defs.TY_ID_U64 then
                                goto .bad_a0
                            end
                        elseif t0 == 104 then
                            if t1 ~= defs.TY_PTR then
                                goto .bad_a0
                            end
                            t1:32 = mem32[r0 + defs.TypeDesc.elem]
                            if t1 ~= defs.TY_ID_U32 then
                                goto .bad_a0
                            end
                        else
                            if t1 ~= defs.TY_PTR then
                                goto .bad_a0
                            end
                            t1:32 = mem32[r0 + defs.TypeDesc.elem]
                            if t1 ~= defs.TY_ID_U64 then
                                goto .bad_a0
                            end
                        end
                        goto .a0_ok
                    .bad_a0:
                        a0 := s_line
                        addr.near @a1, m_ty_mismatch
                        invoke hsys.diag_err
                    .a0_ok:
                    end
                end
            end

            // Arg 1 (if argc >= 2)
            t1 = mem64[stack + frame.argc]
            if t1 <u 2 then
                r0 := s_ret
                goto .ret
            end
            a0 := s_arg
            invoke parser.node_ptr
            s_arg:32 = mem32[r0 + defs.AstNode.next]
            t0 = mem64[stack + frame.a1t]
            if t0 >=u 200 then
                // Compile-time constant rotate count: 200 -> 0..31, 201 -> 0..63
                a0 := s_arg
                invoke eval_const_expr
                if r1 == 0 then
                    a0 := s_line
                    addr.near @a1, m_not_const
                    invoke hsys.diag_err
                else
                    t0 = mem64[stack + frame.a1t]
                    if t0 == 200 then
                        t1 = 32
                    else
                        t1 = 64
                    end
                    if r0 >=u t1 then
                        a0 := s_line
                        addr.near @a1, m_rot_range
                        invoke hsys.diag_err
                    else
                        mem64[s_np + defs.AstNode.val] = r0
                    end
                end
                r0 := s_ret
                goto .ret
            end
            a0 := s_arg
            a1 = mem64[stack + frame.a1t]
            invoke check_expr
            if r0 ~= 0 then
                t0 = mem64[stack + frame.a1t]
                if r0 ~= t0 then
                    a0 := s_line
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
            end

            // Arg 2 (if argc >= 3)
            t1 = mem64[stack + frame.argc]
            if t1 <u 3 then
                r0 := s_ret
                goto .ret
            end
            a0 := s_arg
            invoke parser.node_ptr
            s_arg:32 = mem32[r0 + defs.AstNode.next]
            a0 := s_arg
            a1 = mem64[stack + frame.a2t]
            invoke check_expr
            if r0 ~= 0 then
                t0 = mem64[stack + frame.a2t]
                if r0 ~= t0 then
                    a0 := s_line
                    addr.near @a1, m_ty_mismatch
                    invoke hsys.diag_err
                end
            end

            r0 := s_ret
        .ret:
        end
        ret
    end

// check_vec_ctor(call_np: arg0, vec_tid: arg1, line: arg2) -> vec_tid: ret0
// Supports splat V(s), identity V(v), component V(x,y,..), and flattening V(rgb, 1.0) / V(a.xy, b.zw).
check_vec_ctor:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_np @ abi.s0, s_vtid @ abi.s1, s_line @ abi.s2, s_arg @ abi.s3, s_lanes @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(elem: u64, want: u64, argc: u64, aty: u64), align 16
            s_np := a0
            s_vtid := a1
            s_line := a2
            invoke mark_mod_uses_fp

            a0 := s_vtid
            invoke type_ptr
            t0:32 = mem32[r0 + defs.TypeDesc.elem]
            mem64[stack + frame.elem] = t0
            t0:32 = mem32[r0 + defs.TypeDesc.count]
            mem64[stack + frame.want] = t0

            t0:32 = mem32[s_np + defs.AstNode.c]
            mem64[stack + frame.argc] = t0
            if t0 == 0 then
                a0 := s_line
                addr.near @a1, m_bad_argc
                invoke hsys.diag_err
                r0 := s_vtid
                goto .ret
            end

            s_arg:32 = mem32[s_np + defs.AstNode.b]
            if t0 == 1 then
                // Single-arg: splat scalar (elem) OR identity vector (s_vtid)
                a0 := s_arg
                a1 = mem64[stack + frame.elem]
                invoke check_expr
                mem64[stack + frame.aty] = r0
                if r0 ~= 0 then
                    if r0 ~= s_vtid then
                        t1 = mem64[stack + frame.elem]
                        if r0 == defs.TY_ID_UNTYPED_INT then
                            if t1 == defs.TY_ID_I16 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_U16 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_I64 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_U8 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_I32 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_U32 then
                            .ctor1_fix:
                                a0 := s_arg
                                a1 = mem64[stack + frame.elem]
                                invoke concretize_untyped
                                goto .ctor1_ok
                            end
                        elseif r0 == defs.TY_ID_UNTYPED_FLOAT then
                            if t1 == defs.TY_ID_F64 then
                                goto .ctor1_fix
                            elseif t1 == defs.TY_ID_F32 then
                                goto .ctor1_fix
                            end
                        end
                        if r0 ~= t1 then
                            a0 := s_line
                            addr.near @a1, m_bad_vec_ctor
                            invoke hsys.diag_err
                        end
                    .ctor1_ok:
                    end
                end
                r0 := s_vtid
                goto .ret
            end

            match s_vtid
                when defs.TY_ID_I16X8, defs.TY_ID_U16X8 then
                    a0 := s_line
                    addr.near @a1, m_bad_vec_ctor
                    invoke hsys.diag_err
                    r0 := s_vtid
                    goto .ret
            end
            // Multi-arg: component / flattening constructor; total lanes must equal want
            s_lanes = 0
            while s_arg ~= 0 do
                a0 := s_arg
                a1 = mem64[stack + frame.elem]
                invoke check_expr
                mem64[stack + frame.aty] = r0
                if r0 ~= defs.TY_ID_ERROR then
                    a0 := r0
                    invoke is_vec_type
                    if r0 ~= 0 then
                        a0 = mem64[stack + frame.aty]
                        invoke type_ptr
                        t0:32 = mem32[r0 + defs.TypeDesc.elem]
                        t1 = mem64[stack + frame.elem]
                        if t0 ~= t1 then
                            a0 := s_line
                            addr.near @a1, m_bad_vec_ctor
                            invoke hsys.diag_err
                            a0 = mem64[stack + frame.aty]
                            invoke type_ptr
                        end
                        t0:32 = mem32[r0 + defs.TypeDesc.count]
                        s_lanes += t0
                    else
                        r0 = mem64[stack + frame.aty]
                        t1 = mem64[stack + frame.elem]
                        if r0 == defs.TY_ID_UNTYPED_INT then
                            if t1 == defs.TY_ID_I64 then
                                goto .ctor_fix
                            elseif t1 == defs.TY_ID_U8 then
                                goto .ctor_fix
                            elseif t1 == defs.TY_ID_I32 then
                                goto .ctor_fix
                            elseif t1 == defs.TY_ID_U32 then
                            .ctor_fix:
                                a0 := s_arg
                                a1 = mem64[stack + frame.elem]
                                invoke concretize_untyped
                                goto .ctor_sc_ok
                            end
                        elseif r0 == defs.TY_ID_UNTYPED_FLOAT then
                            if t1 == defs.TY_ID_F64 then
                                goto .ctor_fix
                            elseif t1 == defs.TY_ID_F32 then
                                goto .ctor_fix
                            end
                        end
                        if r0 ~= t1 then
                            a0 := s_line
                            addr.near @a1, m_bad_vec_ctor
                            invoke hsys.diag_err
                        end
                    .ctor_sc_ok:
                        s_lanes += 1
                    end
                end
                a0 := s_arg
                invoke parser.node_ptr
                s_arg:32 = mem32[r0 + defs.AstNode.next]
            end
            t0 = mem64[stack + frame.want]
            if s_lanes ~= t0 then
                a0 := s_line
                addr.near @a1, m_bad_vec_ctor
                invoke hsys.diag_err
            end
            r0 := s_vtid
        .ret:
        end
        ret
    end

// ---- Exported Entry Point: check(root_node: arg0) -> ok: ret0 ----

check:
    do
        let a0 @ abi.arg0, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_head @ abi.s0
        frame save abi.lr, abi.s0, align 16
            if a0 == 0 then
                r0 = 0
                goto .ret
            end
            invoke parser.node_ptr
            s_head:32 = mem32[r0 + defs.AstNode.a]
            // An adopted interface cache already initialized and extended the type table.
            t0 = mem64[state + defs.State.iface_adopted]
            if t0 == 0 then
                invoke init_types
            end

            a0 := s_head
            invoke collect_types
            a0 := s_head
            invoke resolve_imports
            a0 := s_head
            invoke collect_decls
            a0 := s_head
            invoke layout_structs
            a0 := s_head
            invoke check_bodies

            t0 = mem64[state + defs.State.err_cnt]
            if t0 == 0 then
                r0 = 1
            else
                r0 = 0
            end
        .ret:
        end
        ret
    end

include once "sema_reexp.asm"
