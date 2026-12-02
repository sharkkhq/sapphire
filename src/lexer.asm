// Spec-compliant lexer (//, /* */, ; error, strings, escapes, chars, 0x/0b/dec, identifiers, .local)

contract tok_ptr
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, flags
    stack_max 0
    stack_net 0
end
contract hex_val
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end
if_arch aarch64
    contract parse_escape
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 256
        stack_net 0
    end
    contract lex_source
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 832
        stack_net 0
    end
elseif_arch x86
    contract parse_escape
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 256
        stack_net 0
    end
    contract lex_source
        inputs    abi.arg0, abi.arg1, abi.arg2, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 832
        stack_net 0
    end
end

align 4
// tok_ptr(arg0=toks, arg1=idx) -> ret0=&toks[idx]
tok_ptr:
    do portable
        let toks @ abi.arg0, idx @ abi.arg1, off @ abi.arg2, res @ abi.ret0
        off = kyogre.TK_SIZE
        off *= idx
        off += toks
        res = off
        ret
    end

// hex_val(arg0=ch) -> ret0=0..15 or -1
hex_val:
    do portable
        let chr @ abi.arg0, res @ abi.ret0
        if_abi sysv_x64
            mov @res:32, @chr:32
        end
        if res:32 <s '0' then
            res = -1
            ret
        end
        if res:32 <=s '9' then
            res:32 -= '0'
            ret
        end
        res:32 |= 32
        if res:32 <s 'a' then
            res = -1
            ret
        end
        if res:32 >s 'f' then
            res = -1
            ret
        end
        res:32 -= 'a'
        res:32 += 10
        ret
    end

// parse_escape(arg0=src, arg1=len, arg2=pos_ptr, arg3=file, arg4=line) -> ret0=byte, ret1=ok(1/0)
parse_escape:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let t0 @ abi.arg5, t1 @ abi.t0, t2 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, slen @ abi.s1, pptr @ abi.s2, file @ abi.s3, line @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(hi_nib: u64), align 16
            src = a0
            slen = a1
            pptr = a2
            file = a3
            line = a4

            t0 = mem64[pptr]
            if t0 >=s slen then
                a0 = file
                a1 = line
                addr.near @a2, .m_unterm
                invoke sys.diag_err
                r0 = 0
                r1 = 0
                goto .ret
            end
            t1 = mem8[src + t0]
            t0 += 1
            mem64[pptr] = t0

            if t1:32 == '\\' then
                goto .ok_self
            end
            if t1:32 == '"' then
                goto .ok_self
            end
            if t1:32 == '\'' then
                goto .ok_self
            end
            if t1:32 == 'n' then
                r0 = 10
                r1 = 1
                goto .ret
            end
            if t1:32 == 'r' then
                r0 = 13
                r1 = 1
                goto .ret
            end
            if t1:32 == 't' then
                r0 = 9
                r1 = 1
                goto .ret
            end
            if t1:32 == '0' then
                r0 = 0
                r1 = 1
                goto .ret
            end
            if t1:32 == 'x' then
                t2 = t0
                t2 += 2
                if t2 >s slen then
                    goto .bad_hex
                end
                a0 = mem8[src + t0]
                invoke hex_val
                if r0 <s 0 then
                    goto .bad_hex
                end
                mem64[stack + frame.hi_nib] = r0
                t0 = mem64[pptr]
                t1 = t0
                t1 += 1
                a0 = mem8[src + t1]
                invoke hex_val
                if r0 <s 0 then
                    goto .bad_hex
                end
                t1 = mem64[stack + frame.hi_nib]
                t1 <<= 4
                t1 |= r0
                t0 = mem64[pptr]
                t0 += 2
                mem64[pptr] = t0
                r0 = t1
                r1 = 1
                goto .ret
            end

            a0 = file
            a1 = line
            addr.near @a2, .m_badesc
            invoke sys.diag_err
            r0 = 0
            r1 = 0
            goto .ret

        .ok_self:
            r0:32 = t1:32
            r1 = 1
            goto .ret
        .bad_hex:
            a0 = file
            a1 = line
            addr.near @a2, .m_badhex
            invoke sys.diag_err
            r0 = 0
            r1 = 0
        .ret:
        end
        ret
    end
.m_badesc: byte "unknown escape sequence", 0
.m_badhex: byte "invalid hex escape: expected two hex digits after \\x", 0
.m_unterm: byte "unterminated escape sequence", 0

align 4
// lex_source(arg0=filename, arg1=src, arg2=src_len) -> ret0=toks_ptr, ret1=ntoks
lex_source:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, toks @ abi.s3, ntoks @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_file: u64, sp_line: u64, sp_prev_end: u64, sp_prev_kind: u64, sp_esc_pos: u64, sp_t0: u64, sp_t1: u64), align 16
            mem64[stack + frame.sp_file] = a0
            src = a1
            slen = a2

            // Allocate token array: (src_len + 16) * TK_SIZE
            a0 = slen
            a0 += 16
            a1 = kyogre.TK_SIZE
            a0 *= a1
            invoke sys.alloc
            toks = r0
            ntoks = 0
            pos = 0
            t0 = 1
            mem64[stack + frame.sp_line] = t0
            t0 = 0
            mem64[stack + frame.sp_prev_end] = t0
            mem64[stack + frame.sp_prev_kind] = t0

        .loop:
            if pos >=s slen then
                goto .eof
            end
            a0 = mem8[src + pos]

            // Whitespace (space, tab, cr, vt, ff)
            if a0:32 == ' ' then
                pos += 1
                goto .loop
            end
            if a0:32 == 9 then
                pos += 1
                goto .loop
            end
            if a0:32 == 13 then
                pos += 1
                goto .loop
            end
            if a0:32 == 11 then
                pos += 1
                goto .loop
            end
            if a0:32 == 12 then
                pos += 1
                goto .loop
            end

            // Newline
            if a0:32 == 10 then
                a4 = kyogre.TK_SIZE
                a4 *= ntoks
                a4 += toks
                t0 = kyogre.TOK_NEWLINE
                mem64[a4 + kyogre.TK_KIND] = t0
                t1 = mem64[stack + frame.sp_line]
                mem64[a4 + kyogre.TK_LINE] = t1
                t0 = 0
                mem64[a4 + kyogre.TK_TEXT] = t0
                mem64[a4 + kyogre.TK_LO] = t0
                mem64[a4 + kyogre.TK_HI] = t0
                ntoks += 1
                mem64[stack + frame.sp_prev_kind] = t0
                pos += 1
                t1 += 1
                mem64[stack + frame.sp_line] = t1
                goto .loop
            end

            // Comments: // or /*
            if a0:32 == '/' then
                a1 = pos
                a1 += 1
                if a1 >=s slen then
                    goto .bad_char
                end
                a2 = mem8[src + a1]
                if a2:32 == '/' then
                    goto .line_comment
                end
                if a2:32 == '*' then
                    goto .block_comment
                end
                goto .bad_char
            end

            // Bare semicolon is a syntax error
            if a0:32 == ';' then
                a0 = mem64[stack + frame.sp_file]
                a1 = mem64[stack + frame.sp_line]
                addr.near @a2, .m_semi
                invoke sys.diag_err
                pos += 1
                goto .loop
            end

            // String literal
            if a0:32 == '"' then
                goto .do_string
            end

            // Character literal
            if a0:32 == '\'' then
                goto .do_char
            end

            // Number
            if a0:32 >=s '0' then
                if a0:32 <=s '9' then
                    goto .do_number
                end
            end

            // Identifier
            t0:32 = a0:32
            invoke sys.is_ident_start
            if r0 ~= 0 then
                goto .do_ident
            end
            a0:32 = t0:32

            // Dot: standalone '.' if tightly after IDENT or next char isn't ident_start, else '.local'
            if a0:32 == '.' then
                goto .do_dot
            end

            // Multi-char operators: <<=, <<, <=, <, >>=, >>, >=, >, >>>=, ==, ~=, +=, -=, *=, &=, |=
            if a0:32 == '<' then
                a1 = pos
                a1 += 1
                if a1 >=s slen then
                    a0 = kyogre.TOK_LT
                    pos += 1
                    goto .emit_tok_simple
                end
                a2 = mem8[src + a1]
                if a2:32 == '<' then
                    a1 = pos
                    a1 += 2
                    if a1 <s slen then
                        a2 = mem8[src + a1]
                        if a2:32 == '=' then
                            a0 = kyogre.TOK_SHLEQ
                            pos += 3
                            goto .emit_tok_simple
                        end
                    end
                    a0 = kyogre.TOK_SHL
                    pos += 2
                    goto .emit_tok_simple
                end
                if a2:32 == '=' then
                    a0 = kyogre.TOK_LE
                    pos += 2
                    goto .emit_tok_simple
                end
                a0 = kyogre.TOK_LT
                pos += 1
                goto .emit_tok_simple
            end

            if a0:32 == '>' then
                a1 = pos
                a1 += 1
                if a1 >=s slen then
                    a0 = kyogre.TOK_GT
                    pos += 1
                    goto .emit_tok_simple
                end
                a2 = mem8[src + a1]
                if a2:32 == '>' then
                    a1 = pos
                    a1 += 2
                    if a1 <s slen then
                        a2 = mem8[src + a1]
                        if a2:32 == '>' then
                            a1 = pos
                            a1 += 3
                            if a1 <s slen then
                                a2 = mem8[src + a1]
                                if a2:32 == '=' then
                                    a0 = kyogre.TOK_ASHREQ
                                    pos += 4
                                    goto .emit_tok_simple
                                end
                            end
                        elseif a2:32 == '=' then
                            a0 = kyogre.TOK_SHREQ
                            pos += 3
                            goto .emit_tok_simple
                        end
                    end
                    a0 = kyogre.TOK_SHR
                    pos += 2
                    goto .emit_tok_simple
                end
                if a2:32 == '=' then
                    a0 = kyogre.TOK_GE
                    pos += 2
                    goto .emit_tok_simple
                end
                a0 = kyogre.TOK_GT
                pos += 1
                goto .emit_tok_simple
            end

            if a0:32 == '=' then
                a1 = pos
                a1 += 1
                if a1 <s slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '=' then
                        a0 = kyogre.TOK_EQEQ
                        pos += 2
                        goto .emit_tok_simple
                    end
                end
                goto .chk_punct
            end

            if a0:32 == '~' then
                a1 = pos
                a1 += 1
                if a1 <s slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '=' then
                        a0 = kyogre.TOK_NEQ
                        pos += 2
                        goto .emit_tok_simple
                    end
                end
                goto .chk_punct
            end

            // Compound assignment: +=, -=, *=, &=, |=
            a1 = pos
            a1 += 1
            if a1 <s slen then
                a2 = mem8[src + a1]
                if a2:32 == '=' then
                    if a0:32 == '+' then
                        a0 = kyogre.TOK_PLUSEQ
                        pos += 2
                        goto .emit_tok_simple
                    elseif a0:32 == '-' then
                        a0 = kyogre.TOK_MINUSEQ
                        pos += 2
                        goto .emit_tok_simple
                    elseif a0:32 == '*' then
                        a0 = kyogre.TOK_STAREQ
                        pos += 2
                        goto .emit_tok_simple
                    elseif a0:32 == '&' then
                        a0 = kyogre.TOK_AMPEQ
                        pos += 2
                        goto .emit_tok_simple
                    elseif a0:32 == '|' then
                        a0 = kyogre.TOK_PIPEEQ
                        pos += 2
                        goto .emit_tok_simple
                    elseif a0:32 == ':' then
                        a0 = kyogre.TOK_COLONEQ
                        pos += 2
                        goto .emit_tok_simple
                    end
                end
            end

        .chk_punct:
            if a0:32 == '$' then
                a0 = kyogre.TOK_DOLLAR
            elseif a0:32 == ':' then
                a0 = kyogre.TOK_COLON
            elseif a0:32 == ',' then
                a0 = kyogre.TOK_COMMA
            elseif a0:32 == '[' then
                a0 = kyogre.TOK_LBRACKET
            elseif a0:32 == ']' then
                a0 = kyogre.TOK_RBRACKET
            elseif a0:32 == '(' then
                a0 = kyogre.TOK_LPAREN
            elseif a0:32 == ')' then
                a0 = kyogre.TOK_RPAREN
            elseif a0:32 == '+' then
                a0 = kyogre.TOK_PLUS
            elseif a0:32 == '-' then
                a0 = kyogre.TOK_MINUS
            elseif a0:32 == '*' then
                a0 = kyogre.TOK_STAR
            elseif a0:32 == '~' then
                a0 = kyogre.TOK_TILDE
            elseif a0:32 == '&' then
                a0 = kyogre.TOK_AMP
            elseif a0:32 == '^' then
                a0 = kyogre.TOK_CARET
            elseif a0:32 == '|' then
                a0 = kyogre.TOK_PIPE
            elseif a0:32 == '=' then
                a0 = kyogre.TOK_EQ
            elseif a0:32 == '#' then
                a0 = kyogre.TOK_HASH
            elseif a0:32 == '!' then
                a0 = kyogre.TOK_BANG
            elseif a0:32 == '@' then
                a0 = kyogre.TOK_AT
            elseif a0:32 == '{' then
                a0 = kyogre.TOK_LBRACE
            elseif a0:32 == '}' then
                a0 = kyogre.TOK_RBRACE
            else
                goto .bad_char
            end
            pos += 1
            goto .emit_tok_simple

        .bad_char:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_badch
            invoke sys.diag_err
            pos += 1
            goto .loop

        // ---- Line Comment ----
        .line_comment:
            pos += 2
            t0 = pos                // comment start
            while pos <s slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    break
                end
                pos += 1
            end
            a0 = mem64[state + kyogre.ST_COLLECT_ADV]
            if a0 == 0 then
                goto .loop
            end
            // Skip leading spaces/tabs/cr after //
            t1 = t0
            while t1 <s pos do
                a1 = mem8[src + t1]
                if a1:32 == ' ' then
                    t1 += 1
                elseif a1:32 == 9 then
                    t1 += 1
                elseif a1:32 == 13 then
                    t1 += 1
                else
                    break
                end
            end
            if t1 >=s pos then
                goto .loop
            end
            // Capture any comment starting with "advise:<tag>" followed by space or tab
            a4 = pos
            a4 -= t1
            if a4 <s 9 then
                goto .loop
            end
            addr.near @a3, .s_adv_pfx
            a5 = 0
            while a5 <s 7 do
                a1 = mem8[src + t1]
                a2 = mem8[a3 + a5]
                if a1:32 ~= a2:32 then
                    goto .loop
                end
                t1 += 1
                a5 += 1
            end
            a5 = 0
            while t1 <s pos do
                a1 = mem8[src + t1]
                if a1:32 == ' ' then
                    break
                end
                if a1:32 == 9 then
                    break
                end
                t1 += 1
                a5 += 1
            end
            if t1 >=s pos then
                goto .loop
            end
            if a5 == 0 then
                goto .loop
            end
            a0 = src
            a0 += t0
            a1 = pos
            a1 -= t0
            invoke sys.strndup
            mem64[stack + frame.sp_t0] = r0
            a1 = mem64[state + kyogre.ST_ADV_IGNORES]
            if a1 == 0 then
                movi @a0, 4096 * kyogre.AI_IGN_SIZE
                invoke sys.alloc
                a1 = r0
                mem64[state + kyogre.ST_ADV_IGNORES] = a1
            end
            a2 = mem64[state + kyogre.ST_ADV_IGNORE_LEN]
            a3 = 4096
            if a2 >=s a3 then
                goto .loop
            end
            a4 = kyogre.AI_IGN_SIZE
            a4 *= a2
            a4 += a1
            t0 = mem64[stack + frame.sp_file]
            mem64[a4 + kyogre.AI_IGN_FILE] = t0
            t0 = mem64[stack + frame.sp_line]
            mem64[a4 + kyogre.AI_IGN_LINE] = t0
            t0 = mem64[stack + frame.sp_t0]
            mem64[a4 + kyogre.AI_IGN_TEXT] = t0
            a2 += 1
            mem64[state + kyogre.ST_ADV_IGNORE_LEN] = a2
            goto .loop

        // ---- Block Comment ----
        .block_comment:
            t0 = mem64[stack + frame.sp_line]   // open_line
            pos += 2
        .bc_body:
            a1 = pos
            a1 += 1
            if a1 >=s slen then
                a0 = mem64[stack + frame.sp_file]
                a1 = t0
                addr.near @a2, .m_unterm_bc
                invoke sys.diag_err
                goto .eof
            end
            a2 = mem8[src + pos]
            a3 = mem8[src + a1]
            if a2:32 == '*' then
                if a3:32 == '/' then
                    pos += 2
                    goto .loop
                end
            end
            if a2:32 == 10 then
                t1 = mem64[stack + frame.sp_line]
                t1 += 1
                mem64[stack + frame.sp_line] = t1
            end
            pos += 1
            goto .bc_body

        // ---- String Literal ----
        .do_string:
            pos += 1
            t0 = mem64[state + kyogre.ST_TMP_BUF]
            t1 = 0                  // slen
        .str_loop:
            if pos >=s slen then
                goto .str_unterm
            end
            a0 = mem8[src + pos]
            if a0:32 == '"' then
                pos += 1
                mem64[stack + frame.sp_t1] = t1
                a0 = t0
                a1 = t1
                invoke sys.strndup
                a1 = r0
                a2 = mem64[stack + frame.sp_t1]
                a3 = 0
                a0 = kyogre.TOK_STRING
                goto .emit_tok
            end
            if a0:32 == 10 then
                goto .str_unterm
            end
            if a0:32 == 13 then
                goto .str_unterm
            end
            if a0:32 == '\\' then
                pos += 1
                mem64[stack + frame.sp_t0] = t0
                mem64[stack + frame.sp_t1] = t1
                mem64[stack + frame.sp_esc_pos] = pos
                a0 = src
                a1 = slen
                addr_stack @a2, frame.sp_esc_pos
                a3 = mem64[stack + frame.sp_file]
                a4 = mem64[stack + frame.sp_line]
                invoke parse_escape
                pos = mem64[stack + frame.sp_esc_pos]
                t0 = mem64[stack + frame.sp_t0]
                t1 = mem64[stack + frame.sp_t1]
                if r1 ~= 0 then
                    mem8[t0 + t1] = r0
                    t1 += 1
                end
                goto .str_loop
            end
            mem8[t0 + t1] = a0
            t1 += 1
            pos += 1
            goto .str_loop
        .str_unterm:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_unterm_str
            invoke sys.diag_err
            goto .loop

        // ---- Char Literal ----
        .do_char:
            pos += 1
            if pos >=s slen then
                goto .ch_unterm
            end
            a0 = mem8[src + pos]
            if a0:32 == 10 then
                goto .ch_unterm
            end
            if a0:32 == '\'' then
                pos += 1
                a0 = mem64[stack + frame.sp_file]
                a1 = mem64[stack + frame.sp_line]
                addr.near @a2, .m_empty_ch
                invoke sys.diag_err
                goto .loop
            end
            if a0:32 == '\\' then
                pos += 1
                mem64[stack + frame.sp_esc_pos] = pos
                a0 = src
                a1 = slen
                addr_stack @a2, frame.sp_esc_pos
                a3 = mem64[stack + frame.sp_file]
                a4 = mem64[stack + frame.sp_line]
                invoke parse_escape
                pos = mem64[stack + frame.sp_esc_pos]
                t0 = r0
                if r1 == 0 then
                    goto .ch_skip
                end
            else
                t0 = a0
                pos += 1
            end
            if pos >=s slen then
                goto .ch_badlen
            end
            a0 = mem8[src + pos]
            if a0:32 ~= '\'' then
                goto .ch_badlen
            end
            pos += 1
            a0 = kyogre.TOK_INT
            a1 = 0
            a2 = t0
            a3 = 0
            goto .emit_tok
        .ch_badlen:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_bad_ch
            invoke sys.diag_err
        .ch_skip:
            while pos <s slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    goto .loop
                end
                pos += 1
                if a0:32 == '\'' then
                    goto .loop
                end
            end
            goto .loop
        .ch_unterm:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_unterm_ch
            invoke sys.diag_err
            goto .loop

        // ---- Number Literal (128-bit), Float Literal, or Vector Suffix (v0.16b) ----
        .do_number:
            // 1. Check AArch64 vector arrangement suffix tightly after '.' (e.g. v0.16b, v1.4s)
            t0 = mem64[stack + frame.sp_prev_kind]
            if t0 == 2 then
                t1 = mem64[stack + frame.sp_prev_end]
                if t1 == pos then
                    t0 = pos
                    while t0 <s slen do
                        a0 = mem8[src + t0]
                        if a0:32 <s '0' then
                            break
                        end
                        if a0:32 >s '9' then
                            break
                        end
                        t0 += 1
                    end
                    if t0 <s slen then
                        a0 = mem8[src + t0]
                        invoke sys.is_ident_start
                        if r0 ~= 0 then
                            // Lex entire arrangement suffix (e.g. "16b") as TOK_IDENT
                            t0 = pos
                            while pos <s slen do
                                a0 = mem8[src + pos]
                                invoke sys.is_ident_char
                                if r0 == 0 then
                                    break
                                end
                                pos += 1
                            end
                            a0 = src
                            a0 += t0
                            a1 = pos
                            a1 -= t0
                            invoke sys.strndup
                            a1 = r0
                            a0 = kyogre.TOK_IDENT
                            a2 = 0
                            a3 = 0
                            goto .emit_tok_ident
                        end
                    end
                end
            end

            // 2. Check hex float literal: 0x... with '.' (not '..') or 'p'/'P'
            a0 = mem8[src + pos]
            if a0:32 == '0' then
                a1 = pos
                a1 += 1
                if a1 <s slen then
                    a2 = mem8[src + a1]
                    a2:32 |= 32
                    if a2:32 == 'x' then
                        a4 = pos
                        a4 += 2             // k
                        a5 = 0              // has_dot
                        t0 = 0              // has_p
                        while a4 <s slen do
                            a0 = mem8[src + a4]
                            invoke hex_val
                            if r0 <s 0 then
                                break
                            end
                            a4 += 1
                        end
                        if a4 <s slen then
                            a0 = mem8[src + a4]
                            if a0:32 == '.' then
                                a1 = a4
                                a1 += 1
                                t1 = 1
                                if a1 <s slen then
                                    a2 = mem8[src + a1]
                                    if a2:32 == '.' then
                                        t1 = 0
                                    end
                                end
                                if t1 ~= 0 then
                                    a5 = 1
                                    a4 += 1
                                    while a4 <s slen do
                                        a0 = mem8[src + a4]
                                        invoke hex_val
                                        if r0 <s 0 then
                                            break
                                        end
                                        a4 += 1
                                    end
                                end
                            end
                        end
                        if a4 <s slen then
                            a0 = mem8[src + a4]
                            a0:32 |= 32
                            if a0:32 == 'p' then
                                t0 = 1
                                a4 += 1
                                if a4 <s slen then
                                    a0 = mem8[src + a4]
                                    if a0:32 == '+' then
                                        a4 += 1
                                    elseif a0:32 == '-' then
                                        a4 += 1
                                    end
                                    while a4 <s slen do
                                        a0 = mem8[src + a4]
                                        if a0:32 <s '0' then
                                            break
                                        end
                                        if a0:32 >s '9' then
                                            break
                                        end
                                        a4 += 1
                                    end
                                end
                            end
                        end
                        a5 |= t0
                        if a5 == 0 then
                            goto .num_int_start
                        end
                        mem64[stack + frame.sp_t0] = a4
                        mem64[stack + frame.sp_t1] = t0
                        a0 = src
                        a0 += pos
                        a1 = a4
                        a1 -= pos
                        invoke sys.strndup
                        pos = mem64[stack + frame.sp_t0]
                        t0 = mem64[stack + frame.sp_t1]
                        if t0 == 0 then
                            goto .hf_bad
                        end
                        mem64[stack + frame.sp_t0] = r0
                        a0 := r0
                        a1 = 0              // f64
                        invoke ieee.parse_float_bits
                        if r1 == 0 then
                            goto .hf_bad
                        end
                        a2 = r0             // TK_LO = f64_bits
                        a1 = mem64[stack + frame.sp_t0]
                        a0 = kyogre.TOK_FLOAT
                        a3 = 0
                        goto .emit_tok
                    end
                    if a2:32 == 'b' then
                        goto .num_int_start
                    end
                end
            end

            // 3. Check decimal float literal
            a4 = pos                // k
            a5 = 0                  // is_flt
            while a4 <s slen do
                a0 = mem8[src + a4]
                if a0:32 <s '0' then
                    break
                end
                if a0:32 >s '9' then
                    break
                end
                a4 += 1
            end
            if a4 <s slen then
                a0 = mem8[src + a4]
                if a0:32 == '.' then
                    a1 = a4
                    a1 += 1
                    if a1 <s slen then
                        a2 = mem8[src + a1]
                        if a2:32 >=s '0' then
                            if a2:32 <=s '9' then
                                a5 = 1
                                a4 += 1
                                while a4 <s slen do
                                    a0 = mem8[src + a4]
                                    if a0:32 <s '0' then
                                        break
                                    end
                                    if a0:32 >s '9' then
                                        break
                                    end
                                    a4 += 1
                                end
                            end
                        end
                    end
                end
            end
            if a4 <s slen then
                a0 = mem8[src + a4]
                a0:32 |= 32
                if a0:32 == 'e' then
                    t0 = a4
                    t0 += 1         // ek
                    if t0 <s slen then
                        a0 = mem8[src + t0]
                        if a0:32 == '+' then
                            t0 += 1
                        elseif a0:32 == '-' then
                            t0 += 1
                        end
                        if t0 <s slen then
                            a0 = mem8[src + t0]
                            if a0:32 >=s '0' then
                                if a0:32 <=s '9' then
                                    a5 = 1
                                    a4 = t0
                                    while a4 <s slen do
                                        a0 = mem8[src + a4]
                                        if a0:32 <s '0' then
                                            break
                                        end
                                        if a0:32 >s '9' then
                                            break
                                        end
                                        a4 += 1
                                    end
                                end
                            end
                        end
                    end
                end
            end
            if a5 ~= 0 then
                mem64[stack + frame.sp_t0] = a4
                a0 = src
                a0 += pos
                a1 = a4
                a1 -= pos
                invoke sys.strndup
                pos = mem64[stack + frame.sp_t0]
                mem64[stack + frame.sp_t0] = r0
                a0 := r0
                a1 = 0              // f64
                invoke ieee.parse_float_bits
                if r1 == 0 then
                    goto .hf_bad
                end
                a2 = r0             // TK_LO = f64_bits
                a1 = mem64[stack + frame.sp_t0]
                a0 = kyogre.TOK_FLOAT
                a3 = 0
                goto .emit_tok
            end

        .num_int_start:
            a4 = 0                  // lo
            a5 = 0                  // hi
            t0 = 0                  // bad flag
            a0 = mem8[src + pos]
            if a0:32 == '0' then
                a1 = pos
                a1 += 1
                if a1 <s slen then
                    a2 = mem8[src + a1]
                    a2:32 |= 32
                    if a2:32 == 'x' then
                        goto .num_hex
                    end
                    if a2:32 == 'b' then
                        goto .num_bin
                    end
                end
            end

        .num_dec:
            while pos <s slen do
                a0 = mem8[src + pos]
                a1:32 = a0:32
                invoke sys.is_ident_char
                if r0 == 0 then
                    break
                end
                if a1:32 <s '0' then
                    t0 = 1
                elseif a1:32 >s '9' then
                    t0 = 1
                else
                    a1:32 -= '0'
                    // (a4, a5) = (a4, a5) * 10 + a1
                    if_arch aarch64
                        mov @a3, 10
                        umulh @a2, @a4, @a3
                        mul @a4, @a4, @a3
                        madd @a5, @a5, @a3, @a2
                        adds @a4, @a4, @a1
                        adc @a5, @a5, xzr
                    elseif_arch x86
                        mov @a3, 10
                        imul @a5, @a3
                        mov rax, @a4
                        mul @a3
                        add rax, @a1
                        adc rdx, 0
                        mov @a4, rax
                        add @a5, rdx
                    end
                end
                pos += 1
            end
            goto .num_emit

        .num_hex:
            pos += 2
            t1 = 0                  // digit count
            while pos <s slen do
                a0 = mem8[src + pos]
                a1:32 = a0:32
                invoke sys.is_ident_char
                if r0 == 0 then
                    break
                end
                a0:32 = a1:32
                invoke hex_val
                if r0 <s 0 then
                    t0 = 1
                else
                    a2 = a4
                    a2 >>= 60
                    a5 <<= 4
                    a5 |= a2
                    a4 <<= 4
                    a4 |= r0
                end
                t1 += 1
                pos += 1
            end
            if t1 == 0 then
                t0 = 1
            end
            goto .num_emit

        .num_bin:
            pos += 2
            t1 = 0
            while pos <s slen do
                a0 = mem8[src + pos]
                a1:32 = a0:32
                invoke sys.is_ident_char
                if r0 == 0 then
                    break
                end
                if a1:32 == '0' then
                    goto .num_bin_ok
                end
                if a1:32 == '1' then
                .num_bin_ok:
                    a1:32 -= '0'
                    a2 = a4
                    a2 >>= 63
                    a5 <<= 1
                    a5 |= a2
                    a4 <<= 1
                    a4 |= a1
                else
                    t0 = 1
                end
                t1 += 1
                pos += 1
            end
            if t1 == 0 then
                t0 = 1
            end

        .num_emit:
            if t0 ~= 0 then
                a0 = mem64[stack + frame.sp_file]
                a1 = mem64[stack + frame.sp_line]
                addr.near @a2, .m_badnum
                invoke sys.diag_err
                goto .loop
            end
            a0 = kyogre.TOK_INT
            a1 = 0
            a2 = a4
            a3 = a5
            goto .emit_tok

        .hf_bad:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_badnum
            invoke sys.diag_err
            t0 = 0
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        // ---- Identifier ----
        .do_ident:
            t0 = pos
            while pos <s slen do
                a0 = mem8[src + pos]
                invoke sys.is_ident_char
                if r0 == 0 then
                    break
                end
                pos += 1
            end
            a0 = src
            a0 += t0
            a1 = pos
            a1 -= t0
            invoke sys.strndup
            a1 = r0
            a0 = kyogre.TOK_IDENT
            a2 = 0
            a3 = 0
            goto .emit_tok_ident

        // ---- Dot / Dot-local ----
        .do_dot:
            t0 = mem64[stack + frame.sp_prev_kind]
            if t0 == 1 then
                t1 = mem64[stack + frame.sp_prev_end]
                if t1 == pos then
                    goto .standalone_dot
                end
            end
            a1 = pos
            a1 += 1
            if a1 >=s slen then
                goto .standalone_dot
            end
            a0 = mem8[src + a1]
            invoke sys.is_ident_start
            if r0 == 0 then
                goto .standalone_dot
            end
            t0 = pos
            pos += 1
            while pos <s slen do
                a0 = mem8[src + pos]
                invoke sys.is_ident_char
                if r0 == 0 then
                    break
                end
                pos += 1
            end
            a0 = src
            a0 += t0
            a1 = pos
            a1 -= t0
            invoke sys.strndup
            a1 = r0
            a0 = kyogre.TOK_DOT_IDENT
            a2 = 0
            a3 = 0
            goto .emit_tok

        .standalone_dot:
            a4 = kyogre.TK_SIZE
            a4 *= ntoks
            a4 += toks
            t0 = kyogre.TOK_DOT
            mem64[a4 + kyogre.TK_KIND] = t0
            t0 = mem64[stack + frame.sp_line]
            mem64[a4 + kyogre.TK_LINE] = t0
            t0 = 0
            mem64[a4 + kyogre.TK_TEXT] = t0
            mem64[a4 + kyogre.TK_LO] = t0
            mem64[a4 + kyogre.TK_HI] = t0
            ntoks += 1
            pos += 1
            mem64[stack + frame.sp_prev_end] = pos
            t0 = 2
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        // ---- Shared Token Emitters (tail-jump targets; zero call overhead) ----
        .emit_tok_simple:
            a1 = 0
            a2 = 0
            a3 = 0
        .emit_tok:
            a4 = kyogre.TK_SIZE
            a4 *= ntoks
            a4 += toks
            mem64[a4 + kyogre.TK_KIND] = a0
            t0 = mem64[stack + frame.sp_line]
            mem64[a4 + kyogre.TK_LINE] = t0
            mem64[a4 + kyogre.TK_TEXT] = a1
            mem64[a4 + kyogre.TK_LO] = a2
            mem64[a4 + kyogre.TK_HI] = a3
            ntoks += 1
            t0 = 0
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        .emit_tok_ident:
            a4 = kyogre.TK_SIZE
            a4 *= ntoks
            a4 += toks
            mem64[a4 + kyogre.TK_KIND] = a0
            t0 = mem64[stack + frame.sp_line]
            mem64[a4 + kyogre.TK_LINE] = t0
            mem64[a4 + kyogre.TK_TEXT] = a1
            mem64[a4 + kyogre.TK_LO] = a2
            mem64[a4 + kyogre.TK_HI] = a3
            ntoks += 1
            mem64[stack + frame.sp_prev_end] = pos
            t0 = 1
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        .eof:
            a4 = kyogre.TK_SIZE
            a4 *= ntoks
            a4 += toks
            t0 = kyogre.TOK_EOF
            mem64[a4 + kyogre.TK_KIND] = t0
            t0 = mem64[stack + frame.sp_line]
            mem64[a4 + kyogre.TK_LINE] = t0
            t0 = 0
            mem64[a4 + kyogre.TK_TEXT] = t0
            mem64[a4 + kyogre.TK_LO] = t0
            mem64[a4 + kyogre.TK_HI] = t0
            ntoks += 1
            r0 = toks
            r1 = ntoks
        end
        ret
    end
.s_adv_pfx:    byte "advise:", 0
.m_unterm_bc:  byte "unterminated block comment", 0
.m_semi:       byte "unexpected ';' (use '//' or '/* ... */' for comments)", 0
.m_badch:      byte "unexpected character", 0
.m_unterm_str: byte "unterminated string literal", 0
.m_unterm_ch:  byte "unterminated character literal", 0
.m_empty_ch:   byte "empty character literal", 0
.m_bad_ch:     byte "character literal must denote exactly one byte", 0
.m_badnum:     byte "invalid numeric literal", 0
