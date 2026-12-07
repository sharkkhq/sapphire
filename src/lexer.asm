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
    clobbers  abi.arg1, flags
    stack_max 0
    stack_net 0
end
contract parse_escape
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 256
    stack_net 0
end
contract lex_source
    inputs    abi.arg0, abi.arg1, abi.arg2, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, abi.syscall_clobbers, flags
    stack_max 832
    stack_net 0
end

align 4
// tok_ptr(arg0=toks, arg1=idx) -> ret0=&toks[idx]
tok_ptr:
    do
        let toks @ abi.arg0, idx @ abi.arg1, off @ abi.arg2, res @ abi.ret0
        off = kyogre.TK_SIZE
        off *= idx
        off += toks
        res = off
        ret
    end

// hex_val(arg0=ch) -> ret0=0..15 or -1
hex_val:
    do
        let chr @ abi.arg0, tbl @ abi.arg1, res @ abi.ret0
        if chr:32 >=u 256 then
            res = -1
            ret
        end
        res:32 = chr:32
        addr.near @tbl, _lex_hexval
        res = mem8[tbl + res]
        res = sext8(res)
        ret
    end

// parse_escape(arg0=src, arg1=len, arg2=pos_ptr, arg3=file, arg4=line) -> ret0=byte, ret1=ok(1/0)
parse_escape:
    do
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
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, cur_tok @ abi.s3, ntoks @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_file: u64, sp_line: u64, sp_prev_end: u64, sp_prev_kind: u64, sp_esc_pos: u64, sp_t0: u64, sp_t1: u64, sp_toks: u64), align 16
            mem64[stack + frame.sp_file] = a0
            src = a1
            slen = a2

            // Allocate token array: (src_len + 16) * TK_SIZE
            a0 = slen
            a0 += 16
            a1 = kyogre.TK_SIZE
            a0 *= a1
            invoke sys.alloc
            mem64[stack + frame.sp_toks] = r0
            cur_tok = r0
            ntoks = 0
            pos = 0
            t0 = 1
            mem64[stack + frame.sp_line] = t0
            t0 = 0
            mem64[stack + frame.sp_prev_end] = t0
            mem64[stack + frame.sp_prev_kind] = t0

        .loop:
            addr.near @t1, _lex_ctype
            while pos <s slen do
                a0 = mem8[src + pos]
                a1 = mem8[t1 + a0]
                a2:32 = a1:32
                a2:32 &= 48
                if a2:32 == 0 then
                    goto .dispatch
                end
                pos += 1
            end
            goto .eof

        .dispatch:
            // Identifier (most frequent)
            a2:32 = a1:32
            a2:32 &= 1
            if a2:32 ~= 0 then
                goto .do_ident
            end

            // Newline
            if a0:32 == 10 then
                t0 = kyogre.TOK_NEWLINE
                mem64[cur_tok + kyogre.TK_KIND] = t0
                t1 = mem64[stack + frame.sp_line]
                mem64[cur_tok + kyogre.TK_LINE] = t1
                t0 = 0
                mem64[cur_tok + kyogre.TK_TEXT] = t0
                mem64[cur_tok + kyogre.TK_LO] = t0
                mem64[cur_tok + kyogre.TK_HI] = t0
                cur_tok += kyogre.TK_SIZE
                ntoks += 1
                mem64[stack + frame.sp_prev_kind] = t0
                pos += 1
                t1 += 1
                mem64[stack + frame.sp_line] = t1
                goto .loop
            end

            // Comma (high-frequency single-char punctuation)
            if a0:32 == ',' then
                a0 = kyogre.TOK_COMMA
                pos += 1
                goto .emit_tok_simple
            end

            // Number
            a2:32 = a1:32
            a2:32 &= 4
            if a2:32 ~= 0 then
                goto .do_number
            end

            // Dot: standalone '.' if tightly after IDENT or next char isn't ident_start, else '.local'
            if a0:32 == '.' then
                goto .do_dot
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

            // String literal
            if a0:32 == '"' then
                goto .do_string
            end

            // Character literal
            if a0:32 == '\'' then
                goto .do_char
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

            // Compound assignment: +=, -=, *=, &=, |=, ^=, :=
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
                    elseif a0:32 == '^' then
                        a0 = kyogre.TOK_CARETEQ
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
            addr.near @a3, _lex_ctype
            while t1 <s pos do
                a1 = mem8[src + t1]
                a2 = mem8[a3 + a1]
                a2:32 &= 16
                if a2:32 == 0 then
                    break
                end
                t1 += 1
            end
            if t1 >=s pos then
                goto .loop
            end
            // Capture any comment starting with "advise:<tag>" followed by space/tab/CR/EOL
            a4 = pos
            a4 -= t1
            if a4 <s 8 then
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
                if a1:32 == 13 then
                    break
                end
                t1 += 1
                a5 += 1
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
            // Note: a0 = src[pos], t1 = &_lex_ctype
            t0 = mem64[stack + frame.sp_prev_kind]
            if t0 == 2 then
                a2 = mem64[stack + frame.sp_prev_end]
                if a2 == pos then
                    t0 = pos
                    t0 += 1
                    while t0 <s slen do
                        a2 = mem8[src + t0]
                        a3 = mem8[t1 + a2]
                        a3:32 &= 4
                        if a3:32 == 0 then
                            break
                        end
                        t0 += 1
                    end
                    if t0 <s slen then
                        a2 = mem8[src + t0]
                        a3 = mem8[t1 + a2]
                        a3:32 &= 1
                        if a3:32 ~= 0 then
                            // Lex entire arrangement suffix (e.g. "16b") as TOK_IDENT
                            a4 = pos
                            pos = t0
                            pos += 1
                            while pos <s slen do
                                a2 = mem8[src + pos]
                                a3 = mem8[t1 + a2]
                                a3:32 &= 2
                                if a3:32 == 0 then
                                    break
                                end
                                pos += 1
                            end
                            a0 = src
                            a0 += a4
                            a1 = pos
                            a1 -= a4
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

            // 2. Check 0x (hex int or hex float) and 0b (binary int)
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
            a4 = 0                  // lo
            a5 = 0                  // hi
            a3 = 10
            t1 = pos                // k
            while t1 <s slen do
                a0 = mem8[src + t1]
                if a0:32 == '_' then
                    a2 = t1
                    a2 += 1
                    if a2 >=s slen then
                        break
                    end
                    a1 = mem8[src + a2]
                    a1:32 -= '0'
                    if a1:32 >=u 10 then
                        break
                    end
                    t1 = a2
                    a0 = mem8[src + t1]
                end
                a1:32 = a0:32
                a1:32 -= '0'
                if a1:32 >=u 10 then
                    break
                end
                // (a4, a5) = (a4, a5) * 10 + a1
                if_arch aarch64
                    umulh @a2, @a4, @a3
                    mul @a4, @a4, @a3
                    madd @a5, @a5, @a3, @a2
                    adds @a4, @a4, @a1
                    adc @a5, @a5, xzr
                elseif_arch x86
                    imul @a5, @a3
                    mov rax, @a4
                    mul @a3
                    add rax, @a1
                    adc rdx, 0
                    mov @a4, rax
                    add @a5, rdx
                end
                t1 += 1
            end
            if t1 <s slen then
                if a0:32 == '.' then
                    a1 = t1
                    a1 += 1
                    if a1 <s slen then
                        a2 = mem8[src + a1]
                        if a2:32 == '_' then
                            // Reject `1._0` cleanly as invalid numeric literal
                            addr.near @a3, _lex_ctype
                            pos = a1
                            while pos <s slen do
                                a0 = mem8[src + pos]
                                a1 = mem8[a3 + a0]
                                a1:32 &= 2
                                if a1:32 == 0 then
                                    break
                                end
                                pos += 1
                            end
                            goto .num_emit_bad
                        end
                        a2:32 -= '0'
                        if a2:32 <u 10 then
                            a4 = t1
                            goto .dec_float_dot
                        end
                    end
                    pos = t1
                    goto .num_emit_ok
                end
                a1:32 = a0:32
                a1:32 |= 32
                if a1:32 == 'e' then
                    t0 = t1
                    t0 += 1         // ek
                    if t0 <s slen then
                        a2 = mem8[src + t0]
                        if a2:32 == '+' then
                            t0 += 1
                        elseif a2:32 == '-' then
                            t0 += 1
                        end
                        if t0 <s slen then
                            a2 = mem8[src + t0]
                            a2:32 -= '0'
                            if a2:32 <u 10 then
                                a4 = t0
                                goto .dec_float_exp
                            end
                        end
                    end
                end
                addr.near @a3, _lex_ctype
                a1 = mem8[a3 + a0]
                a1:32 &= 2
                if a1:32 ~= 0 then
                    pos = t1
                    pos += 1
                    while pos <s slen do
                        a0 = mem8[src + pos]
                        a1 = mem8[a3 + a0]
                        a1:32 &= 2
                        if a1:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                    goto .num_emit_bad
                end
            end
            pos = t1
            goto .num_emit_ok

        .dec_float_dot:
            a4 += 1
            while a4 <s slen do
                a0 = mem8[src + a4]
                if a0:32 == '_' then
                    a2 = a4
                    a2 += 1
                    if a2 >=s slen then
                        break
                    end
                    a1 = mem8[src + a2]
                    a1:32 -= '0'
                    if a1:32 >=u 10 then
                        break
                    end
                    a4 = a2
                    a0 = mem8[src + a4]
                end
                a0:32 -= '0'
                if a0:32 >=u 10 then
                    break
                end
                a4 += 1
            end
            if a4 <s slen then
                a0 = mem8[src + a4]
                a0:32 |= 32
                if a0:32 == 'e' then
                    t0 = a4
                    t0 += 1
                    if t0 <s slen then
                        a0 = mem8[src + t0]
                        if a0:32 == '+' then
                            t0 += 1
                        elseif a0:32 == '-' then
                            t0 += 1
                        end
                        if t0 <s slen then
                            a0 = mem8[src + t0]
                            a0:32 -= '0'
                            if a0:32 <u 10 then
                                a4 = t0
                                goto .dec_float_exp
                            end
                        end
                    end
                end
            end
            goto .dec_float_parse

        .dec_float_exp:
            while a4 <s slen do
                a0 = mem8[src + a4]
                if a0:32 == '_' then
                    a2 = a4
                    a2 += 1
                    if a2 >=s slen then
                        break
                    end
                    a1 = mem8[src + a2]
                    a1:32 -= '0'
                    if a1:32 >=u 10 then
                        break
                    end
                    a4 = a2
                    a0 = mem8[src + a4]
                end
                a0:32 -= '0'
                if a0:32 >=u 10 then
                    break
                end
                a4 += 1
            end

        .dec_float_parse:
            // Reject trailing ident chars (e.g. `1.5_`, `1.5__2`, `1e_5`, `1.5abc`)
            if a4 <s slen then
                addr.near @a3, _lex_ctype
                a0 = mem8[src + a4]
                a1 = mem8[a3 + a0]
                a1:32 &= 2
                if a1:32 ~= 0 then
                    pos = a4
                    while pos <s slen do
                        a0 = mem8[src + pos]
                        a1 = mem8[a3 + a0]
                        a1:32 &= 2
                        if a1:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                    goto .hf_bad
                end
            end
            // Copy src[pos..a4) stripping '_' into allocated NUL-terminated buffer
            mem64[stack + frame.sp_t0] = a4
            a0 = a4
            a0 -= pos
            a0 += 1
            invoke sys.alloc
            a3 = r0
            a2 = mem64[stack + frame.sp_t0]
            a1 = pos
            t0 = 0
            while a1 <s a2 do
                a0 = mem8[src + a1]
                if a0:32 ~= '_' then
                    mem8[a3 + t0] = a0
                    t0 += 1
                end
                a1 += 1
            end
            a0 = 0
            mem8[a3 + t0] = a0
            pos = a2
            mem64[stack + frame.sp_t0] = a3
            a0 = a3
            a1 = 0                  // f64
            invoke ieee.parse_float_bits
            if r1 == 0 then
                goto .hf_bad
            end
            a2 = r0                 // TK_LO = f64_bits
            a1 = mem64[stack + frame.sp_t0]
            a0 = kyogre.TOK_FLOAT
            a3 = 0
            goto .emit_tok

        .num_hex:
            a4 = 0                  // lo
            a5 = 0                  // hi
            t1 = pos
            t1 += 2                 // k = pos + 2
            addr.near @a3, _lex_hexval
            while t1 <s slen do
                a0 = mem8[src + t1]
                if a0:32 == '_' then
                    a2 = pos
                    a2 += 2
                    if t1 == a2 then
                        break       // reject 0x_FF (no preceding hex digit)
                    end
                    a2 = t1
                    a2 += 1
                    if a2 >=s slen then
                        break
                    end
                    a1 = mem8[src + a2]
                    a1 = mem8[a3 + a1]
                    if a1:32 >=u 16 then
                        break
                    end
                    t1 = a2
                    a0 = mem8[src + t1]
                end
                a1 = mem8[a3 + a0]
                if a1:32 >=u 16 then
                    break
                end
                a2 = a4
                a2 >>= 60
                a5 <<= 4
                a5 |= a2
                a4 <<= 4
                a4 |= a1
                t1 += 1
            end
            if t1 <s slen then
                if a0:32 == '.' then
                    a1 = t1
                    a1 += 1
                    a2 = 1
                    if a1 <s slen then
                        a3 = mem8[src + a1]
                        if a3:32 == '.' then
                            a2 = 0
                        end
                    end
                    if a2 ~= 0 then
                        a4 = t1
                        goto .hex_float_dot
                    end
                end
                a1:32 = a0:32
                a1:32 |= 32
                if a1:32 == 'p' then
                    a4 = t1
                    goto .hex_float_p
                end
                addr.near @a3, _lex_ctype
                a1 = mem8[a3 + a0]
                a1:32 &= 2
                if a1:32 ~= 0 then
                    pos = t1
                    pos += 1
                    while pos <s slen do
                        a0 = mem8[src + pos]
                        a1 = mem8[a3 + a0]
                        a1:32 &= 2
                        if a1:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                    goto .num_emit_bad
                end
            end
            a1 = pos
            a1 += 2
            pos = t1
            if t1 == a1 then
                goto .num_emit_bad
            end
            goto .num_emit_ok

        .hex_float_dot:
            a4 += 1
            t1 = a4                 // start of fractional hex digits
            addr.near @a3, _lex_hexval
            while a4 <s slen do
                a0 = mem8[src + a4]
                if a0:32 == '_' then
                    if a4 == t1 then
                        break       // reject 0x1._0p0
                    end
                    a2 = a4
                    a2 += 1
                    if a2 >=s slen then
                        break
                    end
                    a1 = mem8[src + a2]
                    a1 = mem8[a3 + a1]
                    if a1:32 >=u 16 then
                        break
                    end
                    a4 = a2
                    a0 = mem8[src + a4]
                end
                a1 = mem8[a3 + a0]
                if a1:32 >=u 16 then
                    break
                end
                a4 += 1
            end
            t0 = 0                  // has_p
            if a4 <s slen then
                a0 = mem8[src + a4]
                a0:32 |= 32
                if a0:32 == 'p' then
                    goto .hex_float_p
                end
            end
            goto .hex_float_finish

        .hex_float_p:
            t0 = 1                  // has_p
            a4 += 1
            if a4 <s slen then
                a0 = mem8[src + a4]
                if a0:32 == '+' then
                    a4 += 1
                elseif a0:32 == '-' then
                    a4 += 1
                end
                t1 = a4             // start of exponent decimal digits
                while a4 <s slen do
                    a0 = mem8[src + a4]
                    if a0:32 == '_' then
                        if a4 == t1 then
                            break   // reject 0x1p_2 / 0x1p+_2
                        end
                        a2 = a4
                        a2 += 1
                        if a2 >=s slen then
                            break
                        end
                        a1 = mem8[src + a2]
                        a1:32 -= '0'
                        if a1:32 >=u 10 then
                            break
                        end
                        a4 = a2
                        a0 = mem8[src + a4]
                    end
                    a0:32 -= '0'
                    if a0:32 >=u 10 then
                        break
                    end
                    a4 += 1
                end
            end

        .hex_float_finish:
            if a4 <s slen then
                addr.near @a3, _lex_ctype
                a0 = mem8[src + a4]
                a1 = mem8[a3 + a0]
                a1:32 &= 2
                if a1:32 ~= 0 then
                    pos = a4
                    while pos <s slen do
                        a0 = mem8[src + pos]
                        a1 = mem8[a3 + a0]
                        a1:32 &= 2
                        if a1:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                    goto .hf_bad
                end
            end
            mem64[stack + frame.sp_t0] = a4
            mem64[stack + frame.sp_t1] = t0
            a0 = a4
            a0 -= pos
            a0 += 1
            invoke sys.alloc
            a3 = r0
            a2 = mem64[stack + frame.sp_t0]
            a1 = pos
            t0 = 0
            while a1 <s a2 do
                a0 = mem8[src + a1]
                if a0:32 ~= '_' then
                    mem8[a3 + t0] = a0
                    t0 += 1
                end
                a1 += 1
            end
            a0 = 0
            mem8[a3 + t0] = a0
            pos = a2
            t0 = mem64[stack + frame.sp_t1]
            if t0 == 0 then
                goto .hf_bad
            end
            mem64[stack + frame.sp_t0] = a3
            a0 = a3
            a1 = 0                  // f64
            invoke ieee.parse_float_bits
            if r1 == 0 then
                goto .hf_bad
            end
            a2 = r0                 // TK_LO = f64_bits
            a1 = mem64[stack + frame.sp_t0]
            a0 = kyogre.TOK_FLOAT
            a3 = 0
            goto .emit_tok

        .num_bin:
            a4 = 0                  // lo
            a5 = 0                  // hi
            t0 = 0                  // bad flag
            pos += 2
            t1 = 0
            addr.near @a3, _lex_ctype
            while pos <s slen do
                a0 = mem8[src + pos]
                a1 = mem8[a3 + a0]
                a1:32 &= 2
                if a1:32 == 0 then
                    break
                end
                if a0:32 == '_' then
                    if t1 == 0 then
                        t0 = 1      // reject 0b_10
                    else
                        a2 = pos
                        a2 += 1
                        if a2 >=s slen then
                            t0 = 1  // reject 0b10_ at EOF
                        else
                            a1 = mem8[src + a2]
                            a1:32 -= '0'
                            if a1:32 >u 1 then
                                t0 = 1  // reject 0b1__0, 0b1_2, 0b10_
                            end
                        end
                    end
                    pos += 1
                    continue
                end
                a1:32 = a0:32
                a1:32 -= '0'
                if a1:32 <=u 1 then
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
                goto .num_emit_bad
            end
            if t0 ~= 0 then
                goto .num_emit_bad
            end

        .num_emit_ok:
            a0 = kyogre.TOK_INT
            a1 = 0
            a2 = a4
            a3 = a5
            goto .emit_tok

        .num_emit_bad:
            a0 = mem64[stack + frame.sp_file]
            a1 = mem64[stack + frame.sp_line]
            addr.near @a2, .m_badnum
            invoke sys.diag_err
            goto .loop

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
            pos += 1
            while pos <s slen do
                a0 = mem8[src + pos]
                a1 = mem8[t1 + a0]
                a1:32 &= 2
                if a1:32 == 0 then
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
                a2 = mem64[stack + frame.sp_prev_end]
                if a2 == pos then
                    goto .standalone_dot
                end
            end
            a1 = pos
            a1 += 1
            if a1 >=s slen then
                goto .standalone_dot
            end
            a0 = mem8[src + a1]
            a2 = mem8[t1 + a0]
            a2:32 &= 1
            if a2:32 == 0 then
                goto .standalone_dot
            end
            t0 = pos
            pos += 2
            while pos <s slen do
                a0 = mem8[src + pos]
                a1 = mem8[t1 + a0]
                a1:32 &= 2
                if a1:32 == 0 then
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
            t0 = kyogre.TOK_DOT
            mem64[cur_tok + kyogre.TK_KIND] = t0
            t0 = mem64[stack + frame.sp_line]
            mem64[cur_tok + kyogre.TK_LINE] = t0
            t0 = 0
            mem64[cur_tok + kyogre.TK_TEXT] = t0
            mem64[cur_tok + kyogre.TK_LO] = t0
            mem64[cur_tok + kyogre.TK_HI] = t0
            cur_tok += kyogre.TK_SIZE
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
            mem64[cur_tok + kyogre.TK_KIND] = a0
            t0 = mem64[stack + frame.sp_line]
            mem64[cur_tok + kyogre.TK_LINE] = t0
            mem64[cur_tok + kyogre.TK_TEXT] = a1
            mem64[cur_tok + kyogre.TK_LO] = a2
            mem64[cur_tok + kyogre.TK_HI] = a3
            cur_tok += kyogre.TK_SIZE
            ntoks += 1
            t0 = 0
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        .emit_tok_ident:
            mem64[cur_tok + kyogre.TK_KIND] = a0
            t0 = mem64[stack + frame.sp_line]
            mem64[cur_tok + kyogre.TK_LINE] = t0
            mem64[cur_tok + kyogre.TK_TEXT] = a1
            mem64[cur_tok + kyogre.TK_LO] = a2
            mem64[cur_tok + kyogre.TK_HI] = a3
            cur_tok += kyogre.TK_SIZE
            ntoks += 1
            mem64[stack + frame.sp_prev_end] = pos
            t0 = 1
            mem64[stack + frame.sp_prev_kind] = t0
            goto .loop

        .eof:
            t0 = kyogre.TOK_EOF
            mem64[cur_tok + kyogre.TK_KIND] = t0
            t0 = mem64[stack + frame.sp_line]
            mem64[cur_tok + kyogre.TK_LINE] = t0
            t0 = 0
            mem64[cur_tok + kyogre.TK_TEXT] = t0
            mem64[cur_tok + kyogre.TK_LO] = t0
            mem64[cur_tok + kyogre.TK_HI] = t0
            cur_tok += kyogre.TK_SIZE
            ntoks += 1
            r0 = mem64[stack + frame.sp_toks]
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

align 16
// Character-class LUT (256 bytes):
//   bit 0 (0x01): ident_start  (A-Z, a-z, _)
//   bit 1 (0x02): ident_char   (A-Z, a-z, 0-9, _)
//   bit 2 (0x04): dec_digit    (0-9)
//   bit 3 (0x08): hex_digit    (0-9, A-F, a-f)
//   bit 4 (0x10): ws_horiz     (' ', '\t', '\r')
//   bit 5 (0x20): ws_other     ('\v', '\f')
_lex_ctype:
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x10,0x00,0x20,0x20,0x10,0x00,0x00 // 0x00..0x0f
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x10..0x1f
    byte 0x10,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x20..0x2f
    byte 0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x0e,0x00,0x00,0x00,0x00,0x00,0x00 // 0x30..0x3f ('0'..'9')
    byte 0x00,0x0b,0x0b,0x0b,0x0b,0x0b,0x0b,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03 // 0x40..0x4f ('A'..'O')
    byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x03 // 0x50..0x5f ('P'..'Z', '_')
    byte 0x00,0x0b,0x0b,0x0b,0x0b,0x0b,0x0b,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03 // 0x60..0x6f ('a'..'o')
    byte 0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x03,0x00,0x00,0x00,0x00,0x00 // 0x70..0x7f ('p'..'z')
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x80..0x8f
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0x90..0x9f
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xa0..0xaf
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xb0..0xbf
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xc0..0xcf
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xd0..0xdf
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xe0..0xef
    byte 0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00,0x00 // 0xf0..0xff

// Hex digit value LUT (256 bytes): 0..15 for hex digits, 0xff otherwise
_lex_hexval:
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x00..0x0f
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x10..0x1f
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x20..0x2f
    byte 0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0xff,0xff,0xff,0xff,0xff,0xff // 0x30..0x3f ('0'..'9')
    byte 0xff,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x40..0x4f ('A'..'F')
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x50..0x5f
    byte 0xff,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x60..0x6f ('a'..'f')
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x70..0x7f
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x80..0x8f
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0x90..0x9f
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xa0..0xaf
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xb0..0xbf
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xc0..0xcf
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xd0..0xdf
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xe0..0xef
    byte 0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff,0xff // 0xf0..0xff
