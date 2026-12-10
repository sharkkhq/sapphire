// Portable mock core.resolve_sym for WP3 differential testing & strict contract verification

contract resolve_sym
    inputs    abi.arg0, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

align 4
// resolve_sym(arg0=Expr*) -> ret0=lo, arg1=hi, arg2=flags, arg3=ok
resolve_sym:
    do
        let ex @ abi.arg0
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        let k @ abi.arg4, p @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1

        assert_distinct r_lo, r_hi
        assert_distinct r_lo, r_fl
        assert_distinct r_lo, r_ok
        assert_distinct r_hi, r_fl
        assert_distinct r_hi, r_ok
        assert_distinct r_fl, r_ok

        k = mem64[ex + sapphire.EX_KIND]
        if k == sapphire.EXPR_PRIV_SYM then
            t0 = mem64[ex + sapphire.EX_LO]
            t1 = 100
            t0 *= t1
            r_lo = t0
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if k == sapphire.EXPR_LOCAL then
            t0 = 10
            mem64[state + sapphire.ST_EV_RSYM] = t0
            t0 = 0
            mem64[state + sapphire.ST_EV_RREG] = t0
            mem64[state + sapphire.ST_EV_RADD] = t0
            mem64[state + sapphire.ST_EV_ROP]  = t0
            r_lo = 0x1000
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if k == sapphire.EXPR_QUAL then
            t0 = 20
            mem64[state + sapphire.ST_EV_RSYM] = t0
            t0 = 1
            mem64[state + sapphire.ST_EV_RREG] = t0
            t0 = 0
            mem64[state + sapphire.ST_EV_RADD] = t0
            mem64[state + sapphire.ST_EV_ROP]  = t0
            r_lo = 0x2000
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        // EXPR_SYM: dispatch on first char of EX_B
        p = mem64[ex + sapphire.EX_B]
        t0 = mem8[p]
        if t0 == 'a' then
            t1 = 1
            mem64[state + sapphire.ST_EV_RSYM] = t1
            t1 = 0
            mem64[state + sapphire.ST_EV_RREG] = t1
            mem64[state + sapphire.ST_EV_RADD] = t1
            mem64[state + sapphire.ST_EV_ROP]  = t1
            r_lo = 0x1000
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if t0 == 'b' then
            t1 = 2
            mem64[state + sapphire.ST_EV_RSYM] = t1
            t1 = 0
            mem64[state + sapphire.ST_EV_RREG] = t1
            mem64[state + sapphire.ST_EV_RADD] = t1
            mem64[state + sapphire.ST_EV_ROP]  = t1
            r_lo = 0x1040
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if t0 == 'c' then
            t1 = 3
            mem64[state + sapphire.ST_EV_RSYM] = t1
            t1 = 1
            mem64[state + sapphire.ST_EV_RREG] = t1
            t1 = 0
            mem64[state + sapphire.ST_EV_RADD] = t1
            mem64[state + sapphire.ST_EV_ROP]  = t1
            r_lo = 0x2000
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if t0 == 'e' then
            t1 = 4
            mem64[state + sapphire.ST_EV_RSYM] = t1
            t1 = -1
            mem64[state + sapphire.ST_EV_RREG] = t1
            t1 = 0
            mem64[state + sapphire.ST_EV_RADD] = t1
            mem64[state + sapphire.ST_EV_ROP]  = t1
            r_lo = 0
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
            r_ok = 1
            ret
        end
        if t0 == 'u' then
            r_lo = 0
            r_hi = 0
            r_fl = sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
            r_ok = 1
            ret
        end
        if t0 == 'k' then
            r_lo = 42
            r_hi = 0
            r_fl = 0
            r_ok = 1
            ret
        end
        if t0 == 'n' then
            r_lo = -5
            r_hi = -1
            r_fl = 0
            r_ok = 1
            ret
        end
        if t0 == 'x' then
            r_lo = 0
            r_hi = 0
            r_fl = 0
            r_ok = 0
            ret
        end
        r_lo = 7
        r_hi = 0
        r_fl = 0
        r_ok = 1
        ret
    end
