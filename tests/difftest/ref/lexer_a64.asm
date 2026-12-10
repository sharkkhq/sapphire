// Spec-compliant lexer (//, /* */, ; error, strings, escapes, chars, 0x/0b/dec, identifiers, .local)

align 4
// tok_ptr(x0=toks, x1=idx) -> x0=&toks[idx]
tok_ptr:
    mov x2, sapphire.TK_SIZE
    madd x0, x1, x2, x0
    ret

// hex_val(w0=ch) -> x0=0..15 or -1
hex_val:
    cmp w0, '0'
    b.lt .bad
    cmp w0, '9'
    b.le .num
    orr w0, w0, 32
    cmp w0, 'a'
    b.lt .bad
    cmp w0, 'f'
    b.gt .bad
    sub w0, w0, 'a'
    add w0, w0, 10
    ret
.num:
    sub w0, w0, '0'
    ret
.bad:
    mov x0, -1
    ret

// parse_escape(x0=src, x1=len, x2=pos_ptr, x3=file, x4=line) -> x0=byte, x1=ok(1/0)
parse_escape:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // src
    mov x20, x1                 // len
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // line

    ldr x5, [x21]
    cmp x5, x20
    b.ge .unterm
    ldrb w6, [x19, x5]
    add x5, x5, 1
    str x5, [x21]

    cmp w6, '\\'
    b.eq .ok_self
    cmp w6, '"'
    b.eq .ok_self
    cmp w6, '\''
    b.eq .ok_self
    cmp w6, 'n'
    b.eq .esc_n
    cmp w6, 'r'
    b.eq .esc_r
    cmp w6, 't'
    b.eq .esc_t
    cmp w6, '0'
    b.eq .esc_0
    cmp w6, 'x'
    b.eq .esc_x

    mov x0, x22
    mov x1, x23
    adr x2, .m_badesc
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
    b .ret

.ok_self:
    mov w0, w6
    mov x1, 1
    b .ret
.esc_n:
    mov x0, 10
    mov x1, 1
    b .ret
.esc_r:
    mov x0, 13
    mov x1, 1
    b .ret
.esc_t:
    mov x0, 9
    mov x1, 1
    b .ret
.esc_0:
    mov x0, 0
    mov x1, 1
    b .ret
.esc_x:
    add x7, x5, 2
    cmp x7, x20
    b.gt .bad_hex
    ldrb w0, [x19, x5]
    bl hex_val
    cmp x0, 0
    b.lt .bad_hex
    mov x24, x0
    ldr x5, [x21]
    add x6, x5, 1
    ldrb w0, [x19, x6]
    bl hex_val
    cmp x0, 0
    b.lt .bad_hex
    lsl x24, x24, 4
    orr x0, x24, x0
    ldr x5, [x21]
    add x5, x5, 2
    str x5, [x21]
    mov x1, 1
    b .ret
.bad_hex:
    mov x0, x22
    mov x1, x23
    adr x2, .m_badhex
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
    b .ret
.unterm:
    mov x0, x22
    mov x1, x23
    adr x2, .m_unterm
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.m_badesc: byte "unknown escape sequence", 0
.m_badhex: byte "invalid hex escape: expected two hex digits after \\x", 0
.m_unterm: byte "unterminated escape sequence", 0

align 4
// lex_source(x0=filename, x1=src, x2=src_len) -> x0=toks_ptr, x1=ntoks
lex_source:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // filename
    mov x20, x1                 // src
    mov x21, x2                 // src_len

    // Allocate token array: at most src_len + 2 tokens (cap = min/reasonable: (src_len + 16) * TK_SIZE)
    add x0, x21, 16
    mov x1, sapphire.TK_SIZE
    mul x0, x0, x1
    bl sys.alloc
    mov x22, x0                 // toks base
    mov x23, 0                  // ntoks
    mov x24, 0                  // i (byte pos)
    mov x25, 1                  // line = 1
    mov x26, 0                  // prev_tok_end_pos (for tight '.' detection)
    mov x27, 0                  // prev_tok_was_ident

.loop:
    cmp x24, x21
    b.ge .eof
    ldrb w0, [x20, x24]

    // Whitespace (space, tab, cr, vt, ff)
    cmp w0, ' '
    b.eq .skip_ws
    cmp w0, 9
    b.eq .skip_ws
    cmp w0, 13
    b.eq .skip_ws
    cmp w0, 11
    b.eq .skip_ws
    cmp w0, 12
    b.eq .skip_ws

    // Newline
    cmp w0, 10
    b.eq .tok_nl

    // Comments: // or /*
    cmp w0, '/'
    b.ne .not_comment
    add x1, x24, 1
    cmp x1, x21
    b.ge .bad_char
    ldrb w2, [x20, x1]
    cmp w2, '/'
    b.eq .line_comment
    cmp w2, '*'
    b.eq .block_comment
    b .bad_char

.skip_ws:
    add x24, x24, 1
    b .loop

.line_comment:
    add x24, x24, 2
    mov x9, x24
.lc_loop:
    cmp x24, x21
    b.ge .lc_end
    ldrb w0, [x20, x24]
    cmp w0, 10
    b.eq .lc_end
    add x24, x24, 1
    b .lc_loop
.lc_end:
    ldr x0, [x28, sapphire.ST_COLLECT_ADV]
    cbz x0, .loop
    // Skip leading spaces/tabs after //
    mov x10, x9
.lc_ws:
    cmp x10, x24
    b.ge .loop
    ldrb w1, [x20, x10]
    cmp w1, ' '
    b.eq .lc_ws_n
    cmp w1, 9
    b.eq .lc_ws_n
    cmp w1, 13
    b.ne .lc_chk
.lc_ws_n:
    add x10, x10, 1
    b .lc_ws
.lc_chk:
    // Capture any comment starting with "advise:<tag>" followed by space or tab
    mov x14, x10                // save start of non-ws comment text
    sub x11, x24, x14
    cmp x11, 9                  // minimum "advise:x "
    b.lt .loop
    adr x12, .s_adv_pfx
    mov x13, 0
.lc_cmp:
    cmp x13, 7
    b.ge .lc_tag
    ldrb w1, [x20, x10]
    ldrb w2, [x12, x13]
    cmp w1, w2
    b.ne .loop
    add x10, x10, 1
    add x13, x13, 1
    b .lc_cmp
.lc_tag:
    mov x13, 0
.lc_tag_lp:
    cmp x10, x24
    b.ge .loop
    ldrb w1, [x20, x10]
    cmp w1, ' '
    b.eq .lc_tag_end
    cmp w1, 9
    b.eq .lc_tag_end
    add x10, x10, 1
    add x13, x13, 1
    b .lc_tag_lp
.lc_tag_end:
    cbz x13, .loop
.lc_rec:
    add x0, x20, x9
    sub x1, x24, x9
    bl sys.strndup
    mov x9, x0                  // dup comment text
    ldr x1, [x28, sapphire.ST_ADV_IGNORES]
    cbnz x1, .lc_have_arr
    mov x0, 4096 * sapphire.AI_IGN_SIZE
    bl sys.alloc
    mov x1, x0
    str x1, [x28, sapphire.ST_ADV_IGNORES]
.lc_have_arr:
    ldr x2, [x28, sapphire.ST_ADV_IGNORE_LEN]
    cmp x2, 4096
    b.ge .loop
    mov x3, sapphire.AI_IGN_SIZE
    madd x4, x2, x3, x1
    str x19, [x4, sapphire.AI_IGN_FILE]
    str x25, [x4, sapphire.AI_IGN_LINE]
    str x9,  [x4, sapphire.AI_IGN_TEXT]
    add x2, x2, 1
    str x2, [x28, sapphire.ST_ADV_IGNORE_LEN]
    b .loop
.s_adv_pfx: byte "advise:", 0
align 4

.block_comment:
    mov x9, x25                 // open_line
    add x24, x24, 2
.bc_loop:
    add x1, x24, 1
    cmp x1, x21
    b.ge .bc_unterm
    ldrb w2, [x20, x24]
    ldrb w3, [x20, x1]
    cmp w2, '*'
    b.ne .bc_nl
    cmp w3, '/'
    b.ne .bc_nl
    add x24, x24, 2
    b .loop
.bc_nl:
    cmp w2, 10
    b.ne .bc_nx
    add x25, x25, 1
.bc_nx:
    add x24, x24, 1
    b .bc_loop
.bc_unterm:
    mov x0, x19
    mov x1, x9
    adr x2, .m_unterm_bc
    bl sys.diag_err
    b .eof

.tok_nl:
    mov x0, sapphire.TOK_NEWLINE
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 1
    add x25, x25, 1
    b .loop

.not_comment:
    // Bare semicolon is a syntax error
    cmp w0, ';'
    b.eq .bad_semi

    // String literal
    cmp w0, '"'
    b.eq .do_string

    // Character literal
    cmp w0, '\''
    b.eq .do_char

    // Number
    cmp w0, '0'
    b.lt .not_num
    cmp w0, '9'
    b.le .do_number
.not_num:
    // Identifier
    mov w9, w0
    bl sys.is_ident_start
    cbnz x0, .do_ident
    mov w0, w9

    // Dot: standalone '.' if tightly after IDENT or next char isn't ident_start, else '.local'
    cmp w0, '.'
    b.eq .do_dot

    // Multi-char operators: <<=, <<, <=, <, >>=, >>, >=, >, ==, ~=, +=, -=, &=, |=
    cmp w0, '<'
    b.ne .chk_shr
    add x1, x24, 1
    cmp x1, x21
    b.ge .emit_lt
    ldrb w2, [x20, x1]
    cmp w2, '<'
    b.eq .is_shl
    cmp w2, '='
    b.ne .emit_lt
    mov x0, sapphire.TOK_LE
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop
.is_shl:
    add x1, x24, 2
    cmp x1, x21
    b.ge .emit_shl
    ldrb w2, [x20, x1]
    cmp w2, '='
    b.ne .emit_shl
    mov x0, sapphire.TOK_SHLEQ
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 3
    b .loop
.emit_shl:
    mov x0, sapphire.TOK_SHL
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop
.emit_lt:
    mov x0, sapphire.TOK_LT
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 1
    b .loop

.chk_shr:
    cmp w0, '>'
    b.ne .chk_eqeq
    add x1, x24, 1
    cmp x1, x21
    b.ge .emit_gt
    ldrb w2, [x20, x1]
    cmp w2, '>'
    b.eq .is_shr
    cmp w2, '='
    b.ne .emit_gt
    mov x0, sapphire.TOK_GE
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop
.is_shr:
    add x1, x24, 2
    cmp x1, x21
    b.ge .emit_shr
    ldrb w2, [x20, x1]
    cmp w2, '>'
    b.ne .is_shr_eq
    add x1, x24, 3
    cmp x1, x21
    b.ge .emit_shr
    ldrb w2, [x20, x1]
    cmp w2, '='
    b.ne .emit_shr
    mov x0, sapphire.TOK_ASHREQ
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 4
    b .loop
.is_shr_eq:
    cmp w2, '='
    b.ne .emit_shr
    mov x0, sapphire.TOK_SHREQ
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 3
    b .loop
.emit_shr:
    mov x0, sapphire.TOK_SHR
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop
.emit_gt:
    mov x0, sapphire.TOK_GT
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 1
    b .loop

.chk_eqeq:
    cmp w0, '='
    b.ne .chk_neq
    add x1, x24, 1
    cmp x1, x21
    b.ge .chk_punct
    ldrb w2, [x20, x1]
    cmp w2, '='
    b.ne .chk_punct
    mov x0, sapphire.TOK_EQEQ
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop

.chk_neq:
    cmp w0, '~'
    b.ne .chk_comp_eq
    add x1, x24, 1
    cmp x1, x21
    b.ge .chk_punct
    ldrb w2, [x20, x1]
    cmp w2, '='
    b.ne .chk_punct
    mov x0, sapphire.TOK_NEQ
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop

.chk_comp_eq:
    add x1, x24, 1
    cmp x1, x21
    b.ge .chk_punct
    ldrb w2, [x20, x1]
    cmp w2, '='
    b.ne .chk_punct
    cmp w0, '+'
    b.eq .is_peq
    cmp w0, '-'
    b.eq .is_meq
    cmp w0, '*'
    b.eq .is_seq
    cmp w0, '&'
    b.eq .is_aeq
    cmp w0, '|'
    b.ne .chk_punct
    mov x0, sapphire.TOK_PIPEEQ
    b .emit_eq2
.is_peq:
    mov x0, sapphire.TOK_PLUSEQ
    b .emit_eq2
.is_meq:
    mov x0, sapphire.TOK_MINUSEQ
    b .emit_eq2
.is_seq:
    mov x0, sapphire.TOK_STAREQ
    b .emit_eq2
.is_aeq:
    mov x0, sapphire.TOK_AMPEQ
.emit_eq2:
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 2
    b .loop

.chk_punct:
    mov x10, 0
    cmp w0, '$'
    b.ne .p1
    mov x10, sapphire.TOK_DOLLAR
    b .emit_punct
.p1: cmp w0, ':'
    b.ne .p2
    mov x10, sapphire.TOK_COLON
    b .emit_punct
.p2: cmp w0, ','
    b.ne .p3
    mov x10, sapphire.TOK_COMMA
    b .emit_punct
.p3: cmp w0, '['
    b.ne .p4
    mov x10, sapphire.TOK_LBRACKET
    b .emit_punct
.p4: cmp w0, ']'
    b.ne .p5
    mov x10, sapphire.TOK_RBRACKET
    b .emit_punct
.p5: cmp w0, '('
    b.ne .p6
    mov x10, sapphire.TOK_LPAREN
    b .emit_punct
.p6: cmp w0, ')'
    b.ne .p7
    mov x10, sapphire.TOK_RPAREN
    b .emit_punct
.p7: cmp w0, '+'
    b.ne .p8
    mov x10, sapphire.TOK_PLUS
    b .emit_punct
.p8: cmp w0, '-'
    b.ne .p9
    mov x10, sapphire.TOK_MINUS
    b .emit_punct
.p9: cmp w0, '*'
    b.ne .p10
    mov x10, sapphire.TOK_STAR
    b .emit_punct
.p10: cmp w0, '~'
    b.ne .p11
    mov x10, sapphire.TOK_TILDE
    b .emit_punct
.p11: cmp w0, '&'
    b.ne .p12
    mov x10, sapphire.TOK_AMP
    b .emit_punct
.p12: cmp w0, '^'
    b.ne .p13
    mov x10, sapphire.TOK_CARET
    b .emit_punct
.p13: cmp w0, '|'
    b.ne .p14
    mov x10, sapphire.TOK_PIPE
    b .emit_punct
.p14: cmp w0, '='
    b.ne .p15
    mov x10, sapphire.TOK_EQ
    b .emit_punct
.p15: cmp w0, '#'
    b.ne .p16
    mov x10, sapphire.TOK_HASH
    b .emit_punct
.p16: cmp w0, '!'
    b.ne .p17
    mov x10, sapphire.TOK_BANG
    b .emit_punct
.p17: cmp w0, '@'
    b.ne .p18
    mov x10, sapphire.TOK_AT
    b .emit_punct
.p18: cmp w0, '{'
    b.ne .p19
    mov x10, sapphire.TOK_LBRACE
    b .emit_punct
.p19: cmp w0, '}'
    b.ne .bad_char
    mov x10, sapphire.TOK_RBRACE
.emit_punct:
    mov x0, x10
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    add x24, x24, 1
    b .loop

.bad_semi:
    mov x0, x19
    mov x1, x25
    adr x2, .m_semi
    bl sys.diag_err
    add x24, x24, 1
    b .loop

.bad_char:
    mov x0, x19
    mov x1, x25
    adr x2, .m_badch
    bl sys.diag_err
    add x24, x24, 1
    b .loop

// ---- String Literal ----
.do_string:
    add x24, x24, 1
    // Temp buffer in ST_TMP_BUF (up to 4095 bytes)
    ldr x10, [x28, sapphire.ST_TMP_BUF]
    mov x11, 0                  // slen
.str_loop:
    cmp x24, x21
    b.ge .str_unterm
    ldrb w0, [x20, x24]
    cmp w0, '"'
    b.eq .str_done
    cmp w0, 10
    b.eq .str_unterm
    cmp w0, 13
    b.eq .str_unterm
    cmp w0, '\\'
    b.eq .str_esc
    strb w0, [x10, x11]
    add x11, x11, 1
    add x24, x24, 1
    b .str_loop
.str_esc:
    add x24, x24, 1
    stp x10, x11, [sp, -32]!
    str x24, [sp, 16]
    mov x0, x20
    mov x1, x21
    add x2, sp, 16
    mov x3, x19
    mov x4, x25
    bl parse_escape
    ldr x24, [sp, 16]
    ldp x10, x11, [sp], 32
    cbz x1, .str_loop
    strb w0, [x10, x11]
    add x11, x11, 1
    b .str_loop
.str_done:
    add x24, x24, 1
    stp x10, x11, [sp, -16]!
    mov x0, x10
    mov x1, x11
    bl sys.strndup
    ldp x10, x11, [sp], 16
    mov x1, x0
    mov x2, x11
    mov x3, 0
    mov x0, sapphire.TOK_STRING
    bl .push_tok
    mov x27, 0
    b .loop
.str_unterm:
    mov x0, x19
    mov x1, x25
    adr x2, .m_unterm_str
    bl sys.diag_err
    b .loop

// ---- Char Literal ----
.do_char:
    add x24, x24, 1
    cmp x24, x21
    b.ge .ch_unterm
    ldrb w0, [x20, x24]
    cmp w0, 10
    b.eq .ch_unterm
    cmp w0, '\''
    b.eq .ch_empty
    cmp w0, '\\'
    b.eq .ch_esc
    mov x10, x0
    add x24, x24, 1
    b .ch_close
.ch_esc:
    add x24, x24, 1
    str x24, [sp, -16]!
    mov x0, x20
    mov x1, x21
    mov x2, sp
    mov x3, x19
    mov x4, x25
    bl parse_escape
    ldr x24, [sp], 16
    mov x10, x0
    cbz x1, .ch_skip
.ch_close:
    cmp x24, x21
    b.ge .ch_badlen
    ldrb w0, [x20, x24]
    cmp w0, '\''
    b.ne .ch_badlen
    add x24, x24, 1
    mov x0, sapphire.TOK_INT
    mov x1, 0
    mov x2, x10
    mov x3, 0
    bl .push_tok
    mov x27, 0
    b .loop
.ch_empty:
    add x24, x24, 1
    mov x0, x19
    mov x1, x25
    adr x2, .m_empty_ch
    bl sys.diag_err
    b .loop
.ch_badlen:
    mov x0, x19
    mov x1, x25
    adr x2, .m_bad_ch
    bl sys.diag_err
.ch_skip:
    cmp x24, x21
    b.ge .loop
    ldrb w0, [x20, x24]
    cmp w0, 10
    b.eq .loop
    add x24, x24, 1
    cmp w0, '\''
    b.ne .ch_skip
    b .loop
.ch_unterm:
    mov x0, x19
    mov x1, x25
    adr x2, .m_unterm_ch
    bl sys.diag_err
    b .loop

// ---- Number Literal (128-bit lo=x10, hi=x11), Float Literal, or Vector Suffix (v0.16b) ----
.do_number:
    // 1. Check AArch64 vector arrangement suffix tightly after '.' (e.g. v0.16b, v1.4s)
    cmp x27, 2
    b.ne .num_chk_hexflt
    cmp x26, x24
    b.ne .num_chk_hexflt
    mov x10, x24
.vec_suf_dig:
    cmp x10, x21
    b.ge .num_chk_hexflt
    ldrb w0, [x20, x10]
    cmp w0, '0'
    b.lt .vec_suf_chk
    cmp w0, '9'
    b.gt .vec_suf_chk
    add x10, x10, 1
    b .vec_suf_dig
.vec_suf_chk:
    str x10, [sp, -16]!
    bl sys.is_ident_start
    ldr x10, [sp], 16
    cbz x0, .num_chk_hexflt
    // Lex entire arrangement suffix (e.g. "16b") as TOK_IDENT
    mov x10, x24
.vec_suf_id:
    cmp x24, x21
    b.ge .vec_suf_done
    ldrb w0, [x20, x24]
    str x10, [sp, -16]!
    bl sys.is_ident_char
    ldr x10, [sp], 16
    cbz x0, .vec_suf_done
    add x24, x24, 1
    b .vec_suf_id
.vec_suf_done:
    add x0, x20, x10
    sub x1, x24, x10
    bl sys.strndup
    mov x1, x0
    mov x0, sapphire.TOK_IDENT
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x26, x24
    mov x27, 1
    b .loop

.num_chk_hexflt:
    // 2. Check hex float literal: 0x... with '.' (not '..') or 'p'/'P'
    ldrb w0, [x20, x24]
    cmp w0, '0'
    b.ne .num_chk_decflt
    add x1, x24, 1
    cmp x1, x21
    b.ge .num_chk_decflt
    ldrb w2, [x20, x1]
    orr w3, w2, 32
    cmp w3, 'x'
    b.ne .num_chk_decflt
    add x10, x24, 2             // k
    mov x11, 0                  // has_dot
    mov x12, 0                  // has_p
.hf_d1:
    cmp x10, x21
    b.ge .hf_chk_p
    ldrb w0, [x20, x10]
    bl hex_val
    cmp x0, 0
    b.lt .hf_chk_dot
    add x10, x10, 1
    b .hf_d1
.hf_chk_dot:
    ldrb w0, [x20, x10]
    cmp w0, '.'
    b.ne .hf_chk_p
    add x1, x10, 1
    cmp x1, x21
    b.ge .hf_dot_ok
    ldrb w2, [x20, x1]
    cmp w2, '.'
    b.eq .hf_chk_p
.hf_dot_ok:
    mov x11, 1
    add x10, x10, 1
.hf_d2:
    cmp x10, x21
    b.ge .hf_chk_p
    ldrb w0, [x20, x10]
    bl hex_val
    cmp x0, 0
    b.lt .hf_chk_p
    add x10, x10, 1
    b .hf_d2
.hf_chk_p:
    cmp x10, x21
    b.ge .hf_decide
    ldrb w0, [x20, x10]
    orr w0, w0, 32
    cmp w0, 'p'
    b.ne .hf_decide
    mov x12, 1
    add x10, x10, 1
    cmp x10, x21
    b.ge .hf_decide
    ldrb w0, [x20, x10]
    cmp w0, '+'
    b.eq .hf_psgn
    cmp w0, '-'
    b.ne .hf_pdig
.hf_psgn:
    add x10, x10, 1
.hf_pdig:
    cmp x10, x21
    b.ge .hf_decide
    ldrb w0, [x20, x10]
    cmp w0, '0'
    b.lt .hf_decide
    cmp w0, '9'
    b.gt .hf_decide
    add x10, x10, 1
    b .hf_pdig
.hf_decide:
    orr x0, x11, x12
    cbz x0, .num_int_start
    // Emit TOK_FLOAT (validate via fp.parse_float_bits)
    stp x10, x12, [sp, -16]!
    add x0, x20, x24
    sub x1, x10, x24
    bl sys.strndup
    mov x13, x0                 // raw string
    ldp x10, x12, [sp], 16
    mov x24, x10
    cbz x12, .hf_bad
    stp x13, xzr, [sp, -16]!
    mov x0, x13
    mov x1, 0                   // f64
    bl ieee.parse_float_bits
    mov x14, x0                 // f64_bits
    mov x15, x1                 // ok
    ldp x13, xzr, [sp], 16
    cbz x15, .hf_bad
    mov x0, sapphire.TOK_FLOAT
    mov x1, x13
    mov x2, x14                 // TK_LO = f64_bits
    mov x3, 0
    bl .push_tok
    mov x27, 0
    b .loop
.hf_bad:
    mov x0, x19
    mov x1, x25
    adr x2, .m_badnum
    bl sys.diag_err
    mov x27, 0
    b .loop

.num_chk_decflt:
    // 3. Check decimal float literal (skip if 0x/0b)
    ldrb w0, [x20, x24]
    cmp w0, '0'
    b.ne .df_scan
    add x1, x24, 1
    cmp x1, x21
    b.ge .df_scan
    ldrb w2, [x20, x1]
    orr w3, w2, 32
    cmp w3, 'x'
    b.eq .num_int_start
    cmp w3, 'b'
    b.eq .num_int_start
.df_scan:
    mov x10, x24                // k
    mov x11, 0                  // is_flt
.df_d1:
    cmp x10, x21
    b.ge .df_decide
    ldrb w0, [x20, x10]
    cmp w0, '0'
    b.lt .df_chk_dot
    cmp w0, '9'
    b.gt .df_chk_dot
    add x10, x10, 1
    b .df_d1
.df_chk_dot:
    cmp w0, '.'
    b.ne .df_chk_e
    add x1, x10, 1
    cmp x1, x21
    b.ge .df_chk_e
    ldrb w2, [x20, x1]
    cmp w2, '0'
    b.lt .df_chk_e
    cmp w2, '9'
    b.gt .df_chk_e
    mov x11, 1
    add x10, x10, 1
.df_d2:
    cmp x10, x21
    b.ge .df_chk_e
    ldrb w0, [x20, x10]
    cmp w0, '0'
    b.lt .df_chk_e
    cmp w0, '9'
    b.gt .df_chk_e
    add x10, x10, 1
    b .df_d2
.df_chk_e:
    cmp x10, x21
    b.ge .df_decide
    ldrb w0, [x20, x10]
    orr w0, w0, 32
    cmp w0, 'e'
    b.ne .df_decide
    add x12, x10, 1             // ek
    cmp x12, x21
    b.ge .df_decide
    ldrb w0, [x20, x12]
    cmp w0, '+'
    b.eq .df_esgn
    cmp w0, '-'
    b.ne .df_echk
.df_esgn:
    add x12, x12, 1
.df_echk:
    cmp x12, x21
    b.ge .df_decide
    ldrb w0, [x20, x12]
    cmp w0, '0'
    b.lt .df_decide
    cmp w0, '9'
    b.gt .df_decide
    mov x11, 1
    mov x10, x12
.df_edig:
    cmp x10, x21
    b.ge .df_decide
    ldrb w0, [x20, x10]
    cmp w0, '0'
    b.lt .df_decide
    cmp w0, '9'
    b.gt .df_decide
    add x10, x10, 1
    b .df_edig
.df_decide:
    cbz x11, .num_int_start
    str x10, [sp, -16]!
    add x0, x20, x24
    sub x1, x10, x24
    bl sys.strndup
    mov x13, x0
    ldr x10, [sp], 16
    mov x24, x10
    str x13, [sp, -16]!
    mov x0, x13
    mov x1, 0                   // f64
    bl ieee.parse_float_bits
    mov x14, x0
    mov x15, x1
    ldr x13, [sp], 16
    cbz x15, .hf_bad
    mov x0, sapphire.TOK_FLOAT
    mov x1, x13
    mov x2, x14                 // TK_LO = f64_bits
    mov x3, 0
    bl .push_tok
    mov x27, 0
    b .loop

.num_int_start:
    mov x10, 0                  // lo
    mov x11, 0                  // hi
    mov x12, 0                  // bad flag
    ldrb w0, [x20, x24]
    cmp w0, '0'
    b.ne .num_dec
    add x1, x24, 1
    cmp x1, x21
    b.ge .num_dec
    ldrb w2, [x20, x1]
    orr w3, w2, 32
    cmp w3, 'x'
    b.eq .num_hex
    cmp w3, 'b'
    b.eq .num_bin

.num_dec:
    cmp x24, x21
    b.ge .num_emit
    ldrb w0, [x20, x24]
    stp x10, x11, [sp, -32]!
    str x12, [sp, 16]
    mov w13, w0
    bl sys.is_ident_char
    ldr x12, [sp, 16]
    ldp x10, x11, [sp], 32
    cbz x0, .num_emit
    cmp w13, '0'
    b.lt .num_dec_bad
    cmp w13, '9'
    b.gt .num_dec_bad
    // (x10,x11) = (x10,x11)*10 + digit
    mov x14, 10
    umulh x15, x10, x14
    mul x10, x10, x14
    madd x11, x11, x14, x15
    sub w13, w13, '0'
    adds x10, x10, x13
    adc x11, x11, xzr
    add x24, x24, 1
    b .num_dec
.num_dec_bad:
    mov x12, 1
    add x24, x24, 1
    b .num_dec

.num_hex:
    add x24, x24, 2
    mov x14, 0                  // digit count
.num_hex_loop:
    cmp x24, x21
    b.ge .num_hex_end
    ldrb w0, [x20, x24]
    stp x10, x11, [sp, -32]!
    stp x12, x14, [sp, 16]
    mov w13, w0
    bl sys.is_ident_char
    ldp x12, x14, [sp, 16]
    ldp x10, x11, [sp], 32
    cbz x0, .num_hex_end
    mov w0, w13
    bl hex_val
    cmp x0, 0
    b.lt .num_hex_bad
    // shift left 4 in 128-bit
    lsr x15, x10, 60
    lsl x11, x11, 4
    orr x11, x11, x15
    lsl x10, x10, 4
    orr x10, x10, x0
    add x14, x14, 1
    add x24, x24, 1
    b .num_hex_loop
.num_hex_bad:
    mov x12, 1
    add x14, x14, 1
    add x24, x24, 1
    b .num_hex_loop
.num_hex_end:
    cbnz x14, .num_emit
    mov x12, 1
    b .num_emit

.num_bin:
    add x24, x24, 2
    mov x14, 0
.num_bin_loop:
    cmp x24, x21
    b.ge .num_bin_end
    ldrb w0, [x20, x24]
    stp x10, x11, [sp, -32]!
    stp x12, x14, [sp, 16]
    mov w13, w0
    bl sys.is_ident_char
    ldp x12, x14, [sp, 16]
    ldp x10, x11, [sp], 32
    cbz x0, .num_bin_end
    cmp w13, '0'
    b.eq .num_bin_ok
    cmp w13, '1'
    b.ne .num_bin_bad
.num_bin_ok:
    sub w13, w13, '0'
    lsr x15, x10, 63
    lsl x11, x11, 1
    orr x11, x11, x15
    lsl x10, x10, 1
    orr x10, x10, x13
    add x14, x14, 1
    add x24, x24, 1
    b .num_bin_loop
.num_bin_bad:
    mov x12, 1
    add x14, x14, 1
    add x24, x24, 1
    b .num_bin_loop
.num_bin_end:
    cbnz x14, .num_emit
    mov x12, 1

.num_emit:
    cbz x12, .num_push
    mov x0, x19
    mov x1, x25
    adr x2, .m_badnum
    bl sys.diag_err
    b .loop
.num_push:
    mov x0, sapphire.TOK_INT
    mov x1, 0
    mov x2, x10
    mov x3, x11
    bl .push_tok
    mov x27, 0
    b .loop

// ---- Identifier ----
.do_ident:
    mov x10, x24                // start
.id_loop:
    cmp x24, x21
    b.ge .id_done
    ldrb w0, [x20, x24]
    str x10, [sp, -16]!
    bl sys.is_ident_char
    ldr x10, [sp], 16
    cbz x0, .id_done
    add x24, x24, 1
    b .id_loop
.id_done:
    add x0, x20, x10
    sub x1, x24, x10
    bl sys.strndup
    mov x1, x0
    mov x0, sapphire.TOK_IDENT
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x26, x24                // end pos
    mov x27, 1                  // prev was ident
    b .loop

// ---- Dot / Dot-local ----
.do_dot:
    cmp x27, 1
    b.ne .chk_local
    cmp x26, x24
    b.eq .standalone_dot
.chk_local:
    add x1, x24, 1
    cmp x1, x21
    b.ge .standalone_dot
    ldrb w0, [x20, x1]
    bl sys.is_ident_start
    cbz x0, .standalone_dot
    mov x10, x24
    add x24, x24, 1
.dl_loop:
    cmp x24, x21
    b.ge .dl_done
    ldrb w0, [x20, x24]
    str x10, [sp, -16]!
    bl sys.is_ident_char
    ldr x10, [sp], 16
    cbz x0, .dl_done
    add x24, x24, 1
    b .dl_loop
.dl_done:
    add x0, x20, x10
    sub x1, x24, x10
    bl sys.strndup
    mov x1, x0
    mov x0, sapphire.TOK_DOT_IDENT
    mov x2, 0
    mov x3, 0
    bl .push_tok
    mov x27, 0
    b .loop

.standalone_dot:
    mov x0, sapphire.TOK_DOT
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok
    add x24, x24, 1
    mov x26, x24                // end pos of '.'
    mov x27, 2                  // prev was dot (for v0.16b detection)
    b .loop

// Helper: .push_tok(x0=kind, x1=text, x2=lo, x3=hi)
.push_tok:
    mov x4, sapphire.TK_SIZE
    madd x4, x23, x4, x22
    str x0, [x4, sapphire.TK_KIND]
    str x25, [x4, sapphire.TK_LINE]
    str x1, [x4, sapphire.TK_TEXT]
    str x2, [x4, sapphire.TK_LO]
    str x3, [x4, sapphire.TK_HI]
    add x23, x23, 1
    ret

.eof:
    mov x0, sapphire.TOK_EOF
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl .push_tok

    mov x0, x22
    mov x1, x23
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.m_unterm_bc:  byte "unterminated block comment", 0
.m_semi:       byte "unexpected ';' (use '//' or '/* ... */' for comments)", 0
.m_badch:      byte "unexpected character", 0
.m_unterm_str: byte "unterminated string literal", 0
.m_unterm_ch:  byte "unterminated character literal", 0
.m_empty_ch:   byte "empty character literal", 0
.m_bad_ch:     byte "character literal must denote exactly one byte", 0
.m_badnum:     byte "invalid numeric literal", 0
