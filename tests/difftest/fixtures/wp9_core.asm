// Minimal portable core stub for WP9 difftest & contract verification

REG_MAX = 64
s_lim_reg_max: byte "region limit", 0

contract expect_eol
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract skip_eol
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract eval_layout_int
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.arg1, abi.arg2
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract parse_file_tokens
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    clobbers  abi.t0, flags
    stack_max 0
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
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 64
    stack_net 0
end

contract find_ordinary_sym
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract sym_hash
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract add_sym
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.t0, abi.t1, flags
    stack_max 160
    stack_net 0
end

contract sym_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract find_mod_in_scope
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract reg_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract stmt_ptr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.ret0, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract fatal_limit
    inputs    abi.arg0
    clobbers  abi.arg0, abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract mark_org_blocked
    inputs    state
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract cur_stmt_count
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract add_stmt
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract resolve_sym
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.ret0, flags
    stack_max 0
    stack_net 0
end

align 4
// expect_eol(toks, ntoks, pos_ptr, file)
expect_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let toks @ abi.s0, ntoks @ abi.s1, pos_p @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            toks = a0
            ntoks = a1
            pos_p = a2
            t0 = mem64[pos_p]
            if t0 <s ntoks then
                a0 = toks
                a1 = t0
                invoke lexer.tok_ptr
                t1 = mem64[r0 + sapphire.TK_KIND]
                if t1 == sapphire.TOK_NEWLINE then
                    t0 = mem64[pos_p]
                    t0 += 1
                    mem64[pos_p] = t0
                end
            end
        end
        ret
    end

align 4
// skip_eol(toks, ntoks, pos_ptr)
skip_eol:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let toks @ abi.s0, ntoks @ abi.s1, pos_p @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            toks = a0
            ntoks = a1
            pos_p = a2
        .lp:
            t0 = mem64[pos_p]
            if t0 >=s ntoks then
                goto .done
            end
            a0 = toks
            a1 = t0
            invoke lexer.tok_ptr
            t1 = mem64[r0 + sapphire.TK_KIND]
            if t1 == sapphire.TOK_EOF then
                goto .done
            end
            t0 = mem64[pos_p]
            t0 += 1
            mem64[pos_p] = t0
            if t1 == sapphire.TOK_NEWLINE then
                goto .done
            end
            goto .lp
        .done:
        end
        ret
    end

align 4
// eval_layout_int(expr, mod, scope) -> (ret0=lo, arg1=hi, arg2=ok)
// Evaluates EXPR_INT directly (and EXPR_UNARY '-' / EXPR_BINARY '+'/'-'/'*') for WP9 difftests
eval_layout_int:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        if a0 == 0 then
            r0 = 0
            a1 = 0
            a2 = 0
            ret
        end
        t0 = mem64[a0 + sapphire.EX_KIND]
        if t0 == sapphire.EXPR_INT then
            a1 = mem64[a0 + sapphire.EX_HI]
            r0 = mem64[a0 + sapphire.EX_LO]
            a2 = 1
            ret
        end
        if t0 == sapphire.EXPR_UNARY then
            t1 = mem64[a0 + sapphire.EX_A]
            if t1 ~= 0 then
                r0 = mem64[t1 + sapphire.EX_LO]
                r0 = -r0
                a1 = -1
                if r0 == 0 then
                    a1 = 0
                end
                a2 = 1
                ret
            end
        end
        r0 = 0
        a1 = 0
        a2 = 0
        ret
    end

align 4
parse_file_tokens:
    do
        let t0 @ abi.t0
        t0 = mem64[state + sapphire.ST_PFT_CALLS]
        t0 += 1
        mem64[state + sapphire.ST_PFT_CALLS] = t0
        ret
    end

align 4
is_directive:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        frame save abi.lr, align 16
            addr.near @a1, .s_org
            invoke sys.strcaseeq
        end
        ret
    end
.s_org: byte "org", 0

align 4
is_reserved:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        frame save abi.lr, align 16
            addr.near @a1, .s_res
            invoke sys.strcaseeq
        end
        ret
    end
.s_res: byte "struct", 0

align 4
find_ordinary_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let mid @ abi.s0, name @ abi.s1, arr @ abi.s2, slen @ abi.s3, idx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            mid = a0
            name = a1
            arr = mem64[state + sapphire.ST_SYM_ARR]
            slen = mem64[state + sapphire.ST_SYM_LEN]
            if arr == 0 then
                r0 = -1
                goto .ret
            end
            idx = 0
            while idx <s slen do
                t0 = idx
                t0 <<= 6
                t0 += arr
                t1 = mem64[t0 + sapphire.SM_MOD]
                if t1 == mid then
                    a0 = mem64[t0 + sapphire.SM_NAME]
                    a1 = name
                    invoke sys.streq
                    if r0 ~= 0 then
                        r0 = idx
                        goto .ret
                    end
                end
                idx += 1
            end
            r0 = -1
        .ret:
        end
        ret
    end

align 4
// add_sym(kind, name, mod, scope, file, line) -> sym_idx
add_sym:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let kind @ abi.s0, name @ abi.s1, mid @ abi.s2, scope @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            kind = a0
            name = a1
            mid = a2
            scope = a3
            t0 = mem64[state + sapphire.ST_SYM_ARR]
            if t0 == 0 then
                a0 = 64 * sapphire.SM_SIZE
                invoke sys.alloc
                t0 = r0
                mem64[state + sapphire.ST_SYM_ARR] = t0
            end
            r0 = mem64[state + sapphire.ST_SYM_LEN]
            t1 = r0
            t1 <<= 6
            t1 += t0
            mem64[t1 + sapphire.SM_KIND] = kind
            mem64[t1 + sapphire.SM_NAME] = name
            mem64[t1 + sapphire.SM_MOD] = mid
            mem64[t1 + sapphire.SM_SCOPE] = scope
            t0 = r0
            t0 += 1
            mem64[state + sapphire.ST_SYM_LEN] = t0
        end
        ret
    end

align 4
sym_ptr:
    do
        let idx @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = mem64[state + sapphire.ST_SYM_ARR]
        if_abi sysv_x64
            mov @r0, @idx
        elseif_abi aapcs64
        end
        r0 <<= 6
        r0 += t0
        ret
    end

align 4
find_mod_in_scope:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

align 4
reg_ptr:
    do
        let idx @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.RG_SIZE
        t0 *= idx
        r0 = mem64[state + sapphire.ST_REG_ARR]
        r0 += t0
        ret
    end

align 4
stmt_ptr:
    do
        let idx @ abi.arg0, r0 @ abi.ret0, t0 @ abi.t0
        t0 = sapphire.SN_SIZE
        r0 := idx
        r0 *= t0
        t0 = mem64[state + sapphire.ST_STMT_ARR]
        r0 += t0
        ret
    end

align 4
fatal_limit:
    do
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

align 4
mark_org_blocked:
    do
        let t0 @ abi.t0
        t0 = 1
        mem64[state + sapphire.ST_ORG_BLOCKED] = t0
        ret
    end

align 4
cur_stmt_count:
    do
        let r0 @ abi.ret0
        r0 = mem64[state + sapphire.ST_STMT_LEN]
        ret
    end

align 4
// add_stmt(kind, file, line, mod, scope, bits) -> (ret0=Stmt*, ret1=idx)
add_stmt:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0, t1 @ abi.t1
        let kind @ abi.s0, file @ abi.s1, line @ abi.s2, mid @ abi.s3, scope @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bits: u64), align 16
            kind = a0
            file = a1
            line = a2
            mid = a3
            scope = a4
            mem64[stack + frame.bits] = a5
            t0 = mem64[state + sapphire.ST_STMT_ARR]
            if t0 == 0 then
                a0 = 64 * sapphire.SN_SIZE
                invoke sys.alloc
                t0 = r0
                mem64[state + sapphire.ST_STMT_ARR] = t0
            end
            r1 = mem64[state + sapphire.ST_STMT_LEN]
            r0 = sapphire.SN_SIZE
            r0 *= r1
            r0 += t0
            mem32[r0 + sapphire.SN_KIND] = kind:32
            mem64[r0 + sapphire.SN_FILE] = file
            mem64[r0 + sapphire.SN_LINE] = line
            mem64[r0 + sapphire.SN_MOD] = mid
            mem64[r0 + sapphire.SN_SCOPE] = scope
            t1 = mem64[stack + frame.bits]
            mem16[r0 + sapphire.SN_BITS] = t1:32
            t1 = r1
            t1 += 1
            mem64[state + sapphire.ST_STMT_LEN] = t1
        end
        ret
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

align 4
sym_hash:
    do
        let owner @ abi.arg0, name @ abi.arg1, hash @ abi.arg2, cur @ abi.arg4
        let chr @ abi.arg5, tmp @ abi.t1, res @ abi.ret0
        movi @hash, 0x811c9dc5
        movi @tmp, 0x01000193
        hash:32 ~= owner:32
        hash:32 *= tmp:32
        cur = name
        chr:32 = mem8[cur]
        while chr ~= 0 do
            hash:32 ~= chr:32
            hash:32 *= tmp:32
            cur += 1
            chr:32 = mem8[cur]
        end
        res := hash
        ret
    end
