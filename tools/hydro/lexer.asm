// tools/hydro/lexer.asm — Hydro Lexer (Pure Portable Kyogre Assembly)
// Exports:
//   lexer.lex_all() -> ok: abi.ret0     (1 if state.err_cnt == 0, else 0)
//   lexer.dump_tokens()

// ---- Function Contracts ----

contract hex_val
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
end

contract is_ident_start
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract is_ident_cont
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.t0, flags
    stack_max 0
    stack_net 0
end

contract parse_escape
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract lookup_kw
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract lex_all
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

contract tok_kind_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract dump_tokens
    inputs    state
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

// ---- Leaf Character Helpers ----

align 4
// hex_val(arg0=ch) -> ret0=0..15 or -1
hex_val:
    do portable
        let chr @ abi.arg0, res @ abi.ret0
        res := chr
        res &= 255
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

// is_ident_start(arg0=ch) -> ret0=1 if [A-Za-z_], else 0
is_ident_start:
    do portable
        let chr @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
        t0 := chr
        t0 &= 255
        if t0:32 == '_' then
            res = 1
            ret
        end
        t0:32 |= 32
        if t0:32 >=s 'a' then
            if t0:32 <=s 'z' then
                res = 1
                ret
            end
        end
        res = 0
        ret
    end

// is_ident_cont(arg0=ch) -> ret0=1 if [A-Za-z0-9_], else 0
is_ident_cont:
    do portable
        let chr @ abi.arg0, res @ abi.ret0, t0 @ abi.t0
        t0 := chr
        t0 &= 255
        if t0:32 == '_' then
            res = 1
            ret
        end
        if t0:32 >=s '0' then
            if t0:32 <=s '9' then
                res = 1
                ret
            end
        end
        t0:32 |= 32
        if t0:32 >=s 'a' then
            if t0:32 <=s 'z' then
                res = 1
                ret
            end
        end
        res = 0
        ret
    end

// ---- Escape Sequence Parser ----

align 4
// parse_escape(arg0=src, arg1=slen, arg2=pos_after_backslash, arg3=line)
//   -> ret0=byte (0..255) or -1 on error, ret1=new_pos
parse_escape:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, line @ abi.s3, hi @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            src := a0
            slen := a1
            pos := a2
            line := a3

            if pos >=u slen then
                a0 := line
                addr.near @a1, .m_unterm_esc
                invoke sys.diag_err
                r0 = -1
                r1 := pos
                goto .ret
            end

            t0 = mem8[src + pos]
            pos += 1

            if t0:32 == '\\' then
                r0 := t0
                r1 := pos
                goto .ret
            end
            if t0:32 == '"' then
                r0 := t0
                r1 := pos
                goto .ret
            end
            if t0:32 == '\'' then
                r0 := t0
                r1 := pos
                goto .ret
            end
            if t0:32 == 'n' then
                r0 = 10
                r1 := pos
                goto .ret
            end
            if t0:32 == 'r' then
                r0 = 13
                r1 := pos
                goto .ret
            end
            if t0:32 == 't' then
                r0 = 9
                r1 := pos
                goto .ret
            end
            if t0:32 == '0' then
                r0 = 0
                r1 := pos
                goto .ret
            end
            if t0:32 == 'x' then
                t1 := pos
                t1 += 2
                if t1 >u slen then
                    goto .bad_hex
                end
                a0 = mem8[src + pos]
                invoke hex_val
                if r0 <s 0 then
                    goto .bad_hex
                end
                hi := r0
                t1 := pos
                t1 += 1
                a0 = mem8[src + t1]
                invoke hex_val
                if r0 <s 0 then
                    goto .bad_hex
                end
                hi <<= 4
                hi |= r0
                pos += 2
                r0 := hi
                r1 := pos
                goto .ret
            end

            a0 := line
            addr.near @a1, .m_bad_esc
            invoke sys.diag_err
            r0 = -1
            r1 := pos
            goto .ret

        .bad_hex:
            a0 := line
            addr.near @a1, .m_bad_hex
            invoke sys.diag_err
            r0 = -1
            r1 := pos
        .ret:
        end
        ret
    end

.m_unterm_esc: byte "unterminated escape sequence", 0
.m_bad_esc:    byte "unknown escape sequence", 0
.m_bad_hex:    byte "invalid hex escape sequence", 0

// ---- Keyword Lookup (All 34 Reserved Keywords) ----

align 4
// lookup_kw(arg0=ptr, arg1=len) -> ret0=defs.KW_* or 0
lookup_kw:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0
        let ptr @ abi.s0, len @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            ptr := a0
            len := a1

            if len == 2 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_as
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_AS
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_do
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_DO
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_if
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_IF
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_in
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_IN
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_or
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_OR
                    goto .ret
                end
                r0 = 0
                goto .ret
            end

            if len == 3 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_and
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_AND
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_asm
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_ASM
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_end
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_END
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_for
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_FOR
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_nil
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_NIL
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_not
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_NOT
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_pin
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_PIN
                    goto .ret
                end
                r0 = 0
                goto .ret
            end

            if len == 4 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_else
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_ELSE
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_emit
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_EMIT
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_enum
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_ENUM
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_then
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_THEN
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_true
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_TRUE
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_when
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_WHEN
                    goto .ret
                end
                r0 = 0
                goto .ret
            end

            if len == 5 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_break
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_BREAK
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_const
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_CONST
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_false
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_FALSE
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_local
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_LOCAL
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_match
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_MATCH
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_while
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_WHILE
                    goto .ret
                end
                r0 = 0
                goto .ret
            end

            if len == 6 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_elseif
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_ELSEIF
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_export
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_EXPORT
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_extern
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_EXTERN
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_import
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_IMPORT
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_region
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_REGION
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_return
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_RETURN
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_shader
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_SHADER
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_struct
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_STRUCT
                    goto .ret
                end
                r0 = 0
                goto .ret
            end

            if len == 8 then
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_continue
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_CONTINUE
                    goto .ret
                end
                a0 := ptr
                a1 := len
                addr.near @a2, .kw_function
                invoke sys.streq_cstr
                if r0 ~= 0 then
                    r0 = defs.KW_FUNCTION
                    goto .ret
                end
            end

            r0 = 0
        .ret:
        end
        ret
    end

.kw_and:      byte "and", 0
.kw_as:       byte "as", 0
.kw_asm:      byte "asm", 0
.kw_break:    byte "break", 0
.kw_const:    byte "const", 0
.kw_continue: byte "continue", 0
.kw_do:       byte "do", 0
.kw_else:     byte "else", 0
.kw_elseif:   byte "elseif", 0
.kw_emit:     byte "emit", 0
.kw_end:      byte "end", 0
.kw_enum:     byte "enum", 0
.kw_export:   byte "export", 0
.kw_extern:   byte "extern", 0
.kw_false:    byte "false", 0
.kw_for:      byte "for", 0
.kw_function: byte "function", 0
.kw_if:       byte "if", 0
.kw_import:   byte "import", 0
.kw_in:       byte "in", 0
.kw_local:    byte "local", 0
.kw_match:    byte "match", 0
.kw_nil:      byte "nil", 0
.kw_not:      byte "not", 0
.kw_or:       byte "or", 0
.kw_pin:      byte "pin", 0
.kw_region:   byte "region", 0
.kw_return:   byte "return", 0
.kw_shader:   byte "shader", 0
.kw_struct:   byte "struct", 0
.kw_then:     byte "then", 0
.kw_true:     byte "true", 0
.kw_when:     byte "when", 0
.kw_while:    byte "while", 0

// ---- Main Lexer Entrypoint ----

align 4
// lexer.lex_all() -> ret0 = 1 if err_cnt == 0 else 0
lex_all:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, line @ abi.s3, lstart @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saw_nl: u64, sp_pos: u64, sp_line: u64, sp_col: u64, sp_k: u64, sp_pstart: u64, sp_val: u64, sp_ovf: u64, sp_ndig: u64, tok_ovf: u64), align 16

            src = mem64[state + defs.State.src_ptr]
            slen = mem64[state + defs.State.src_len]
            pos = 0
            line = 1
            lstart = 0

            t0 = 0
            mem64[state + defs.State.tok_cnt] = t0
            mem64[stack + frame.saw_nl] = t0
            mem64[stack + frame.tok_ovf] = t0

        .loop:
            if pos >=u slen then
                goto .eof
            end

            a0 = mem8[src + pos]

            // Whitespace: ' ', '\t', '\r', '\n'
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
            if a0:32 == 10 then
                pos += 1
                line += 1
                lstart := pos
                t0 = 1
                mem64[stack + frame.saw_nl] = t0
                goto .loop
            end

            // Comments: -- or --[=[ ... ]=]
            if a0:32 == '-' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '-' then
                        goto .do_comment
                    end
                end
            end

            // Record token start position, line, and 1-based column
            mem64[stack + frame.sp_pos] = pos
            mem64[stack + frame.sp_line] = line
            t0 := pos
            t0 -= lstart
            t0 += 1
            mem64[stack + frame.sp_col] = t0

            // Raw payload [=[ ... ]=] (k >= 1 '=' chars) or '['
            if a0:32 == '[' then
                goto .do_lbrack
            end

            // String literal "..."
            if a0:32 == '"' then
                goto .do_string
            end

            // Character literal '...'
            if a0:32 == '\'' then
                goto .do_char
            end

            // Integer literal [0-9]...
            if a0:32 >=s '0' then
                if a0:32 <=s '9' then
                    goto .do_number
                end
            end

            // Identifier or Reserved Keyword
            t1 := a0
            invoke is_ident_start
            if r0 ~= 0 then
                goto .do_ident
            end
            a0 := t1

            // Operators & Punctuation (longest-match)
            // '.' -> '..<', '..', '.*', '.'
            if a0:32 == '.' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '*' then
                        pos += 2
                        a0 = defs.TK_DOT_STAR
                        goto .emit_punct
                    end
                    if a2:32 == '.' then
                        a1 += 1
                        if a1 <u slen then
                            a2 = mem8[src + a1]
                            if a2:32 == '<' then
                                pos += 3
                                a0 = defs.TK_DOT_DOT_LT
                                goto .emit_punct
                            end
                        end
                        pos += 2
                        a0 = defs.TK_DOT_DOT
                        goto .emit_punct
                    end
                end
                pos += 1
                a0 = defs.TK_DOT
                goto .emit_punct
            end

            // '<' -> '<<=', '<<', '<=', '<'
            if a0:32 == '<' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '<' then
                        a1 += 1
                        if a1 <u slen then
                            a2 = mem8[src + a1]
                            if a2:32 == '=' then
                                pos += 3
                                a0 = defs.TK_SHL_EQ
                                goto .emit_punct
                            end
                        end
                        pos += 2
                        a0 = defs.TK_SHL
                        goto .emit_punct
                    end
                    if a2:32 == '=' then
                        pos += 2
                        a0 = defs.TK_LE
                        goto .emit_punct
                    end
                end
                pos += 1
                a0 = defs.TK_LT
                goto .emit_punct
            end

            // '>' -> '>>=', '>>', '>=', '>'
            if a0:32 == '>' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '>' then
                        a1 += 1
                        if a1 <u slen then
                            a2 = mem8[src + a1]
                            if a2:32 == '=' then
                                pos += 3
                                a0 = defs.TK_SHR_EQ
                                goto .emit_punct
                            end
                        end
                        pos += 2
                        a0 = defs.TK_SHR
                        goto .emit_punct
                    end
                    if a2:32 == '=' then
                        pos += 2
                        a0 = defs.TK_GE
                        goto .emit_punct
                    end
                end
                pos += 1
                a0 = defs.TK_GT
                goto .emit_punct
            end

            // 2-char operators ending in '=': ==, ~=, +=, -=, *=, &=, |=, ^=
            a1 := pos
            a1 += 1
            if a1 <u slen then
                a2 = mem8[src + a1]
                if a2:32 == '=' then
                    if a0:32 == '=' then
                        pos += 2
                        a0 = defs.TK_EQEQ
                        goto .emit_punct
                    elseif a0:32 == '~' then
                        pos += 2
                        a0 = defs.TK_NEQ
                        goto .emit_punct
                    elseif a0:32 == '+' then
                        pos += 2
                        a0 = defs.TK_PLUS_EQ
                        goto .emit_punct
                    elseif a0:32 == '-' then
                        pos += 2
                        a0 = defs.TK_MINUS_EQ
                        goto .emit_punct
                    elseif a0:32 == '*' then
                        pos += 2
                        a0 = defs.TK_STAR_EQ
                        goto .emit_punct
                    elseif a0:32 == '&' then
                        pos += 2
                        a0 = defs.TK_AMP_EQ
                        goto .emit_punct
                    elseif a0:32 == '|' then
                        pos += 2
                        a0 = defs.TK_PIPE_EQ
                        goto .emit_punct
                    elseif a0:32 == '^' then
                        pos += 2
                        a0 = defs.TK_CARET_EQ
                        goto .emit_punct
                    end
                end
            end

            // Single-char operators & punctuation
            if a0:32 == '(' then
                a0 = defs.TK_LPAREN
            elseif a0:32 == ')' then
                a0 = defs.TK_RPAREN
            elseif a0:32 == ']' then
                a0 = defs.TK_RBRACK
            elseif a0:32 == '{' then
                a0 = defs.TK_LBRACE
            elseif a0:32 == '}' then
                a0 = defs.TK_RBRACE
            elseif a0:32 == ',' then
                a0 = defs.TK_COMMA
            elseif a0:32 == ';' then
                a0 = defs.TK_SEMI
            elseif a0:32 == ':' then
                a0 = defs.TK_COLON
            elseif a0:32 == '@' then
                a0 = defs.TK_AT
            elseif a0:32 == '+' then
                a0 = defs.TK_PLUS
            elseif a0:32 == '-' then
                a0 = defs.TK_MINUS
            elseif a0:32 == '*' then
                a0 = defs.TK_STAR
            elseif a0:32 == '/' then
                a0 = defs.TK_SLASH
            elseif a0:32 == '%' then
                a0 = defs.TK_PERCENT
            elseif a0:32 == '&' then
                a0 = defs.TK_AMP
            elseif a0:32 == '|' then
                a0 = defs.TK_PIPE
            elseif a0:32 == '^' then
                a0 = defs.TK_CARET
            elseif a0:32 == '~' then
                a0 = defs.TK_TILDE
            elseif a0:32 == '=' then
                a0 = defs.TK_EQ
            else
                // Unexpected character
                a0 := line
                addr.near @a1, .m_bad_char
                invoke sys.diag_err
                pos += 1
                goto .loop
            end
            pos += 1
            goto .emit_punct

        // ---- Comments: -- and --[=[ ... ]=] ----
        .do_comment:
            pos += 2
            if pos <u slen then
                a0 = mem8[src + pos]
                if a0:32 == '[' then
                    // Check for '='* '['
                    a1 := pos
                    a1 += 1
                    a2 = 0
                    while a1 <u slen do
                        a3 = mem8[src + a1]
                        if a3:32 ~= '=' then
                            break
                        end
                        a1 += 1
                        a2 += 1
                    end
                    if a1 <u slen then
                        a3 = mem8[src + a1]
                        if a3:32 == '[' then
                            // Long-bracket block comment of level a2 (k >= 0)
                            mem64[stack + frame.sp_line] = line
                            mem64[stack + frame.sp_k] = a2
                            pos := a1
                            pos += 1
                            goto .bc_scan
                        end
                    end
                end
            end

            // Line comment: skip until '\n' or EOF
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    break
                end
                pos += 1
            end
            goto .loop

        .bc_scan:
            a2 = mem64[stack + frame.sp_k]
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    pos += 1
                    line += 1
                    lstart := pos
                    t0 = 1
                    mem64[stack + frame.saw_nl] = t0
                elseif a0:32 == ']' then
                    // Check for k '=' followed by ']'
                    t0 := pos
                    t0 += 1
                    t0 += a2
                    if t0 <u slen then
                        a1 := pos
                        a1 += 1
                        a3 = 0
                        while a3 <u a2 do
                            a4 = mem8[src + a1]
                            if a4:32 ~= '=' then
                                break
                            end
                            a1 += 1
                            a3 += 1
                        end
                        if a3 == a2 then
                            a4 = mem8[src + a1]
                            if a4:32 == ']' then
                                pos := a1
                                pos += 1
                                goto .loop
                            end
                        end
                    end
                    pos += 1
                else
                    pos += 1
                end
            end

            // Unterminated block comment
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_bc
            invoke sys.diag_err
            goto .eof

        // ---- Raw Payload [=[ ... ]=] or '[' ----
        .do_lbrack:
            a1 := pos
            a1 += 1
            a2 = 0
            while a1 <u slen do
                a3 = mem8[src + a1]
                if a3:32 ~= '=' then
                    break
                end
                a1 += 1
                a2 += 1
            end
            if a2 >=u 1 then
                if a1 <u slen then
                    a3 = mem8[src + a1]
                    if a3:32 == '[' then
                        // Raw block with k = a2 >= 1
                        mem64[stack + frame.sp_k] = a2
                        pos := a1
                        pos += 1
                        mem64[stack + frame.sp_pstart] = pos
                        goto .raw_scan
                    end
                end
            end
            pos += 1
            a0 = defs.TK_LBRACK
            goto .emit_punct

        .raw_scan:
            a2 = mem64[stack + frame.sp_k]
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    pos += 1
                    line += 1
                    lstart := pos
                elseif a0:32 == ']' then
                    t0 := pos
                    t0 += 1
                    t0 += a2
                    if t0 <u slen then
                        a1 := pos
                        a1 += 1
                        a3 = 0
                        while a3 <u a2 do
                            a4 = mem8[src + a1]
                            if a4:32 ~= '=' then
                                break
                            end
                            a1 += 1
                            a3 += 1
                        end
                        if a3 == a2 then
                            a4 = mem8[src + a1]
                            if a4:32 == ']' then
                                t1 = mem64[stack + frame.sp_pstart]
                                a3 := pos
                                a3 -= t1        // payload len
                                a2 := src
                                a2 += t1        // payload ptr
                                pos := a1
                                pos += 1
                                a0 = defs.TK_RAW
                                a1 = 0
                                a4 = 0
                                a5 = 0
                                goto .emit_tok
                            end
                        end
                    end
                    pos += 1
                else
                    pos += 1
                end
            end

            // Unterminated raw block
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_raw
            invoke sys.diag_err
            goto .eof

        // ---- Identifiers & Keywords ----
        .do_ident:
            pos += 1
            while pos <u slen do
                a0 = mem8[src + pos]
                invoke is_ident_cont
                if r0 == 0 then
                    break
                end
                pos += 1
            end
            t0 = mem64[stack + frame.sp_pos]
            a0 := src
            a0 += t0
            a1 := pos
            a1 -= t0
            invoke lookup_kw
            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = 0
            a5 = 0
            if r0 ~= 0 then
                a1 := r0
                a0 = defs.TK_KW
            else
                a1 = 0
                a0 = defs.TK_IDENT
            end
            goto .emit_tok

        // ---- Integer Literals (decimal, 0x hex, 0b binary) ----
        .do_number:
            t0 = 0
            mem64[stack + frame.sp_val] = t0
            mem64[stack + frame.sp_ovf] = t0
            mem64[stack + frame.sp_ndig] = t0

            a0 = mem8[src + pos]
            if a0:32 == '0' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    a2:32 |= 32
                    if a2:32 == 'x' then
                        pos += 2
                        goto .num_hex
                    end
                    if a2:32 == 'b' then
                        pos += 2
                        goto .num_bin
                    end
                end
            end

            // Decimal digits with optional '_'
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '_' then
                    pos += 1
                elseif a0:32 >=s '0' then
                    if a0:32 <=s '9' then
                        a0:32 -= '0'
                        a1 = mem64[stack + frame.sp_val]
                        movi @t0, 1844674407370955161
                        if a1 >u t0 then
                            t1 = 1
                            mem64[stack + frame.sp_ovf] = t1
                        elseif a1 == t0 then
                            if a0 >u 5 then
                                t1 = 1
                                mem64[stack + frame.sp_ovf] = t1
                            end
                        end
                        t0 = 10
                        a1 *= t0
                        a1 += a0
                        mem64[stack + frame.sp_val] = a1
                        t1 = mem64[stack + frame.sp_ndig]
                        t1 += 1
                        mem64[stack + frame.sp_ndig] = t1
                        pos += 1
                    else
                        break
                    end
                else
                    break
                end
            end
            goto .num_finish

        .num_hex:
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '_' then
                    pos += 1
                else
                    invoke hex_val
                    if r0 <s 0 then
                        break
                    end
                    a1 = mem64[stack + frame.sp_val]
                    t0 := a1
                    t0 >>= 60
                    if t0 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.sp_ovf] = t1
                    end
                    a1 <<= 4
                    a1 |= r0
                    mem64[stack + frame.sp_val] = a1
                    t1 = mem64[stack + frame.sp_ndig]
                    t1 += 1
                    mem64[stack + frame.sp_ndig] = t1
                    pos += 1
                end
            end
            goto .num_finish

        .num_bin:
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '_' then
                    pos += 1
                elseif a0:32 == '0' then
                    a1 = mem64[stack + frame.sp_val]
                    t0 := a1
                    t0 >>= 63
                    if t0 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.sp_ovf] = t1
                    end
                    a1 <<= 1
                    mem64[stack + frame.sp_val] = a1
                    t1 = mem64[stack + frame.sp_ndig]
                    t1 += 1
                    mem64[stack + frame.sp_ndig] = t1
                    pos += 1
                elseif a0:32 == '1' then
                    a1 = mem64[stack + frame.sp_val]
                    t0 := a1
                    t0 >>= 63
                    if t0 ~= 0 then
                        t1 = 1
                        mem64[stack + frame.sp_ovf] = t1
                    end
                    a1 <<= 1
                    a1 |= 1
                    mem64[stack + frame.sp_val] = a1
                    t1 = mem64[stack + frame.sp_ndig]
                    t1 += 1
                    mem64[stack + frame.sp_ndig] = t1
                    pos += 1
                else
                    break
                end
            end

        .num_finish:
            // Check for trailing ident/digit characters (e.g., 123abc, 0b102, 0x1g)
            a4 = 0
            if pos <u slen then
                a0 = mem8[src + pos]
                invoke is_ident_cont
                if r0 ~= 0 then
                    a4 = 1
                    while pos <u slen do
                        a0 = mem8[src + pos]
                        invoke is_ident_cont
                        if r0 == 0 then
                            break
                        end
                        pos += 1
                    end
                end
            end
            t0 = mem64[stack + frame.sp_ndig]
            if t0 == 0 then
                a4 = 1
            end
            if a4 ~= 0 then
                a0 = mem64[stack + frame.sp_line]
                addr.near @a1, .m_bad_num
                invoke sys.diag_err
                goto .loop
            end

            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = mem64[stack + frame.sp_val]
            a5 = 0
            t1 = mem64[stack + frame.sp_ovf]
            if t1 ~= 0 then
                a5 = defs.TFLG_OVERFLOW
            end
            a0 = defs.TK_INT
            a1 = 0
            goto .emit_tok

        // ---- Character Literal '...' -> TK_INT ----
        .do_char:
            pos += 1
            if pos >=u slen then
                goto .ch_unterm
            end
            a0 = mem8[src + pos]
            if a0:32 == 10 then
                goto .ch_unterm
            end
            if a0:32 == 13 then
                goto .ch_unterm
            end
            if a0:32 == '\'' then
                pos += 1
                a0 := line
                addr.near @a1, .m_empty_ch
                invoke sys.diag_err
                goto .loop
            end
            if a0:32 == '\\' then
                pos += 1
                a0 := src
                a1 := slen
                a2 := pos
                a3 := line
                invoke parse_escape
                pos := r1
                if r0 <s 0 then
                    goto .ch_skip
                end
                mem64[stack + frame.sp_val] = r0
            else
                mem64[stack + frame.sp_val] = a0
                pos += 1
            end

            if pos >=u slen then
                goto .ch_unterm
            end
            a0 = mem8[src + pos]
            if a0:32 ~= '\'' then
                a0 := line
                addr.near @a1, .m_unterm_ch
                invoke sys.diag_err
                goto .ch_skip
            end
            pos += 1

            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = mem64[stack + frame.sp_val]
            a5 = 0
            a0 = defs.TK_INT
            a1 = 0
            goto .emit_tok

        .ch_unterm:
            a0 := line
            addr.near @a1, .m_unterm_ch
            invoke sys.diag_err
            goto .loop

        .ch_skip:
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    break
                end
                pos += 1
                if a0:32 == '\'' then
                    break
                end
            end
            goto .loop

        // ---- String Literal "..." -> TK_STR ----
        .do_string:
            pos += 1
            mem64[stack + frame.sp_pstart] = pos
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '"' then
                    t0 = mem64[stack + frame.sp_pstart]
                    a2 := src
                    a2 += t0
                    a3 := pos
                    a3 -= t0
                    pos += 1
                    a0 = defs.TK_STR
                    a1 = 0
                    a4 = 0
                    a5 = 0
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
                    a0 := src
                    a1 := slen
                    a2 := pos
                    a3 := line
                    invoke parse_escape
                    pos := r1
                else
                    pos += 1
                end
            end

        .str_unterm:
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_str
            invoke sys.diag_err
            goto .loop

        // ---- Emit Punctuator / Operator Shortcut ----
        // Expects a0 = TK_*
        .emit_punct:
            t0 = mem64[stack + frame.sp_pos]
            a1 = 0
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = 0
            a5 = 0

        // ---- Emit Token ----
        // Expects a0=kind, a1=sub, a2=ptr, a3=len, a4=val, a5=extra_flags
        .emit_tok:
            t0 = mem64[state + defs.State.tok_cnt]
            t1 = mem64[state + defs.State.tok_cap]
            if t1 >u 0 then
                t1 -= 1
            end
            if t0 >=u t1 then
                t1 = mem64[stack + frame.tok_ovf]
                if t1 == 0 then
                    t1 = 1
                    mem64[stack + frame.tok_ovf] = t1
                    a0 = mem64[stack + frame.sp_line]
                    addr.near @a1, .m_tok_ovf
                    invoke sys.diag_err
                end
                goto .eof
            end

            t1 := t0
            t1 <<= 6
            t0 = mem64[state + defs.State.toks]
            t1 += t0

            mem32[t1 + defs.Token.kind] = a0
            mem32[t1 + defs.Token.sub] = a1
            t0 = mem64[stack + frame.sp_line]
            mem32[t1 + defs.Token.line] = t0
            t0 = mem64[stack + frame.sp_col]
            mem32[t1 + defs.Token.col] = t0
            mem32[t1 + defs.Token.len] = a3

            t0 = mem64[stack + frame.saw_nl]
            if t0 ~= 0 then
                a5 |= defs.TFLG_NEWLINE
                t0 = 0
                mem64[stack + frame.saw_nl] = t0
            end
            mem32[t1 + defs.Token.flags] = a5
            mem64[t1 + defs.Token.ptr] = a2
            mem64[t1 + defs.Token.val] = a4
            t0 = 0
            mem64[t1 + defs.Token._pad0] = t0
            mem64[t1 + defs.Token._pad1] = t0
            mem64[t1 + defs.Token._pad2] = t0

            t0 = mem64[state + defs.State.tok_cnt]
            t0 += 1
            mem64[state + defs.State.tok_cnt] = t0
            goto .loop

        // ---- Always Append Final TK_EOF ----
        .eof:
            t0 = mem64[state + defs.State.tok_cnt]
            t1 = mem64[state + defs.State.tok_cap]
            if t0 <u t1 then
                t1 := t0
                t1 <<= 6
                a0 = mem64[state + defs.State.toks]
                t1 += a0
                a0 = defs.TK_EOF
                mem32[t1 + defs.Token.kind] = a0
                a0 = 0
                mem32[t1 + defs.Token.sub] = a0
                mem32[t1 + defs.Token.line] = line
                a1 := pos
                a1 -= lstart
                a1 += 1
                mem32[t1 + defs.Token.col] = a1
                mem32[t1 + defs.Token.len] = a0
                a2 = mem64[stack + frame.saw_nl]
                if a2 ~= 0 then
                    a2 = defs.TFLG_NEWLINE
                end
                mem32[t1 + defs.Token.flags] = a2
                mem64[t1 + defs.Token.ptr] = a0
                mem64[t1 + defs.Token.val] = a0
                mem64[t1 + defs.Token._pad0] = a0
                mem64[t1 + defs.Token._pad1] = a0
                mem64[t1 + defs.Token._pad2] = a0
                t0 += 1
                mem64[state + defs.State.tok_cnt] = t0
            end

            t0 = mem64[state + defs.State.err_cnt]
            if t0 == 0 then
                r0 = 1
            else
                r0 = 0
            end
        end
        ret
    end

.m_bad_char:   byte "unexpected character", 0
.m_unterm_bc:  byte "unterminated block comment", 0
.m_unterm_raw: byte "unterminated raw block", 0
.m_bad_num:    byte "invalid integer literal", 0
.m_empty_ch:   byte "empty char literal", 0
.m_unterm_ch:  byte "unterminated char literal", 0
.m_unterm_str: byte "unterminated string literal", 0
.m_tok_ovf:    byte "too many tokens", 0

// ---- Token Kind Name Table & Dumper ----

align 4
// tok_kind_name(arg0=kind) -> ret0=cstr
tok_kind_name:
    do portable
        let kind @ abi.arg0, res @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        if kind >u defs.TK_INVALID then
            kind = defs.TK_INVALID
        end
        addr.near @t0, .k_off_tbl
        t1 = mem32[t0 + kind * 4]
        addr.near @res, .k_names_base
        res += t1
        ret
    end

align 4
.k_off_tbl:
    dword .k_00 - .k_names_base
    dword .k_01 - .k_names_base
    dword .k_02 - .k_names_base
    dword .k_03 - .k_names_base
    dword .k_04 - .k_names_base
    dword .k_05 - .k_names_base
    dword .k_06 - .k_names_base
    dword .k_07 - .k_names_base
    dword .k_08 - .k_names_base
    dword .k_09 - .k_names_base
    dword .k_10 - .k_names_base
    dword .k_11 - .k_names_base
    dword .k_12 - .k_names_base
    dword .k_13 - .k_names_base
    dword .k_14 - .k_names_base
    dword .k_15 - .k_names_base
    dword .k_16 - .k_names_base
    dword .k_17 - .k_names_base
    dword .k_18 - .k_names_base
    dword .k_19 - .k_names_base
    dword .k_20 - .k_names_base
    dword .k_21 - .k_names_base
    dword .k_22 - .k_names_base
    dword .k_23 - .k_names_base
    dword .k_24 - .k_names_base
    dword .k_25 - .k_names_base
    dword .k_26 - .k_names_base
    dword .k_27 - .k_names_base
    dword .k_28 - .k_names_base
    dword .k_29 - .k_names_base
    dword .k_30 - .k_names_base
    dword .k_31 - .k_names_base
    dword .k_32 - .k_names_base
    dword .k_33 - .k_names_base
    dword .k_34 - .k_names_base
    dword .k_35 - .k_names_base
    dword .k_36 - .k_names_base
    dword .k_37 - .k_names_base
    dword .k_38 - .k_names_base
    dword .k_39 - .k_names_base
    dword .k_40 - .k_names_base
    dword .k_41 - .k_names_base
    dword .k_42 - .k_names_base
    dword .k_43 - .k_names_base
    dword .k_44 - .k_names_base
    dword .k_45 - .k_names_base
    dword .k_46 - .k_names_base

.k_names_base:
.k_00: byte "EOF", 0
.k_01: byte "IDENT", 0
.k_02: byte "KW", 0
.k_03: byte "INT", 0
.k_04: byte "STR", 0
.k_05: byte "RAW", 0
.k_06: byte "LPAREN", 0
.k_07: byte "RPAREN", 0
.k_08: byte "LBRACK", 0
.k_09: byte "RBRACK", 0
.k_10: byte "LBRACE", 0
.k_11: byte "RBRACE", 0
.k_12: byte "COMMA", 0
.k_13: byte "SEMI", 0
.k_14: byte "COLON", 0
.k_15: byte "DOT", 0
.k_16: byte "DOT_STAR", 0
.k_17: byte "DOT_DOT", 0
.k_18: byte "DOT_DOT_LT", 0
.k_19: byte "AT", 0
.k_20: byte "PLUS", 0
.k_21: byte "MINUS", 0
.k_22: byte "STAR", 0
.k_23: byte "SLASH", 0
.k_24: byte "PERCENT", 0
.k_25: byte "AMP", 0
.k_26: byte "PIPE", 0
.k_27: byte "CARET", 0
.k_28: byte "TILDE", 0
.k_29: byte "SHL", 0
.k_30: byte "SHR", 0
.k_31: byte "EQ", 0
.k_32: byte "EQEQ", 0
.k_33: byte "NEQ", 0
.k_34: byte "LT", 0
.k_35: byte "LE", 0
.k_36: byte "GT", 0
.k_37: byte "GE", 0
.k_38: byte "PLUS_EQ", 0
.k_39: byte "MINUS_EQ", 0
.k_40: byte "STAR_EQ", 0
.k_41: byte "AMP_EQ", 0
.k_42: byte "PIPE_EQ", 0
.k_43: byte "CARET_EQ", 0
.k_44: byte "SHL_EQ", 0
.k_45: byte "SHR_EQ", 0
.k_46: byte "INVALID", 0

align 4
// lexer.dump_tokens() — dumps 0 .. state.tok_cnt - 1 into OutBuf via sys.out_*
dump_tokens:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r0 @ abi.ret0
        let toks @ abi.s0, cnt @ abi.s1, idx @ abi.s2, tp @ abi.s3, kind @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            toks = mem64[state + defs.State.toks]
            cnt = mem64[state + defs.State.tok_cnt]
            idx = 0

            while idx <u cnt do
                tp := idx
                tp <<= 6
                tp += toks

                // <line>:<col> <KIND>
                a0 = mem32[tp + defs.Token.line]
                invoke sys.out_u64
                a0 = ':'
                invoke sys.out_ch
                a0 = mem32[tp + defs.Token.col]
                invoke sys.out_u64
                a0 = ' '
                invoke sys.out_ch

                kind = mem32[tp + defs.Token.kind]
                a0 := kind
                invoke tok_kind_name
                a0 := r0
                invoke sys.out_cstr

                // Optional payload: integer value, quoted string, or raw lexeme
                if kind == defs.TK_INT then
                    a0 = ' '
                    invoke sys.out_ch
                    a0 = mem64[tp + defs.Token.val]
                    invoke sys.out_u64
                elseif kind == defs.TK_STR then
                    a0 = ' '
                    invoke sys.out_ch
                    a0 = '"'
                    invoke sys.out_ch
                    a0 = mem64[tp + defs.Token.ptr]
                    a1 = mem32[tp + defs.Token.len]
                    invoke sys.out_bytes
                    a0 = '"'
                    invoke sys.out_ch
                elseif kind ~= defs.TK_EOF then
                    a1 = mem32[tp + defs.Token.len]
                    if a1 ~= 0 then
                        a0 = ' '
                        invoke sys.out_ch
                        a0 = mem64[tp + defs.Token.ptr]
                        a1 = mem32[tp + defs.Token.len]
                        invoke sys.out_bytes
                    end
                end

                invoke sys.out_nl
                idx += 1
            end
        end
        ret
    end
