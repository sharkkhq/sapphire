// Expression AST parser & exact 128-bit evaluator with VAL_ADDR/VAL_INT typing

align 4
// make_node(x0=kind, x1=line, x2=file) -> x0=Expr*
make_node:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    str x2, [sp, -16]!
    mov x0, sapphire.EX_SIZE
    bl sys.alloc
    ldr x2, [sp], 16
    str x19, [x0, sapphire.EX_KIND]
    str x20, [x0, sapphire.EX_LINE]
    str x2,  [x0, sapphire.EX_FILE]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// make_int(x0=lo, x1=hi, x2=line, x3=file) -> x0=Expr*
make_int:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, sapphire.EXPR_INT
    mov x1, x2
    mov x2, x3
    bl make_node
    str x19, [x0, sapphire.EX_LO]
    str x20, [x0, sapphire.EX_HI]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// make_priv_sym(x0=sym_idx, x1=line, x2=file) -> x0=Expr*
make_priv_sym:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    mov x0, sapphire.EXPR_PRIV_SYM
    bl make_node
    str x19, [x0, sapphire.EX_LO]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// make_unary(x0=op_tok, x1=sub_expr, x2=line, x3=file) -> x0=Expr*
make_unary:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, sapphire.EXPR_UNARY
    mov x1, x2
    mov x2, x3
    bl make_node
    str x19, [x0, sapphire.EX_OP]
    str x20, [x0, sapphire.EX_A]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse(x0=toks, x1=ntoks, x2=pos_ptr, x3=file) -> x0=Expr* (0 on error)
parse:
    b parse_or

// Primary: INT | '$' | '.local' | 'mod.name' | 'name' | '(' expr ')'
parse_primary:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file

    ldr x23, [x21]              // pos
    cmp x23, x20
    b.ge .err_exp
    mov x0, x19
    mov x1, x23
    bl lexer.tok_ptr
    mov x24, x0                 // tok*
    ldr x4, [x24, sapphire.TK_KIND]
    ldr x5, [x24, sapphire.TK_LINE]

    cmp x4, sapphire.TOK_INT
    b.eq .p_int
    cmp x4, sapphire.TOK_DOLLAR
    b.eq .p_dollar
    cmp x4, sapphire.TOK_DOT_IDENT
    b.eq .p_local
    cmp x4, sapphire.TOK_IDENT
    b.eq .p_ident
    cmp x4, sapphire.TOK_LPAREN
    b.eq .p_paren

    mov x0, x22
    mov x1, x5
    adr x2, .m_expect
    bl sys.diag_err
    mov x0, 0
    b .ret

.p_int:
    add x23, x23, 1
    str x23, [x21]
    mov x0, sapphire.EXPR_INT
    mov x1, x5
    mov x2, x22
    bl make_node
    ldr x6, [x24, sapphire.TK_LO]
    ldr x7, [x24, sapphire.TK_HI]
    str x6, [x0, sapphire.EX_LO]
    str x7, [x0, sapphire.EX_HI]
    b .ret

.p_dollar:
    add x23, x23, 1
    str x23, [x21]
    mov x0, sapphire.EXPR_DOLLAR
    mov x1, x5
    mov x2, x22
    bl make_node
    b .ret

.p_local:
    add x23, x23, 1
    str x23, [x21]
    mov x0, sapphire.EXPR_LOCAL
    mov x1, x5
    mov x2, x22
    bl make_node
    ldr x6, [x24, sapphire.TK_TEXT]
    str x6, [x0, sapphire.EX_B]
    b .ret

.p_ident:
    add x23, x23, 1
    // Check explicit relocation operator: lo12(...), got(...), got_lo12(...), tprel_hi12(...), tprel_lo12(...), gotpcrel(...), plt(...), tpoff(...)
    cmp x23, x20
    b.ge .p_sym
    mov x0, x19
    mov x1, x23
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_LPAREN
    b.ne .p_chk_dot
    ldr x0, [x24, sapphire.TK_TEXT]
    bl parse_reloc_op
    cbz x0, .p_sym
    // Consume '(' and parse inner expression
    str x0, [sp, -16]!          // save rop
    add x23, x23, 1
    str x23, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl parse_or
    cbz x0, .p_rel_fail
    mov x23, x0                 // inner expr
    ldr x6, [x21]
    cmp x6, x20
    b.ge .p_rel_rpar_err
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_RPAREN
    b.ne .p_rel_rpar_err
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    mov x0, sapphire.EXPR_RELOC
    ldr x1, [x24, sapphire.TK_LINE]
    mov x2, x22
    bl make_node
    ldr x1, [sp], 16            // rop
    str x1, [x0, sapphire.EX_OP]
    str x23, [x0, sapphire.EX_A]
    b .ret
.p_rel_rpar_err:
    add sp, sp, 16
    b .err_rparen
.p_rel_fail:
    add sp, sp, 16
    mov x0, 0
    b .ret

.p_chk_dot:
    // Check qualified mod.name
    add x6, x23, 1
    cmp x6, x20
    b.ge .p_sym
    cmp x7, sapphire.TOK_DOT
    b.ne .p_sym
    mov x0, x19
    add x1, x23, 1
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .p_sym
    ldr x8, [x0, sapphire.TK_TEXT] // sym_name (first part after dot)
    add x23, x23, 2
    // Check optional second dot: mod.Struct.field -> mod_name="mod", sym_name="Struct.field"
    add x6, x23, 1
    cmp x6, x20
    b.ge .p_qual_done
    str x8, [sp, -16]!
    mov x0, x19
    mov x1, x23
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_DOT
    b.ne .p_qual_pop
    mov x0, x19
    add x1, x23, 1
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .p_qual_pop
    ldr x1, [x0, sapphire.TK_TEXT]
    ldr x0, [sp], 16
    bl sys.str_join_dot
    mov x8, x0
    add x23, x23, 2
    b .p_qual_done
.p_qual_pop:
    ldr x8, [sp], 16
.p_qual_done:
    str x23, [x21]
    str x8, [sp, -16]!
    mov x0, sapphire.EXPR_QUAL
    ldr x1, [x24, sapphire.TK_LINE]
    mov x2, x22
    bl make_node
    ldr x8, [sp], 16
    ldr x6, [x24, sapphire.TK_TEXT]
    str x6, [x0, sapphire.EX_A]    // mod_name
    str x8, [x0, sapphire.EX_B]    // sym_name
    b .ret

.p_sym:
    str x23, [x21]
    mov x0, sapphire.EXPR_SYM
    ldr x1, [x24, sapphire.TK_LINE]
    mov x2, x22
    bl make_node
    ldr x6, [x24, sapphire.TK_TEXT]
    str x6, [x0, sapphire.EX_B]
    b .ret

.p_paren:
    add x23, x23, 1
    str x23, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl parse_or
    cbz x0, .ret
    mov x23, x0                 // inner expr
    ldr x6, [x21]
    cmp x6, x20
    b.ge .err_rparen
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_RPAREN
    b.ne .err_rparen
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    mov x0, x23
    b .ret

.err_rparen:
    mov x0, x22
    ldr x1, [x24, sapphire.TK_LINE]
    adr x2, .m_rparen
    bl sys.diag_err
    mov x0, 0
    b .ret

.err_exp:
    mov x0, x22
    mov x1, 0
    adr x2, .m_expect
    bl sys.diag_err
    mov x0, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.m_expect: byte "expected expression", 0
.m_rparen: byte "expected ')' to match '('", 0

align 4
// parse_reloc_op(x0=name) -> x0=RELOC_OP_* (0 if none)
parse_reloc_op:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, .ro_lo12
    bl sys.strcaseeq
    cbnz x0, .ro1
    mov x0, x19
    adr x1, .ro_got
    bl sys.strcaseeq
    cbnz x0, .ro2
    mov x0, x19
    adr x1, .ro_got_lo12
    bl sys.strcaseeq
    cbnz x0, .ro3
    mov x0, x19
    adr x1, .ro_tprel_hi12
    bl sys.strcaseeq
    cbnz x0, .ro4
    mov x0, x19
    adr x1, .ro_tprel_lo12
    bl sys.strcaseeq
    cbnz x0, .ro5
    mov x0, x19
    adr x1, .ro_gotpcrel
    bl sys.strcaseeq
    cbnz x0, .ro6
    mov x0, x19
    adr x1, .ro_plt
    bl sys.strcaseeq
    cbnz x0, .ro7
    mov x0, x19
    adr x1, .ro_tpoff
    bl sys.strcaseeq
    cbnz x0, .ro8
    mov x0, 0
    b .ro_ret
.ro1: mov x0, sapphire.RELOC_OP_LO12
    b .ro_ret
.ro2: mov x0, sapphire.RELOC_OP_GOT
    b .ro_ret
.ro3: mov x0, sapphire.RELOC_OP_GOT_LO12
    b .ro_ret
.ro4: mov x0, sapphire.RELOC_OP_TPREL_HI12
    b .ro_ret
.ro5: mov x0, sapphire.RELOC_OP_TPREL_LO12
    b .ro_ret
.ro6: mov x0, sapphire.RELOC_OP_GOTPCREL
    b .ro_ret
.ro7: mov x0, sapphire.RELOC_OP_PLT
    b .ro_ret
.ro8: mov x0, sapphire.RELOC_OP_TPOFF
.ro_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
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
    mov x4, -1
    str x4,  [x28, sapphire.ST_EV_RSYM]
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]
    ret

align 4
// Unary: (+ | - | ~) unary | primary
parse_unary:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prim
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x23, [x0, sapphire.TK_KIND]
    ldr x24, [x0, sapphire.TK_LINE]
    cmp x23, sapphire.TOK_PLUS
    b.eq .is_u
    cmp x23, sapphire.TOK_MINUS
    b.eq .is_u
    cmp x23, sapphire.TOK_TILDE
    b.eq .is_u
.prim:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl parse_primary
    b .ret
.is_u:
    ldr x4, [x21]
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl parse_unary
    cbz x0, .ret
    mov x19, x0                 // sub
    mov x0, sapphire.EXPR_UNARY
    mov x1, x24
    mov x2, x22
    bl make_node
    str x23, [x0, sapphire.EX_OP]
    str x19, [x0, sapphire.EX_A]
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// Generic left-associative binary parser helper:
// parse_bin(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=sub_fn, x5=op1, x6=op2)
parse_bin:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4                 // sub_fn
    mov x24, x5                 // op1
    mov x25, x6                 // op2

    blr x23
    cbz x0, .ret
    mov x26, x0                 // lhs
.loop:
    ldr x7, [x21]
    cmp x7, x20
    b.ge .done
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    ldr x9, [x0, sapphire.TK_LINE]
    cmp x8, x24
    b.eq .match
    cmp x8, x25
    b.ne .done
.match:
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    stp x8, x9, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    blr x23
    ldp x8, x9, [sp], 16
    cbz x0, .fail
    stp x0, x8, [sp, -16]!
    mov x0, sapphire.EXPR_BINARY
    mov x1, x9
    mov x2, x22
    bl make_node
    ldp x1, x8, [sp], 16        // rhs, op
    str x8, [x0, sapphire.EX_OP]
    str x26, [x0, sapphire.EX_A]
    str x1, [x0, sapphire.EX_B]
    mov x26, x0
    b .loop
.done:
    mov x0, x26
    b .ret
.fail:
    mov x0, 0
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

parse_mul:
    adr x4, parse_unary
    mov x5, sapphire.TOK_STAR
    mov x6, sapphire.TOK_STAR
    b parse_bin

parse_add:
    adr x4, parse_mul
    mov x5, sapphire.TOK_PLUS
    mov x6, sapphire.TOK_MINUS
    b parse_bin

parse_shift:
    adr x4, parse_add
    mov x5, sapphire.TOK_SHL
    mov x6, sapphire.TOK_SHR
    b parse_bin

parse_and:
    adr x4, parse_shift
    mov x5, sapphire.TOK_AMP
    mov x6, sapphire.TOK_AMP
    b parse_bin

parse_xor:
    adr x4, parse_and
    mov x5, sapphire.TOK_CARET
    mov x6, sapphire.TOK_CARET
    b parse_bin

parse_or:
    adr x4, parse_xor
    mov x5, sapphire.TOK_PIPE
    mov x6, sapphire.TOK_PIPE
    b parse_bin

// ---- Exact 128-bit Expression Evaluator ----
// eval(x0=Expr*) -> x0=lo, x1=hi, x2=flags (EVF_*), x3=ok(1/0)
eval:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]

    cbz x0, .fail
    mov x19, x0                 // Expr*
    bl clear_ev_reloc
    ldr x4, [x19, sapphire.EX_KIND]

    cmp x4, sapphire.EXPR_INT
    b.eq .ev_int
    cmp x4, sapphire.EXPR_DOLLAR
    b.eq .ev_dollar
    cmp x4, sapphire.EXPR_RELOC
    b.eq .ev_reloc
    cmp x4, sapphire.EXPR_UNARY
    b.eq .ev_unary
    cmp x4, sapphire.EXPR_BINARY
    b.eq .ev_binary
    // SYM / LOCAL / QUAL / PRIV_SYM -> delegate to core.resolve_sym
    bl core.resolve_sym
    b .ret

.ev_int:
    bl clear_ev_reloc
    ldr x0, [x19, sapphire.EX_LO]
    ldr x1, [x19, sapphire.EX_HI]
    mov x2, 0
    mov x3, 1
    b .ret

.ev_dollar:
    bl clear_ev_reloc
    ldr x5, [x28, sapphire.ST_LAYOUT_ONLY]
    cbnz x5, .err_dollar
    ldr x5, [x28, sapphire.ST_DOLLAR_INV]
    cbnz x5, .err_dollar
    ldr x0, [x28, sapphire.ST_CUR_DOLLAR]
    mov x1, 0
    mov x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    mov x3, 1
    b .ret
.err_dollar:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_dollar
    bl sys.diag_err
    b .fail

.ev_reloc:
    ldr x0, [x19, sapphire.EX_A]
    bl eval
    cbz x3, .fail
    ldr x5, [x28, sapphire.ST_EV_ROP]
    cbnz x5, .err_nest_rel
    ldr x5, [x28, sapphire.ST_EV_RSYM]
    cmp x5, 0
    b.ge .ev_rel_set
    ldr x6, [x28, sapphire.ST_ALLOW_UNRES]
    cbz x6, .err_rel_sym
    orr x2, x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
.ev_rel_set:
    ldr x5, [x19, sapphire.EX_OP]
    str x5, [x28, sapphire.ST_EV_ROP]
    b .ret_ok
.err_nest_rel:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_nest_rel
    bl sys.diag_err
    b .fail
.err_rel_sym:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_rel_sym
    bl sys.diag_err
    b .fail

.ev_unary:
    ldr x0, [x19, sapphire.EX_A]
    bl eval
    cbz x3, .fail
    ldr x5, [x19, sapphire.EX_OP]
    cmp x5, sapphire.TOK_PLUS
    b.eq .ret_ok
    ldr x6, [x28, sapphire.ST_EV_ROP]
    cbnz x6, .err_neg_addr
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    cmp x6, 0
    b.lt .u_ok_r
    ldr x7, [x28, sapphire.ST_EV_RREG]
    cmp x7, 0
    b.lt .err_neg_addr
.u_ok_r:
    bl clear_ev_reloc
    cmp x5, sapphire.TOK_TILDE
    b.eq .u_tilde
    // Unary minus: cannot negate address
    tst x2, sapphire.EVF_ADDR
    b.ne .err_neg_addr
    subs x0, xzr, x0
    sbc x1, xzr, x1
    b .ret_ok
.u_tilde:
    mvn x0, x0
    mvn x1, x1
    and x2, x2, ~sapphire.EVF_ADDR  // bitwise yields VAL_INT
    b .ret_ok
.err_neg_addr:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_neg_addr
    bl sys.diag_err
    b .fail

.ev_binary:
    ldr x0, [x19, sapphire.EX_A]
    bl eval
    cbz x3, .fail
    mov x20, x0                 // l.lo
    mov x21, x1                 // l.hi
    mov x22, x2                 // l.flags
    // Save left reloc state on stack (32 bytes): [sp]=l_rsym, +8=l_rreg, +16=l_radd, +24=l_rop
    ldr x4, [x28, sapphire.ST_EV_RSYM]
    ldr x5, [x28, sapphire.ST_EV_RREG]
    ldr x6, [x28, sapphire.ST_EV_RADD]
    ldr x7, [x28, sapphire.ST_EV_ROP]
    stp x4, x5, [sp, -32]!
    stp x6, x7, [sp, 16]
    ldr x0, [x19, sapphire.EX_B]
    bl eval
    cbz x3, .bin_fail_pop
    mov x23, x0                 // r.lo
    mov x24, x1                 // r.hi
    mov x25, x2                 // r.flags
    // Right reloc state is currently in ST_EV_R*; load left into x10..x13 and pop
    ldp x10, x11, [sp]          // l_rsym, l_rreg
    ldp x12, x13, [sp, 16]      // l_radd, l_rop
    add sp, sp, 32
    ldr x14, [x28, sapphire.ST_EV_RSYM] // r_rsym
    ldr x15, [x28, sapphire.ST_EV_RREG] // r_rreg
    ldr x16, [x28, sapphire.ST_EV_RADD] // r_radd
    ldr x17, [x28, sapphire.ST_EV_ROP]  // r_rop
    bl clear_ev_reloc

    // Combined label_dep | unres flags in x6
    orr x6, x22, x25
    and x6, x6, sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
    ldr x5, [x19, sapphire.EX_OP]

    cmp x5, sapphire.TOK_PLUS
    b.eq .b_add
    cmp x5, sapphire.TOK_MINUS
    b.eq .b_sub
    cmp x5, sapphire.TOK_STAR
    b.eq .b_mul
    cmp x5, sapphire.TOK_SHL
    b.eq .b_shl
    cmp x5, sapphire.TOK_SHR
    b.eq .b_shr
    cmp x5, sapphire.TOK_AMP
    b.eq .b_and
    cmp x5, sapphire.TOK_CARET
    b.eq .b_xor
    // TOK_PIPE
    orr x0, x20, x23
    orr x1, x21, x24
    mov x2, x6
    b .ret_ok

.bin_fail_pop:
    add sp, sp, 32
    b .fail

.b_add:
    and x7, x22, sapphire.EVF_ADDR
    and x8, x25, sapphire.EVF_ADDR
    and x9, x7, x8
    cbnz x9, .err_add_addr
    // Cannot add two relocatable symbols
    cmp x10, 0
    b.lt .ba_chk_r
    cmp x14, 0
    b.ge .err_add_addr
    str x10, [x28, sapphire.ST_EV_RSYM]
    str x11, [x28, sapphire.ST_EV_RREG]
    add x9, x12, x23
    str x9,  [x28, sapphire.ST_EV_RADD]
    str x13, [x28, sapphire.ST_EV_ROP]
    b .ba_val
.ba_chk_r:
    cmp x14, 0
    b.lt .ba_val
    str x14, [x28, sapphire.ST_EV_RSYM]
    str x15, [x28, sapphire.ST_EV_RREG]
    add x9, x16, x20
    str x9,  [x28, sapphire.ST_EV_RADD]
    str x17, [x28, sapphire.ST_EV_ROP]
.ba_val:
    adds x0, x20, x23
    adc x1, x21, x24
    orr x7, x7, x8
    orr x2, x6, x7
    b .ret_ok
.err_add_addr:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_add_addr
    bl sys.diag_err
    b .fail

.b_sub:
    and x7, x22, sapphire.EVF_ADDR
    and x8, x25, sapphire.EVF_ADDR
    cbnz x7, .sub_l_addr
    cbnz x8, .err_sub_addr
.sub_int:
    subs x0, x20, x23
    sbc x1, x21, x24
    mov x2, x6
    b .ret_ok
.sub_l_addr:
    // Validate reloc subtraction
    cbnz x17, .err_sub_rel
    cmp x10, 0
    b.lt .sub_do_val
    cmp x14, 0
    b.lt .sub_l_rel_int
    // Both relocatable: must share same non-negative region and no reloc op
    cbnz x13, .err_sub_rel
    cmp x11, 0
    b.lt .err_sub_rel
    cmp x11, x15
    b.ne .err_sub_rel
    subs x0, x20, x23
    sbc x1, x21, x24
    mov x2, x6
    b .ret_ok
.sub_l_rel_int:
    cbnz x8, .sub_do_val
    str x10, [x28, sapphire.ST_EV_RSYM]
    str x11, [x28, sapphire.ST_EV_RREG]
    sub x9, x12, x23
    str x9,  [x28, sapphire.ST_EV_RADD]
    str x13, [x28, sapphire.ST_EV_ROP]
.sub_do_val:
    subs x0, x20, x23
    sbc x1, x21, x24
    cbnz x8, .sub_aa            // ADDR - ADDR -> INT
    orr x2, x6, sapphire.EVF_ADDR  // ADDR - INT -> ADDR
    b .ret_ok
.sub_aa:
    // Reject subtracting an external symbol
    cmp x14, 0
    b.lt .sub_aa_ok
    cmp x15, 0
    b.lt .err_sub_rel
.sub_aa_ok:
    mov x2, x6
    b .ret_ok
.err_sub_rel:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_sub_rel
    bl sys.diag_err
    b .fail
.err_sub_addr:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_sub_addr
    bl sys.diag_err
    b .fail

.b_mul:
    orr x7, x22, x25
    tst x7, sapphire.EVF_ADDR
    b.ne .err_mul_addr
    // 128-bit mul: lo = l.lo * r.lo; hi = umulh(l.lo, r.lo) + l.hi*r.lo + l.lo*r.hi
    mul x0, x20, x23
    umulh x1, x20, x23
    madd x1, x21, x23, x1
    madd x1, x20, x24, x1
    mov x2, x6
    b .ret_ok
.err_mul_addr:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_mul_addr
    bl sys.diag_err
    b .fail

.b_shl:
    cmp x24, 0
    b.lt .err_neg_sh
    cbnz x24, .shl_zero
    cmp x23, 128
    b.hs .shl_zero
    cbz x23, .sh_same
    cmp x23, 64
    b.hs .shl_ge64
    lsl x0, x20, x23
    mov x7, 64
    sub x7, x7, x23
    lsr x8, x20, x7
    lsl x1, x21, x23
    orr x1, x1, x8
    mov x2, x6
    b .ret_ok
.shl_ge64:
    sub x7, x23, 64
    mov x0, 0
    lsl x1, x20, x7
    mov x2, x6
    b .ret_ok
.shl_zero:
    mov x0, 0
    mov x1, 0
    mov x2, x6
    b .ret_ok

.b_shr:
    cmp x24, 0
    b.lt .err_neg_sh
    cbnz x24, .shr_all
    cmp x23, 128
    b.hs .shr_all
    cbz x23, .sh_same
    cmp x23, 64
    b.hs .shr_ge64
    lsr x0, x20, x23
    mov x7, 64
    sub x7, x7, x23
    lsl x8, x21, x7
    orr x0, x0, x8
    asr x1, x21, x23
    mov x2, x6
    b .ret_ok
.shr_ge64:
    sub x7, x23, 64
    asr x0, x21, x7
    asr x1, x21, 63
    mov x2, x6
    b .ret_ok
.shr_all:
    asr x1, x21, 63
    mov x0, x1
    mov x2, x6
    b .ret_ok
.sh_same:
    mov x0, x20
    mov x1, x21
    mov x2, x6
    b .ret_ok

.err_neg_sh:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_neg_sh
    bl sys.diag_err
    b .fail

.b_and:
    and x0, x20, x23
    and x1, x21, x24
    mov x2, x6
    b .ret_ok
.b_xor:
    eor x0, x20, x23
    eor x1, x21, x24
    mov x2, x6

.ret_ok:
    mov x3, 1
    b .ret
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

.m_dollar:   byte "'$' cannot be used in a layout expression", 0
.m_neg_addr: byte "cannot negate an address", 0
.m_add_addr: byte "cannot add two addresses", 0
.m_sub_addr: byte "cannot subtract an address from an integer", 0
.m_mul_addr: byte "cannot multiply an address", 0
.m_neg_sh:   byte "shift count must be nonnegative", 0
.m_nest_rel: byte "nested relocation operators are not allowed", 0
.m_rel_sym:  byte "relocation operator requires a symbolic address expression in '--format elf64-obj' mode", 0
.m_sub_rel:  byte "cannot subtract symbols from different sections or external symbols", 0
