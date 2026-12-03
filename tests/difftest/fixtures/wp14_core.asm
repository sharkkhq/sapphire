// Minimal portable core stub for WP14 difftest & standalone contract verification

contract eval_layout_int
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract is_reserved
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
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
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

eval_layout_int:
    do portable
        let ex @ abi.arg0, r0 @ abi.ret0, hi @ abi.arg1, ok @ abi.arg2, k @ abi.t0
        assert_distinct r0, hi, ok
        if ex == 0 then
            r0 = 0
            hi = 0
            ok = 0
            ret
        end
        k = mem64[ex + kyogre.EX_KIND]
        if k == kyogre.EXPR_INT then
            hi = mem64[ex + kyogre.EX_HI]
            r0 = mem64[ex + kyogre.EX_LO]
            ok = 1
            ret
        end
        if k == kyogre.EXPR_UNARY then
            let sub @ abi.t1
            sub = mem64[ex + kyogre.EX_A]
            if sub ~= 0 then
                k = mem64[sub + kyogre.EX_KIND]
                if k == kyogre.EXPR_INT then
                    k = mem64[ex + kyogre.EX_OP]
                    hi = mem64[sub + kyogre.EX_HI]
                    r0 = mem64[sub + kyogre.EX_LO]
                    if k == kyogre.TOK_MINUS then
                        r0 = -r0
                        if r0 == 0 then
                            hi = -hi
                        else
                            hi = ~hi
                        end
                    end
                    ok = 1
                    ret
                end
            end
        end
        r0 = 0
        hi = 0
        ok = 0
        ret
    end

reg_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.t0, res @ abi.ret0
        base = mem64[state + kyogre.ST_REG_ARR]
        idx <<= 7
        idx += base
        if_abi sysv_x64
            mov @res, @idx
        elseif_abi aapcs64
        end
        ret
    end

is_reserved:
    do portable
        let s @ abi.arg0, r0 @ abi.ret0
        let a1 @ abi.arg1
        frame save abi.lr, align 16
            addr.near @a1, .s_mov
            invoke sys.strcaseeq
        end
        ret
    end
.s_mov: byte "mov", 0

find_mod_in_scope:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

mark_org_blocked:
    do portable
        let t0 @ abi.t0
        t0 = 1
        mem64[state + kyogre.ST_ORG_BLOCKED] = t0
        ret
    end

add_stmt:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        t0 = mem64[state + kyogre.ST_STMT_LEN]
        t1 = t0
        t1 += 1
        mem64[state + kyogre.ST_STMT_LEN] = t1
        r0 = mem64[state + kyogre.ST_STMT_ARR]
        t0 <<= 7
        r0 += t0
        mem64[r0 + kyogre.SN_KIND] = a0
        mem64[r0 + kyogre.SN_FILE] = a1
        mem64[r0 + kyogre.SN_LINE] = a2
        mem64[r0 + kyogre.SN_MOD] = a3
        mem64[r0 + kyogre.SN_SCOPE] = a4
        mem64[r0 + kyogre.SN_BITS] = a5
        ret
    end

sym_ptr:
    do portable
        let idx @ abi.arg0, base @ abi.t0, res @ abi.ret0
        base = mem64[state + kyogre.ST_SYM_ARR]
        res = kyogre.SM_SIZE
        res *= idx
        res += base
        ret
    end

resolve_sym:
    do portable
        let r0 @ abi.ret0, hi @ abi.arg1, fl @ abi.arg2, ok @ abi.arg3
        assert_distinct r0, hi, fl, ok
        r0 = 0
        hi = 0
        fl = 0
        ok = 0
        ret
    end
