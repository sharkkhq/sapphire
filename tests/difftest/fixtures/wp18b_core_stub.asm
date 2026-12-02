// Contracted portable stubs for core.* dependencies used by src/a64_enc.asm and src/expr.asm

contract resolve_sym
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end
contract symbol_needs_reloc
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, flags
    stack_max 0
    stack_net 0
end
contract emit_obj_reloc
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 0
    stack_net 0
end

align 4
// resolve_sym(arg0=Expr*) -> ret0=lo, arg1=hi, arg2=flags, arg3=ok
// Returns a deterministic target address (0x401080) with ST_EV_RSYM = -1
resolve_sym:
    do portable
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        let t0 @ abi.t0
        assert_distinct r_lo, r_hi
        assert_distinct r_lo, r_fl
        assert_distinct r_lo, r_ok
        assert_distinct r_hi, r_fl
        assert_distinct r_hi, r_ok
        assert_distinct r_fl, r_ok
        t0 = -1
        mem64[state + kyogre.ST_EV_RSYM] = t0
        movi @r_lo, 0x401080
        r_hi = 0
        r_fl = 1
        r_ok = 1
        ret
    end

align 4
// symbol_needs_reloc(arg0=sym_idx, arg1=is_pc_rel) -> ret0=0
symbol_needs_reloc:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

align 4
// emit_obj_reloc(arg0=off, arg1=rtype, arg2=sym, arg3=addend)
emit_obj_reloc:
    do portable
        ret
    end
