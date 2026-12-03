// Expression AST parser & exact 128-bit evaluator with VAL_ADDR/VAL_INT typing

contract make_node
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 144
    stack_net 0
end
contract make_int
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end
contract make_priv_sym
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 160
    stack_net 0
end
contract make_unary
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 176
    stack_net 0
end
contract parse_reloc_op
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, flags
    stack_max 16
    stack_net 0
end
contract clear_ev_reloc
    inputs    state
    clobbers  abi.t0, abi.t1
    stack_max 0
    stack_net 0
end

if_arch aarch64
    contract parse
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_primary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_unary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_bin
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_mul
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_add
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_shift
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_and
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_xor
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract parse_or
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract eval
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract parse
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_primary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_unary
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_bin
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_mul
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_add
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_shift
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_and
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_xor
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract parse_or
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract eval
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.arg1, abi.arg2, abi.arg3
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

align 4
// make_node(arg0=kind, arg1=line, arg2=file) -> ret0=Expr*
make_node:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let res @ abi.ret0
        let s_kind @ abi.s0, s_line @ abi.s1, s_file @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_kind = a0
            s_line = a1
            s_file = a2
            a0 = kyogre.EX_SIZE
            invoke sys.alloc
            mem64[res + kyogre.EX_KIND] = s_kind
            mem64[res + kyogre.EX_LINE] = s_line
            mem64[res + kyogre.EX_FILE] = s_file
        end
        ret
    end

// make_int(arg0=lo, arg1=hi, arg2=line, arg3=file) -> ret0=Expr*
make_int:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let s_lo @ abi.s0, s_hi @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_lo = a0
            s_hi = a1
            a0 = kyogre.EXPR_INT
            a1 = a2
            a2 = a3
            invoke make_node
            mem64[res + kyogre.EX_LO] = s_lo
            mem64[res + kyogre.EX_HI] = s_hi
        end
        ret
    end

// make_priv_sym(arg0=sym_idx, arg1=line, arg2=file) -> ret0=Expr*
make_priv_sym:
    do portable
        let a0 @ abi.arg0, res @ abi.ret0, s_sym @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_sym = a0
            a0 = kyogre.EXPR_PRIV_SYM
            invoke make_node
            mem64[res + kyogre.EX_LO] = s_sym
        end
        ret
    end

// make_unary(arg0=op_tok, arg1=sub_expr, arg2=line, arg3=file) -> ret0=Expr*
make_unary:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let s_op @ abi.s0, s_sub @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_op = a0
            s_sub = a1
            a0 = kyogre.EXPR_UNARY
            a1 = a2
            a2 = a3
            invoke make_node
            mem64[res + kyogre.EX_OP] = s_op
            mem64[res + kyogre.EX_A] = s_sub
        end
        ret
    end

// parse(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file) -> ret0=Expr* (0 on error)
parse:
    do portable
        let prec @ abi.arg4
        prec = 5
        tail_invoke parse_bin
    end

// Primary: INT | '$' | '.local' | 'mod.name' | 'name' | '(' expr ')'
parse_primary:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let u0 @ abi.arg4, u1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2, s_file @ abi.s3, s_pos @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(tok_p: u64, tmp: u64), align 16
            s_toks = a0
            s_ntoks = a1
            s_posp = a2
            s_file = a3

            s_pos = mem64[s_posp]
            if s_pos >=s s_ntoks then
                goto .err_exp
            end
            a0 = s_toks
            a1 = s_pos
            invoke lexer.tok_ptr
            t0 = res
            mem64[stack + frame.tok_p] = t0
            u0 = mem64[t0 + kyogre.TK_KIND]
            u1 = mem64[t0 + kyogre.TK_LINE]

            if u0 == kyogre.TOK_INT then
                goto .p_int
            end
            if u0 == kyogre.TOK_DOLLAR then
                goto .p_dollar
            end
            if u0 == kyogre.TOK_DOT_IDENT then
                goto .p_local
            end
            if u0 == kyogre.TOK_IDENT then
                goto .p_ident
            end
            if u0 == kyogre.TOK_LPAREN then
                goto .p_paren
            end

            a0 = s_file
            a1 = u1
            addr.near @a2, .m_expect
            invoke sys.diag_err
            res = 0
            goto .ret

        .p_int:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = kyogre.EXPR_INT
            a1 = u1
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.tok_p]
            u0 = mem64[t0 + kyogre.TK_LO]
            u1 = mem64[t0 + kyogre.TK_HI]
            mem64[res + kyogre.EX_LO] = u0
            mem64[res + kyogre.EX_HI] = u1
            goto .ret

        .p_dollar:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = kyogre.EXPR_DOLLAR
            a1 = u1
            a2 = s_file
            invoke make_node
            goto .ret

        .p_local:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = kyogre.EXPR_LOCAL
            a1 = u1
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.tok_p]
            u0 = mem64[t0 + kyogre.TK_TEXT]
            mem64[res + kyogre.EX_B] = u0
            goto .ret

        .p_ident:
            s_pos += 1
            // Check explicit relocation operator: lo12(...), got(...), got_lo12(...), tprel_hi12(...), tprel_lo12(...), gotpcrel(...), plt(...), tpoff(...)
            if s_pos >=s s_ntoks then
                goto .p_sym
            end
            a0 = s_toks
            a1 = s_pos
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_LPAREN then
                goto .p_chk_dot
            end
            t0 = mem64[stack + frame.tok_p]
            a0 = mem64[t0 + kyogre.TK_TEXT]
            invoke parse_reloc_op
            if res == 0 then
                goto .p_sym
            end
            // Consume '(' and parse inner expression
            mem64[stack + frame.tmp] = res
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = s_toks
            a1 = s_ntoks
            a2 = s_posp
            a3 = s_file
            invoke parse_or
            if res == 0 then
                goto .ret
            end
            s_pos = res                     // inner expr
            u0 = mem64[s_posp]
            if u0 >=s s_ntoks then
                goto .err_rparen
            end
            a0 = s_toks
            a1 = u0
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_RPAREN then
                goto .err_rparen
            end
            u0 = mem64[s_posp]
            u0 += 1
            mem64[s_posp] = u0
            t0 = mem64[stack + frame.tok_p]
            a0 = kyogre.EXPR_RELOC
            a1 = mem64[t0 + kyogre.TK_LINE]
            a2 = s_file
            invoke make_node
            u0 = mem64[stack + frame.tmp]   // rop
            mem64[res + kyogre.EX_OP] = u0
            mem64[res + kyogre.EX_A] = s_pos
            goto .ret

        .p_chk_dot:
            // Check qualified mod.name
            u0 = s_pos
            u0 += 1
            if u0 >=s s_ntoks then
                goto .p_sym
            end
            if u1 ~= kyogre.TOK_DOT then
                goto .p_sym
            end
            a0 = s_toks
            a1 = u0
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_IDENT then
                goto .p_sym
            end
            t0 = mem64[res + kyogre.TK_TEXT] // sym_name (first part after dot)
            mem64[stack + frame.tmp] = t0
            s_pos += 2
            // Check optional second dot: mod.Struct.field -> mod_name="mod", sym_name="Struct.field"
            u0 = s_pos
            u0 += 1
            if u0 >=s s_ntoks then
                goto .p_qual_done
            end
            a0 = s_toks
            a1 = s_pos
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_DOT then
                goto .p_qual_done
            end
            a0 = s_toks
            a1 = s_pos
            a1 += 1
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_IDENT then
                goto .p_qual_done
            end
            a1 = mem64[res + kyogre.TK_TEXT]
            a0 = mem64[stack + frame.tmp]
            invoke sys.str_join_dot
            mem64[stack + frame.tmp] = res
            s_pos += 2

        .p_qual_done:
            mem64[s_posp] = s_pos
            t0 = mem64[stack + frame.tok_p]
            a0 = kyogre.EXPR_QUAL
            a1 = mem64[t0 + kyogre.TK_LINE]
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.tok_p]
            u0 = mem64[t0 + kyogre.TK_TEXT]
            u1 = mem64[stack + frame.tmp]
            mem64[res + kyogre.EX_A] = u0   // mod_name
            mem64[res + kyogre.EX_B] = u1   // sym_name
            goto .ret

        .p_sym:
            mem64[s_posp] = s_pos
            t0 = mem64[stack + frame.tok_p]
            a0 = kyogre.EXPR_SYM
            a1 = mem64[t0 + kyogre.TK_LINE]
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.tok_p]
            u0 = mem64[t0 + kyogre.TK_TEXT]
            mem64[res + kyogre.EX_B] = u0
            goto .ret

        .p_paren:
            s_pos += 1
            mem64[s_posp] = s_pos
            a0 = s_toks
            a1 = s_ntoks
            a2 = s_posp
            a3 = s_file
            invoke parse_or
            if res == 0 then
                goto .ret
            end
            s_pos = res                     // inner expr
            u0 = mem64[s_posp]
            if u0 >=s s_ntoks then
                goto .err_rparen
            end
            a0 = s_toks
            a1 = u0
            invoke lexer.tok_ptr
            u1 = mem64[res + kyogre.TK_KIND]
            if u1 ~= kyogre.TOK_RPAREN then
                goto .err_rparen
            end
            u0 = mem64[s_posp]
            u0 += 1
            mem64[s_posp] = u0
            res = s_pos
            goto .ret

        .err_rparen:
            t0 = mem64[stack + frame.tok_p]
            a0 = s_file
            a1 = mem64[t0 + kyogre.TK_LINE]
            addr.near @a2, .m_rparen
            invoke sys.diag_err
            res = 0
            goto .ret

        .err_exp:
            a0 = s_file
            a1 = 0
            addr.near @a2, .m_expect
            invoke sys.diag_err
            res = 0
        .ret:
        end
        ret
    end
.m_expect: byte "expected expression", 0
.m_rparen: byte "expected ')' to match '('", 0

align 4
// parse_reloc_op(arg0=name) -> ret0=RELOC_OP_* (0 if none)
parse_reloc_op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, res @ abi.ret0, s_name @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_name = a0
            addr.near @a1, .ro_lo12
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_LO12
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_got
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_GOT
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_got_lo12
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_GOT_LO12
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_tprel_hi12
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_TPREL_HI12
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_tprel_lo12
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_TPREL_LO12
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_gotpcrel
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_GOTPCREL
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_plt
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_PLT
                goto .ro_ret
            end
            a0 = s_name
            addr.near @a1, .ro_tpoff
            invoke sys.strcaseeq
            if res ~= 0 then
                res = kyogre.RELOC_OP_TPOFF
                goto .ro_ret
            end
            res = 0
        .ro_ret:
        end
        ret
    end
.ro_lo12:       byte "lo12",0
.ro_got:        byte "got",0
.ro_got_lo12:   byte "got_lo12",0
.ro_tprel_hi12: byte "tprel_hi12",0
.ro_tprel_lo12: byte "tprel_lo12",0
.ro_gotpcrel:   byte "gotpcrel",0
.ro_plt:        byte "plt",0
.ro_tpoff:      byte "tpoff",0

align 4
clear_ev_reloc:
    do portable
        let neg1 @ abi.t0, zero @ abi.t1
        neg1 = -1
        zero = 0
        mem64[state + kyogre.ST_EV_RSYM] = neg1
        mem64[state + kyogre.ST_EV_RREG] = neg1
        mem64[state + kyogre.ST_EV_RADD] = zero
        mem64[state + kyogre.ST_EV_ROP]  = zero
        ret
    end

align 4
// Unary: (+ | - | ~) unary | primary
parse_unary:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let u0 @ abi.arg4
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2, s_file @ abi.s3, s_op @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(line: u64), align 16
            s_toks = a0
            s_ntoks = a1
            s_posp = a2
            s_file = a3
            u0 = mem64[s_posp]
            if u0 >=s s_ntoks then
                goto .prim
            end
            a0 = s_toks
            a1 = u0
            invoke lexer.tok_ptr
            s_op = mem64[res + kyogre.TK_KIND]
            u0 = mem64[res + kyogre.TK_LINE]
            mem64[stack + frame.line] = u0
            if s_op == kyogre.TOK_PLUS then
                goto .is_u
            end
            if s_op == kyogre.TOK_MINUS then
                goto .is_u
            end
            if s_op == kyogre.TOK_TILDE then
                goto .is_u
            end
        .prim:
            a0 = s_toks
            a1 = s_ntoks
            a2 = s_posp
            a3 = s_file
            invoke parse_primary
            goto .ret
        .is_u:
            u0 = mem64[s_posp]
            u0 += 1
            mem64[s_posp] = u0
            a0 = s_toks
            a1 = s_ntoks
            a2 = s_posp
            a3 = s_file
            invoke parse_unary
            if res == 0 then
                goto .ret
            end
            s_toks = res                    // sub
            a0 = kyogre.EXPR_UNARY
            a1 = mem64[stack + frame.line]
            a2 = s_file
            invoke make_node
            mem64[res + kyogre.EX_OP] = s_op
            mem64[res + kyogre.EX_A] = s_toks
        .ret:
        end
        ret
    end

// Precedence-climbing left-associative binary parser (precedence levels 0..5, 0=tightest, 5=loosest):
// parse_bin(arg0=toks, arg1=ntoks, arg2=pos_ptr, arg3=file, arg4=max_prec) -> ret0=Expr*
parse_bin:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let res @ abi.ret0
        let u0 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_posp @ abi.s2, s_file @ abi.s3, s_prec @ abi.s4
        assert_distinct res, a1
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(lhs: u64, cur_op: u64, cur_line: u64, rhs: u64), align 16
            s_toks = a0
            s_ntoks = a1
            s_posp = a2
            s_file = a3
            s_prec = a4

            invoke parse_unary
            if res == 0 then
                goto .ret
            end

        .loop:
            u0 = mem64[s_posp]
            if u0 >=s s_ntoks then
                goto .ret
            end
            t0 = kyogre.TK_SIZE
            t0 *= u0
            t0 += s_toks
            t1 = mem64[t0 + kyogre.TK_KIND]
            u0 = t1
            u0 -= kyogre.TOK_PLUS
            if u0 >u (kyogre.TOK_SHR - kyogre.TOK_PLUS) then
                goto .ret
            end
            addr.near @a1, .prec_tbl
            u0 = mem8[a1 + u0]
            if u0 >u s_prec then
                goto .ret
            end
            mem64[stack + frame.lhs] = res
            mem64[stack + frame.cur_op] = t1
            t1 = mem64[t0 + kyogre.TK_LINE]
            mem64[stack + frame.cur_line] = t1
            t0 = mem64[s_posp]
            t0 += 1
            mem64[s_posp] = t0

            a0 = s_toks
            a1 = s_ntoks
            a2 = s_posp
            a3 = s_file
            if u0 == 0 then
                invoke parse_unary
            else
                a4 = u0
                a4 -= 1
                invoke parse_bin
            end
            if res == 0 then
                goto .fail
            end
            mem64[stack + frame.rhs] = res
            a0 = kyogre.EXPR_BINARY
            a1 = mem64[stack + frame.cur_line]
            a2 = s_file
            invoke make_node
            t0 = mem64[stack + frame.cur_op]
            t1 = mem64[stack + frame.lhs]
            u0 = mem64[stack + frame.rhs]
            mem64[res + kyogre.EX_OP] = t0
            mem64[res + kyogre.EX_A] = t1
            mem64[res + kyogre.EX_B] = u0
            goto .loop

        .fail:
            res = 0
        .ret:
        end
        ret
    end
assert kyogre.TOK_MINUS == kyogre.TOK_PLUS + 1
assert kyogre.TOK_STAR  == kyogre.TOK_PLUS + 2
assert kyogre.TOK_TILDE == kyogre.TOK_PLUS + 3
assert kyogre.TOK_AMP   == kyogre.TOK_PLUS + 4
assert kyogre.TOK_CARET == kyogre.TOK_PLUS + 5
assert kyogre.TOK_PIPE  == kyogre.TOK_PLUS + 6
assert kyogre.TOK_SHL   == kyogre.TOK_PLUS + 7
assert kyogre.TOK_SHR   == kyogre.TOK_PLUS + 8
.prec_tbl:
    byte 1      // TOK_PLUS  (add)
    byte 1      // TOK_MINUS (add)
    byte 0      // TOK_STAR  (mul)
    byte 255    // TOK_TILDE (unary only)
    byte 3      // TOK_AMP   (and)
    byte 4      // TOK_CARET (xor)
    byte 5      // TOK_PIPE  (or)
    byte 2      // TOK_SHL   (shift)
    byte 2      // TOK_SHR   (shift)

align 4
parse_mul:
    do portable
        let prec @ abi.arg4
        prec = 0
        tail_invoke parse_bin
    end

parse_add:
    do portable
        let prec @ abi.arg4
        prec = 1
        tail_invoke parse_bin
    end

parse_shift:
    do portable
        let prec @ abi.arg4
        prec = 2
        tail_invoke parse_bin
    end

parse_and:
    do portable
        let prec @ abi.arg4
        prec = 3
        tail_invoke parse_bin
    end

parse_xor:
    do portable
        let prec @ abi.arg4
        prec = 4
        tail_invoke parse_bin
    end

parse_or:
    do portable
        let prec @ abi.arg4
        prec = 5
        tail_invoke parse_bin
    end

// ---- Exact 128-bit Expression Evaluator ----
// eval(arg0=Expr*) -> ret0=lo, arg1=hi, arg2=flags (EVF_*), arg3=ok(1/0)
// eval(arg0=Expr*) -> (ret0=lo, arg1=hi, arg2=flags, arg3=ok)
// on both aapcs64 and sysv_x64 (PROVEN, 0 findings); it will be enabled directly
// in src/expr.asm in WP11 once core.resolve_sym is contracted.
eval:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        let u0 @ abi.arg4, u1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ex @ abi.s0, s_llo @ abi.s1, s_lhi @ abi.s2, s_rlo @ abi.s3, s_rhi @ abi.s4

        assert_distinct r_lo, r_hi
        assert_distinct r_lo, r_fl
        assert_distinct r_lo, r_ok
        assert_distinct r_hi, r_fl
        assert_distinct r_hi, r_ok
        assert_distinct r_fl, r_ok

        // Zero-frame leaf fast-paths for null and EXPR_INT
        if a0 == 0 then
            r_lo = 0
            r_hi = 0
            r_fl = 0
            r_ok = 0
            ret
        end
        t0 = mem64[a0 + kyogre.EX_KIND]
        if t0 == kyogre.EXPR_INT then
            t0 = -1
            t1 = 0
            mem64[state + kyogre.ST_EV_RSYM] = t0
            mem64[state + kyogre.ST_EV_RREG] = t0
            mem64[state + kyogre.ST_EV_RADD] = t1
            mem64[state + kyogre.ST_EV_ROP]  = t1
            // Load EX_HI before EX_LO because a0 aliases r_lo (x0) on aapcs64
            r_hi = mem64[a0 + kyogre.EX_HI]
            r_lo = mem64[a0 + kyogre.EX_LO]
            r_fl = 0
            r_ok = 1
            ret
        end

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(l_fl: u64, r_fl: u64, comb_fl: u64, l_rsym: u64, l_rreg: u64, l_radd: u64, l_rop: u64, r_rsym: u64, r_rreg: u64, r_radd: u64, r_rop: u64), align 16
            s_ex = a0
            invoke clear_ev_reloc
            u0 = mem64[s_ex + kyogre.EX_KIND]

            if u0 == kyogre.EXPR_DOLLAR then
                goto .ev_dollar
            end
            if u0 == kyogre.EXPR_RELOC then
                goto .ev_reloc
            end
            if u0 == kyogre.EXPR_UNARY then
                goto .ev_unary
            end
            if u0 == kyogre.EXPR_BINARY then
                goto .ev_binary
            end
            // SYM / LOCAL / QUAL / PRIV_SYM -> delegate to core.resolve_sym
            a0 = s_ex
            invoke core.resolve_sym
            goto .ret

        .ev_dollar:
            u0 = mem64[state + kyogre.ST_LAYOUT_ONLY]
            if u0 ~= 0 then
                goto .err_dollar
            end
            u0 = mem64[state + kyogre.ST_DOLLAR_INV]
            if u0 ~= 0 then
                goto .err_dollar
            end
            r_lo = mem64[state + kyogre.ST_CUR_DOLLAR]
            r_hi = 0
            r_fl = kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
            r_ok = 1
            goto .ret
        .err_dollar:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_dollar
            invoke sys.diag_err
            goto .fail

        .ev_reloc:
            a0 = mem64[s_ex + kyogre.EX_A]
            invoke eval
            if r_ok == 0 then
                goto .fail
            end
            u0 = mem64[state + kyogre.ST_EV_ROP]
            if u0 ~= 0 then
                goto .err_nest_rel
            end
            u0 = mem64[state + kyogre.ST_EV_RSYM]
            if u0 <s 0 then
                u1 = mem64[state + kyogre.ST_ALLOW_UNRES]
                if u1 == 0 then
                    goto .err_rel_sym
                end
                r_fl |= kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP | kyogre.EVF_UNRES
            end
            u0 = mem64[s_ex + kyogre.EX_OP]
            mem64[state + kyogre.ST_EV_ROP] = u0
            goto .ret_ok
        .err_nest_rel:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_nest_rel
            invoke sys.diag_err
            goto .fail
        .err_rel_sym:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_rel_sym
            invoke sys.diag_err
            goto .fail

        .ev_unary:
            a0 = mem64[s_ex + kyogre.EX_A]
            invoke eval
            if r_ok == 0 then
                goto .fail
            end
            u0 = mem64[s_ex + kyogre.EX_OP]
            if u0 == kyogre.TOK_PLUS then
                goto .ret_ok
            end
            u1 = mem64[state + kyogre.ST_EV_ROP]
            if u1 ~= 0 then
                goto .err_neg_addr
            end
            u1 = mem64[state + kyogre.ST_EV_RSYM]
            if u1 >=s 0 then
                t0 = mem64[state + kyogre.ST_EV_RREG]
                if t0 <s 0 then
                    goto .err_neg_addr
                end
            end
            invoke clear_ev_reloc
            if u0 == kyogre.TOK_TILDE then
                r_lo = ~r_lo
                r_hi = ~r_hi
                r_fl &= ~kyogre.EVF_ADDR     // bitwise yields VAL_INT
                goto .ret_ok
            end
            // Unary minus: cannot negate address
            u1 = r_fl
            u1 &= kyogre.EVF_ADDR
            if u1 ~= 0 then
                goto .err_neg_addr
            end
            if_arch aarch64
                subs @r_lo, xzr, @r_lo
                sbc  @r_hi, xzr, @r_hi
            elseif_arch x86
                neg @r_lo
                adc @r_hi, 0
                neg @r_hi
            end
            goto .ret_ok
        .err_neg_addr:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_neg_addr
            invoke sys.diag_err
            goto .fail

        .ev_binary:
            a0 = mem64[s_ex + kyogre.EX_A]
            invoke eval
            if r_ok == 0 then
                goto .fail
            end
            s_llo = r_lo
            s_lhi = r_hi
            mem64[stack + frame.l_fl] = r_fl
            u0 = mem64[state + kyogre.ST_EV_RSYM]
            mem64[stack + frame.l_rsym] = u0
            u0 = mem64[state + kyogre.ST_EV_RREG]
            mem64[stack + frame.l_rreg] = u0
            u0 = mem64[state + kyogre.ST_EV_RADD]
            mem64[stack + frame.l_radd] = u0
            u0 = mem64[state + kyogre.ST_EV_ROP]
            mem64[stack + frame.l_rop] = u0

            a0 = mem64[s_ex + kyogre.EX_B]
            invoke eval
            if r_ok == 0 then
                goto .fail
            end
            s_rlo = r_lo
            s_rhi = r_hi
            mem64[stack + frame.r_fl] = r_fl
            u0 = mem64[state + kyogre.ST_EV_RSYM]
            mem64[stack + frame.r_rsym] = u0
            u0 = mem64[state + kyogre.ST_EV_RREG]
            mem64[stack + frame.r_rreg] = u0
            u0 = mem64[state + kyogre.ST_EV_RADD]
            mem64[stack + frame.r_radd] = u0
            u0 = mem64[state + kyogre.ST_EV_ROP]
            mem64[stack + frame.r_rop] = u0
            invoke clear_ev_reloc

            // Combined label_dep | unres flags
            u0 = mem64[stack + frame.l_fl]
            u1 = mem64[stack + frame.r_fl]
            u0 |= u1
            u0 &= kyogre.EVF_LABEL_DEP | kyogre.EVF_UNRES
            mem64[stack + frame.comb_fl] = u0

            u0 = mem64[s_ex + kyogre.EX_OP]
            if u0 == kyogre.TOK_PLUS then
                goto .b_add
            end
            if u0 == kyogre.TOK_MINUS then
                goto .b_sub
            end
            if u0 == kyogre.TOK_STAR then
                goto .b_mul
            end
            if u0 == kyogre.TOK_SHL then
                goto .b_shl
            end
            if u0 == kyogre.TOK_SHR then
                goto .b_shr
            end
            if u0 == kyogre.TOK_AMP then
                goto .b_and
            end
            if u0 == kyogre.TOK_CARET then
                goto .b_xor
            end
            // TOK_PIPE
            r_lo = s_llo
            r_lo |= s_rlo
            r_hi = s_lhi
            r_hi |= s_rhi
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok

        .b_add:
            u0 = mem64[stack + frame.l_fl]
            u0 &= kyogre.EVF_ADDR
            u1 = mem64[stack + frame.r_fl]
            u1 &= kyogre.EVF_ADDR
            t0 = u0
            t0 &= u1
            if t0 ~= 0 then
                goto .err_add_addr
            end
            // Cannot add two relocatable symbols
            t0 = mem64[stack + frame.l_rsym]
            t1 = mem64[stack + frame.r_rsym]
            if t0 >=s 0 then
                if t1 >=s 0 then
                    goto .err_add_addr
                end
                mem64[state + kyogre.ST_EV_RSYM] = t0
                t0 = mem64[stack + frame.l_rreg]
                mem64[state + kyogre.ST_EV_RREG] = t0
                t0 = mem64[stack + frame.l_radd]
                t0 += s_rlo
                mem64[state + kyogre.ST_EV_RADD] = t0
                t0 = mem64[stack + frame.l_rop]
                mem64[state + kyogre.ST_EV_ROP] = t0
            elseif t1 >=s 0 then
                mem64[state + kyogre.ST_EV_RSYM] = t1
                t0 = mem64[stack + frame.r_rreg]
                mem64[state + kyogre.ST_EV_RREG] = t0
                t0 = mem64[stack + frame.r_radd]
                t0 += s_llo
                mem64[state + kyogre.ST_EV_RADD] = t0
                t0 = mem64[stack + frame.r_rop]
                mem64[state + kyogre.ST_EV_ROP] = t0
            end
            if_arch aarch64
                adds @r_lo, @s_llo, @s_rlo
                adc  @r_hi, @s_lhi, @s_rhi
            elseif_arch x86
                mov @r_lo, @s_llo
                mov @r_hi, @s_lhi
                add @r_lo, @s_rlo
                adc @r_hi, @s_rhi
            end
            r_fl = mem64[stack + frame.comb_fl]
            r_fl |= u0
            r_fl |= u1
            goto .ret_ok
        .err_add_addr:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_add_addr
            invoke sys.diag_err
            goto .fail

        .b_sub:
            u0 = mem64[stack + frame.l_fl]
            u0 &= kyogre.EVF_ADDR
            u1 = mem64[stack + frame.r_fl]
            u1 &= kyogre.EVF_ADDR
            if u0 ~= 0 then
                goto .sub_l_addr
            end
            if u1 ~= 0 then
                goto .err_sub_addr
            end
        .sub_int:
            if_arch aarch64
                subs @r_lo, @s_llo, @s_rlo
                sbc  @r_hi, @s_lhi, @s_rhi
            elseif_arch x86
                mov @r_lo, @s_llo
                mov @r_hi, @s_lhi
                sub @r_lo, @s_rlo
                sbb @r_hi, @s_rhi
            end
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .sub_l_addr:
            // Validate reloc subtraction
            t0 = mem64[stack + frame.r_rop]
            if t0 ~= 0 then
                goto .err_sub_rel
            end
            t0 = mem64[stack + frame.l_rsym]
            if t0 <s 0 then
                goto .sub_do_val
            end
            t1 = mem64[stack + frame.r_rsym]
            if t1 <s 0 then
                goto .sub_l_rel_int
            end
            // Both relocatable: must share same non-negative region and no reloc op
            t0 = mem64[stack + frame.l_rop]
            if t0 ~= 0 then
                goto .err_sub_rel
            end
            t0 = mem64[stack + frame.l_rreg]
            if t0 <s 0 then
                goto .err_sub_rel
            end
            t1 = mem64[stack + frame.r_rreg]
            if t0 ~= t1 then
                goto .err_sub_rel
            end
            goto .sub_int
        .sub_l_rel_int:
            if u1 == 0 then
                mem64[state + kyogre.ST_EV_RSYM] = t0
                t0 = mem64[stack + frame.l_rreg]
                mem64[state + kyogre.ST_EV_RREG] = t0
                t0 = mem64[stack + frame.l_radd]
                t0 -= s_rlo
                mem64[state + kyogre.ST_EV_RADD] = t0
                t0 = mem64[stack + frame.l_rop]
                mem64[state + kyogre.ST_EV_ROP] = t0
            end
        .sub_do_val:
            if u1 ~= 0 then
                // ADDR - ADDR -> INT; reject subtracting an external symbol
                t0 = mem64[stack + frame.r_rsym]
                if t0 >=s 0 then
                    t1 = mem64[stack + frame.r_rreg]
                    if t1 <s 0 then
                        goto .err_sub_rel
                    end
                end
                goto .sub_int
            end
            if_arch aarch64
                subs @r_lo, @s_llo, @s_rlo
                sbc  @r_hi, @s_lhi, @s_rhi
            elseif_arch x86
                mov @r_lo, @s_llo
                mov @r_hi, @s_lhi
                sub @r_lo, @s_rlo
                sbb @r_hi, @s_rhi
            end
            r_fl = mem64[stack + frame.comb_fl]
            r_fl |= kyogre.EVF_ADDR          // ADDR - INT -> ADDR
            goto .ret_ok
        .err_sub_rel:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_sub_rel
            invoke sys.diag_err
            goto .fail
        .err_sub_addr:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_sub_addr
            invoke sys.diag_err
            goto .fail

        .b_mul:
            u0 = mem64[stack + frame.l_fl]
            u1 = mem64[stack + frame.r_fl]
            u0 |= u1
            u0 &= kyogre.EVF_ADDR
            if u0 ~= 0 then
                goto .err_mul_addr
            end
            // 128-bit mul: lo = l.lo * r.lo; hi = umulh(l.lo, r.lo) + l.hi*r.lo + l.lo*r.hi
            if_arch aarch64
                mul   @r_lo, @s_llo, @s_rlo
                umulh @r_hi, @s_llo, @s_rlo
                madd  @r_hi, @s_lhi, @s_rlo, @r_hi
                madd  @r_hi, @s_llo, @s_rhi, @r_hi
            elseif_arch x86
                mov  rax, @s_llo
                mul  @s_rlo
                mov  @r_hi, rdx
                mov  @t0, @s_lhi
                imul @t0, @s_rlo
                add  @r_hi, @t0
                mov  @t0, @s_llo
                imul @t0, @s_rhi
                add  @r_hi, @t0
            end
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .err_mul_addr:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_mul_addr
            invoke sys.diag_err
            goto .fail

        .b_shl:
            if s_rhi <s 0 then
                goto .err_neg_sh
            end
            if s_rhi ~= 0 then
                goto .shl_zero
            end
            if s_rlo >=u 128 then
                goto .shl_zero
            end
            if s_rlo == 0 then
                goto .sh_same
            end
            if s_rlo >=u 64 then
                r_lo = 0
                if_arch aarch64
                    sub @t0, @s_rlo, 64
                    lsl @r_hi, @s_llo, @t0
                elseif_arch x86
                    mov rcx, @s_rlo
                    sub rcx, 64
                    mov @r_hi, @s_llo
                    shl @r_hi, cl
                end
                r_fl = mem64[stack + frame.comb_fl]
                goto .ret_ok
            end
            if_arch aarch64
                lsl @r_lo, @s_llo, @s_rlo
                mov @t0, 64
                sub @t0, @t0, @s_rlo
                lsr @t1, @s_llo, @t0
                lsl @r_hi, @s_lhi, @s_rlo
                orr @r_hi, @r_hi, @t1
            elseif_arch x86
                mov rcx, @s_rlo
                mov @r_lo, @s_llo
                shl @r_lo, cl
                mov @r_hi, @s_lhi
                shl @r_hi, cl
                mov rcx, 64
                sub rcx, @s_rlo
                mov @t1, @s_llo
                shr @t1, cl
                or  @r_hi, @t1
            end
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .shl_zero:
            r_lo = 0
            r_hi = 0
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok

        .b_shr:
            if s_rhi <s 0 then
                goto .err_neg_sh
            end
            if s_rhi ~= 0 then
                goto .shr_all
            end
            if s_rlo >=u 128 then
                goto .shr_all
            end
            if s_rlo == 0 then
                goto .sh_same
            end
            if s_rlo >=u 64 then
                r_hi = s_lhi
                r_hi >>>= 63
                if_arch aarch64
                    sub @t0, @s_rlo, 64
                    asr @r_lo, @s_lhi, @t0
                elseif_arch x86
                    mov rcx, @s_rlo
                    sub rcx, 64
                    mov @r_lo, @s_lhi
                    sar @r_lo, cl
                end
                r_fl = mem64[stack + frame.comb_fl]
                goto .ret_ok
            end
            if_arch aarch64
                lsr @r_lo, @s_llo, @s_rlo
                mov @t0, 64
                sub @t0, @t0, @s_rlo
                lsl @t1, @s_lhi, @t0
                orr @r_lo, @r_lo, @t1
                asr @r_hi, @s_lhi, @s_rlo
            elseif_arch x86
                mov rcx, @s_rlo
                mov @r_lo, @s_llo
                shr @r_lo, cl
                mov @r_hi, @s_lhi
                sar @r_hi, cl
                mov rcx, 64
                sub rcx, @s_rlo
                mov @t1, @s_lhi
                shl @t1, cl
                or  @r_lo, @t1
            end
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .shr_all:
            r_hi = s_lhi
            r_hi >>>= 63
            r_lo = r_hi
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .sh_same:
            r_lo = s_llo
            r_hi = s_lhi
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .err_neg_sh:
            a0 = mem64[s_ex + kyogre.EX_FILE]
            a1 = mem64[s_ex + kyogre.EX_LINE]
            addr.near @a2, .m_neg_sh
            invoke sys.diag_err
            goto .fail

        .b_and:
            r_lo = s_llo
            r_lo &= s_rlo
            r_hi = s_lhi
            r_hi &= s_rhi
            r_fl = mem64[stack + frame.comb_fl]
            goto .ret_ok
        .b_xor:
            r_lo = s_llo
            r_lo ~= s_rlo
            r_hi = s_lhi
            r_hi ~= s_rhi
            r_fl = mem64[stack + frame.comb_fl]

        .ret_ok:
            r_ok = 1
            goto .ret
        .fail:
            r_lo = 0
            r_hi = 0
            r_fl = 0
            r_ok = 0
        .ret:
        end
        ret
    end

.m_dollar:   byte "'$' cannot be used in a layout expression", 0
.m_neg_addr: byte "cannot negate an address", 0
.m_add_addr: byte "cannot add two addresses", 0
.m_sub_addr: byte "cannot subtract an address from an integer", 0
.m_mul_addr: byte "cannot multiply an address", 0
.m_neg_sh:   byte "shift count must be nonnegative", 0
.m_nest_rel: byte "nested relocation operators are not allowed", 0
.m_rel_sym:  byte "relocation operator requires a symbolic address expression in '--format elf64-obj' mode", 0
.m_sub_rel:  byte "cannot subtract symbols from different sections or external symbols", 0
