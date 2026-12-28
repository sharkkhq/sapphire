// tools/hydro/lexer.asm — Hydro Lexer (Pure Portable Sapphire Assembly)
// Exports:
//   lexer.tokenize() -> ok: abi.ret0     (1 if state.err_cnt == 0, else 0)
//   lexer.dump_tokens()

// ---- Function Contracts ----

contract hex_val
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  flags
    stack_max 0
    stack_net 0
    ensures   ((old(abi.arg0) & 255) >=u 48 && (old(abi.arg0) & 255) <=u 57) ==> (abi.ret0 == (old(abi.arg0) & 255) - 48)
    ensures   ((old(abi.arg0) & 255) >=u 65 && (old(abi.arg0) & 255) <=u 70) ==> (abi.ret0 == (old(abi.arg0) & 255) - 55)
    ensures   ((old(abi.arg0) & 255) >=u 97 && (old(abi.arg0) & 255) <=u 102) ==> (abi.ret0 == (old(abi.arg0) & 255) - 87)
    ensures   (!((old(abi.arg0) & 255) >=u 48 && (old(abi.arg0) & 255) <=u 57) && !((old(abi.arg0) & 255) >=u 65 && (old(abi.arg0) & 255) <=u 70) && !((old(abi.arg0) & 255) >=u 97 && (old(abi.arg0) & 255) <=u 102)) ==> (abi.ret0 == -1)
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
    stack_max 0
    stack_net 0
end

contract _hydro_scan_str_swar
    inputs    abi.arg0, abi.arg1, abi.arg2
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 48
    stack_net 0
end

contract tokenize
    inputs    state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 2048
    stack_net 0
end

BI_WORDS = 32
BI_BYTES = 256

contract bi_zero
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract bi_is_zero
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, flags
    stack_max 0
    stack_net 0
end

contract bi_bitlen
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract bi_cmp
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract bi_sub
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end

contract bi_shl1
    inputs    abi.arg0
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, flags
    stack_max 0
    stack_net 0
end

contract bi_shl
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract bi_mul_u32_add
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract bi_mul_pow10
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 64
    stack_net 0
end

contract pack_ratio
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract parse_dec_float
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1408
    stack_net 0
end

contract kind_name
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.t0, abi.t1, flags
    stack_max 0
    stack_net 0
end

contract grow_toks
    inputs    state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract dump_tokens
    inputs    state
    clobbers  abi.ret0, abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 1024
    stack_net 0
end

// ---- Leaf Character Helpers ----

align 4
// hex_val(arg0=ch) -> ret0=0..15 or -1
hex_val:
    do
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

// ---- Escape Sequence Parser ----

align 4
// parse_escape(arg0=src, arg1=slen, arg2=pos_after_backslash, arg3=line)
//   -> ret0=byte (0..255) or -1 on error, ret1=new_pos
parse_escape:
    do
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
                goto .unterm_esc
            end

            t0 = mem8[src + pos]
            if t0:32 == 10 then
                goto .unterm_esc
            end
            if t0:32 == 13 then
                goto .unterm_esc
            end
            pos += 1

            match t0
            when '\\', '"', '\'' then
                r0 := t0
                r1 := pos
                goto .ret
            when 'n' then
                r0 = 10
                r1 := pos
                goto .ret
            when 'r' then
                r0 = 13
                r1 := pos
                goto .ret
            when 't' then
                r0 = 9
                r1 := pos
                goto .ret
            when '0' then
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
            invoke hsys.diag_err
            r0 = -1
            r1 := pos
            goto .ret

        .unterm_esc:
            a0 := line
            addr.near @a1, .m_unterm_esc
            invoke hsys.diag_err
            r0 = -1
            r1 := pos
            goto .ret

        .bad_hex:
            a0 := line
            addr.near @a1, .m_bad_hex
            invoke hsys.diag_err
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
// lookup_kw(arg0=ptr, arg1=len) -> ret0=defs.KW_* or 0 (leaf, (len, first_char) dispatch)
lookup_kw:
    do
        let ptr @ abi.arg0, len @ abi.arg1, c0 @ abi.arg2
        let cand @ abi.arg3, kw_id @ abi.arg4, c1 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0

        if len == 2 then
            c0 = mem8[ptr]
            c1 = mem8[ptr + 1]
            if c0:32 == 'i' then
                if c1:32 == 'f' then
                    r0 = defs.KW_IF
                    ret
                end
                if c1:32 == 'n' then
                    r0 = defs.KW_IN
                    ret
                end
            elseif c0:32 == 'a' then
                if c1:32 == 's' then
                    r0 = defs.KW_AS
                    ret
                end
            elseif c0:32 == 'd' then
                if c1:32 == 'o' then
                    r0 = defs.KW_DO
                    ret
                end
            elseif c0:32 == 'o' then
                if c1:32 == 'r' then
                    r0 = defs.KW_OR
                    ret
                end
            end
            r0 = 0
            ret
        end

        if len == 3 then
            c0 = mem8[ptr]
            if c0:32 == 'e' then
                addr.near @cand, .kw_end
                kw_id = defs.KW_END
                goto .check_one
            elseif c0:32 == 'a' then
                c1 = mem8[ptr + 1]
                if c1:32 == 'n' then
                    addr.near @cand, .kw_and
                    kw_id = defs.KW_AND
                    goto .check_one
                elseif c1:32 == 's' then
                    addr.near @cand, .kw_asm
                    kw_id = defs.KW_ASM
                    goto .check_one
                end
            elseif c0:32 == 'f' then
                addr.near @cand, .kw_for
                kw_id = defs.KW_FOR
                goto .check_one
            elseif c0:32 == 'n' then
                c1 = mem8[ptr + 1]
                if c1:32 == 'i' then
                    addr.near @cand, .kw_nil
                    kw_id = defs.KW_NIL
                    goto .check_one
                elseif c1:32 == 'o' then
                    addr.near @cand, .kw_not
                    kw_id = defs.KW_NOT
                    goto .check_one
                end
            elseif c0:32 == 'p' then
                addr.near @cand, .kw_pin
                kw_id = defs.KW_PIN
                goto .check_one
            end
            r0 = 0
            ret
        end

        if len == 4 then
            c0 = mem8[ptr]
            if c0:32 == 'e' then
                c1 = mem8[ptr + 1]
                if c1:32 == 'l' then
                    addr.near @cand, .kw_else
                    kw_id = defs.KW_ELSE
                    goto .check_one
                elseif c1:32 == 'm' then
                    addr.near @cand, .kw_emit
                    kw_id = defs.KW_EMIT
                    goto .check_one
                elseif c1:32 == 'n' then
                    addr.near @cand, .kw_enum
                    kw_id = defs.KW_ENUM
                    goto .check_one
                end
            elseif c0:32 == 't' then
                c1 = mem8[ptr + 1]
                if c1:32 == 'h' then
                    addr.near @cand, .kw_then
                    kw_id = defs.KW_THEN
                    goto .check_one
                elseif c1:32 == 'r' then
                    addr.near @cand, .kw_true
                    kw_id = defs.KW_TRUE
                    goto .check_one
                end
            elseif c0:32 == 'w' then
                addr.near @cand, .kw_when
                kw_id = defs.KW_WHEN
                goto .check_one
            end
            r0 = 0
            ret
        end

        if len == 5 then
            c0 = mem8[ptr]
            if c0:32 == 'l' then
                addr.near @cand, .kw_local
                kw_id = defs.KW_LOCAL
                goto .check_one
            elseif c0:32 == 'c' then
                addr.near @cand, .kw_const
                kw_id = defs.KW_CONST
                goto .check_one
            elseif c0:32 == 'w' then
                addr.near @cand, .kw_while
                kw_id = defs.KW_WHILE
                goto .check_one
            elseif c0:32 == 'f' then
                addr.near @cand, .kw_false
                kw_id = defs.KW_FALSE
                goto .check_one
            elseif c0:32 == 'b' then
                addr.near @cand, .kw_break
                kw_id = defs.KW_BREAK
                goto .check_one
            elseif c0:32 == 'm' then
                addr.near @cand, .kw_match
                kw_id = defs.KW_MATCH
                goto .check_one
            end
            r0 = 0
            ret
        end

        if len == 6 then
            c0 = mem8[ptr]
            if c0:32 == 'r' then
                c1 = mem8[ptr + 2]
                if c1:32 == 't' then
                    addr.near @cand, .kw_return
                    kw_id = defs.KW_RETURN
                    goto .check_one
                elseif c1:32 == 'g' then
                    addr.near @cand, .kw_region
                    kw_id = defs.KW_REGION
                    goto .check_one
                end
            elseif c0:32 == 'e' then
                c1 = mem8[ptr + 1]
                if c1:32 == 'l' then
                    addr.near @cand, .kw_elseif
                    kw_id = defs.KW_ELSEIF
                    goto .check_one
                elseif c1:32 == 'x' then
                    c1 = mem8[ptr + 2]
                    if c1:32 == 'p' then
                        addr.near @cand, .kw_export
                        kw_id = defs.KW_EXPORT
                        goto .check_one
                    elseif c1:32 == 't' then
                        addr.near @cand, .kw_extern
                        kw_id = defs.KW_EXTERN
                        goto .check_one
                    end
                end
            elseif c0:32 == 's' then
                c1 = mem8[ptr + 1]
                if c1:32 == 't' then
                    addr.near @cand, .kw_struct
                    kw_id = defs.KW_STRUCT
                    goto .check_one
                elseif c1:32 == 'h' then
                    addr.near @cand, .kw_shader
                    kw_id = defs.KW_SHADER
                    goto .check_one
                end
            elseif c0:32 == 'i' then
                addr.near @cand, .kw_import
                kw_id = defs.KW_IMPORT
                goto .check_one
            end
            r0 = 0
            ret
        end

        if len == 8 then
            c0 = mem8[ptr]
            if c0:32 == 'f' then
                addr.near @cand, .kw_function
                kw_id = defs.KW_FUNCTION
                goto .check_one
            elseif c0:32 == 'c' then
                addr.near @cand, .kw_continue
                kw_id = defs.KW_CONTINUE
                goto .check_one
            end
        end

        r0 = 0
        ret

    .check_one:
        // Byte 0 already matched; verify bytes 1 .. len-1 against cand
        t0 = 1
        while t0 <u len do
            c1 = mem8[ptr + t0]
            t1 = mem8[cand + t0]
            if c1:32 ~= t1:32 then
                r0 = 0
                ret
            end
            t0 += 1
        end
        r0 := kw_id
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
// grow_toks() — doubles State.toks via mmap_anon + copy + munmap_anon
align 4
grow_toks:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0
        let s_old @ abi.s0, s_ocap @ abi.s1, s_cnt @ abi.s2, s_ncap @ abi.s3, s_new @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_old = mem64[state + defs.State.toks]
            s_ocap = mem64[state + defs.State.tok_cap]
            s_cnt = mem64[state + defs.State.tok_cnt]
            s_ncap := s_ocap
            if s_ncap == 0 then
                movi @s_ncap, defs.TOK_INIT_CAP
            else
                s_ncap <<= 1
            end
            a0 := s_ncap
            a0 <<= 6
            t0 := a0
            t0 >>= 6
            if t0 ~= s_ncap then
                t0 = mem64[state + defs.State.embedded_mode]
                if t0 ~= 0 then
                    t0 = 1
                    mem64[state + defs.State.fatal_err] = t0
                    t0 = mem64[state + defs.State.err_cnt]
                    t0 += 1
                    mem64[state + defs.State.err_cnt] = t0
                    t0 = mem64[state + defs.State.last_err_msg]
                    if t0 == 0 then
                        addr.near @t0, .s_tok_oom
                        mem64[state + defs.State.last_err_msg] = t0
                        t0 = mem64[state + defs.State.src_path]
                        mem64[state + defs.State.last_err_file] = t0
                    end
                    goto .gt_ret
                end
                a0 = 2
                addr.near @a1, .s_tok_oom
                invoke hsys.write_cstr
                a0 = 2
                invoke hsys.exit
            end
            invoke hsys.mmap_anon
            if r0 == 0 then
                goto .gt_ret
            end
            s_new := r0
            // Copy s_cnt * 64 bytes
            a0 := s_new
            a1 := s_old
            a2 := s_cnt
            a2 <<= 6
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a0] = t0
                a0 += 8
                a1 += 8
                a2 -= 8
            end
            mem64[state + defs.State.toks] = s_new
            mem64[state + defs.State.tok_cap] = s_ncap
            a0 := s_old
            a1 := s_ocap
            a1 <<= 6
            invoke hsys.munmap_anon
        .gt_ret:
        end
        ret
    end
.s_tok_oom: byte "fatal: token buffer overflow\n", 0

align 4
// lexer.tokenize() -> ret0 = 1 if err_cnt == 0 else 0
tokenize:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let a4 @ abi.arg4, a5 @ abi.arg5, t0 @ abi.t0, t1 @ abi.t1
        let r0 @ abi.ret0, r1 @ abi.ret1
        let src @ abi.s0, slen @ abi.s1, pos @ abi.s2, line @ abi.s3, lstart @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(saw_nl: u64, sp_pos: u64, sp_line: u64, sp_col: u64, sp_k: u64, sp_pstart: u64, sp_val: u64, sp_val2: u64, tok_ovf: u64, gt_a0: u64, gt_a1: u64, gt_a2: u64, gt_a3: u64, gt_a4: u64, gt_a5: u64), align 16

            src = mem64[state + defs.State.src_ptr]
            slen = mem64[state + defs.State.src_len]
            pos = 0
            line = 1
            lstart = 0

            t0 = 0
            mem64[state + defs.State.tok_cnt] = t0
            mem64[stack + frame.saw_nl] = t0
            mem64[stack + frame.sp_val2] = t0
            mem64[stack + frame.tok_ovf] = t0

			// Zero capacity marks a borrowed stream: never overwrite or unmap it.
			t1 = mem64[state + defs.State.tok_cap]
			if t1 == 0 then
				mem64[state + defs.State.toks] = t1
			end
            // Pre-size token buffer from src_len so large inputs skip repeated grow_toks copies
            t0 := slen
            t0 >>= 1
            t0 += 256
            t1 = mem64[state + defs.State.tok_cap]
            if t0 >u t1 then
                a0 := t0
                a0 <<= 6
                a1 := a0
                a1 >>= 6
                if a1 == t0 then
                    mem64[stack + frame.sp_k] = t0
                    invoke hsys.mmap_anon
                    if r0 ~= 0 then
                        a1 = mem64[state + defs.State.toks]
                        a2 = mem64[state + defs.State.tok_cap]
                        mem64[state + defs.State.toks] = r0
                        t0 = mem64[stack + frame.sp_k]
                        mem64[state + defs.State.tok_cap] = t0
                        if a1 ~= 0 then
                            a0 := a1
                            a1 := a2
                            a1 <<= 6
                            invoke hsys.munmap_anon
                        end
                    end
                end
            end

        .loop:
            // Tight inner whitespace loop for spaces/tabs/CR/LF
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == ' ' then
                    pos += 1
                elseif a0:32 == 9 then
                    pos += 1
                elseif a0:32 == 10 then
                    pos += 1
                    line += 1
                    lstart := pos
                    t0 = 1
                    mem64[stack + frame.saw_nl] = t0
                elseif a0:32 == 13 then
                    pos += 1
                else
                    goto .tok_start
                end
            end
            goto .eof

        .tok_start:
            // Comments: // or /* ... */
            if a0:32 == '/' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '/' then
                        goto .line_comment
                    end
                    if a2:32 == '*' then
                        goto .block_comment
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

            // Fast path: Identifier / Keyword [A-Za-z_] or Integer literal [0-9] (~60%+ of all tokens)
            addr.near @a1, .ch_class_lut
            a2 = mem8[a1 + a0]
            if a2:32 == 2 then
                goto .do_ident
            end
            if a2:32 == 1 then
                goto .do_number
            end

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
                    elseif a0:32 == '/' then
                        pos += 2
                        a0 = defs.TK_SLASH_EQ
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
            match a0
            when '(' then
                a0 = defs.TK_LPAREN
            when ')' then
                a0 = defs.TK_RPAREN
            when ']' then
                a0 = defs.TK_RBRACK
            when '{' then
                a0 = defs.TK_LBRACE
            when '}' then
                a0 = defs.TK_RBRACE
            when ',' then
                a0 = defs.TK_COMMA
            when ';' then
                a0 = defs.TK_SEMI
            when ':' then
                a0 = defs.TK_COLON
            when '@' then
                a0 = defs.TK_AT
            when '+' then
                a0 = defs.TK_PLUS
            when '-' then
                a0 = defs.TK_MINUS
            when '*' then
                a0 = defs.TK_STAR
            when '/' then
                a0 = defs.TK_SLASH
            when '%' then
                a0 = defs.TK_PERCENT
            when '&' then
                a0 = defs.TK_AMP
            when '|' then
                a0 = defs.TK_PIPE
            when '^' then
                a0 = defs.TK_CARET
            when '~' then
                a0 = defs.TK_TILDE
            when '=' then
                a0 = defs.TK_EQ
            else
                // Unexpected character
                a0 := line
                addr.near @a1, .m_bad_char
                invoke hsys.diag_err
                pos += 1
                goto .loop
            end
            pos += 1
            goto .emit_punct

        // ---- Comments: // and /* ... */ ----
        .line_comment:
            // Line comment: 64-bit SWAR 8-byte parallel scan until '\n' or EOF
            pos += 2
            if slen >=u 8 then
                a4 = slen
                a4 -= 8
                movi @a1, 0x0a0a0a0a0a0a0a0a
                movi @a2, 0x0101010101010101
                movi @a3, 0x8080808080808080
                while pos <=u a4 do
                    a0 = mem64[src + pos]
                    a0 ~= a1
                    a5 = a0
                    a5 -= a2
                    a0 = ~a0
                    a5 &= a0
                    a5 &= a3
                    if a5 ~= 0 then
                        break
                    end
                    pos += 8
                end
            end
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    break
                end
                pos += 1
            end
            goto .loop

        .block_comment:
            // Non-nesting block comment: SWAR 8-byte scan for '*' or '\n'
            mem64[stack + frame.sp_line] = line
            pos += 2
            .bc_loop:
            a5 = slen
            if a5 <u 8 then
                goto .bc_tail
            end
            a5 -= 8
            if pos >u a5 then
                goto .bc_tail
            end
            movi @a1, 0x2a2a2a2a2a2a2a2a
            movi @a2, 0x0101010101010101
            movi @a3, 0x8080808080808080
            movi @a4, 0x0a0a0a0a0a0a0a0a
            while pos <=u a5 do
                a0 = mem64[src + pos]
                a0 ~= a1
                t1 = a0
                t1 -= a2
                a0 = ~a0
                t1 &= a0
                t1 &= a3
                a0 = mem64[src + pos]
                a0 ~= a4
                t0 = a0
                t0 -= a2
                a0 = ~a0
                t0 &= a0
                t0 &= a3
                t1 |= t0
                if t1 ~= 0 then
                    a0 = ctz64(t1)
                    a0 >>= 3
                    pos += a0
                    goto .bc_body
                end
                pos += 8
            end
            .bc_tail:
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    pos += 1
                    line += 1
                    lstart := pos
                    t0 = 1
                    mem64[stack + frame.saw_nl] = t0
                    continue
                end
                if a0:32 == '*' then
                    a1 := pos
                    a1 += 1
                    if a1 <u slen then
                        a2 = mem8[src + a1]
                        if a2:32 == '/' then
                            pos += 2
                            goto .loop
                        end
                    end
                    pos += 1
                    continue
                end
                pos += 1
            end
            goto .bc_unterm
            .bc_body:
            a0 = mem8[src + pos]
            if a0:32 == 10 then
                pos += 1
                line += 1
                lstart := pos
                t0 = 1
                mem64[stack + frame.saw_nl] = t0
                goto .bc_loop
            end
            if a0:32 == '*' then
                a1 := pos
                a1 += 1
                if a1 <u slen then
                    a2 = mem8[src + a1]
                    if a2:32 == '/' then
                        pos += 2
                        goto .loop
                    end
                end
                pos += 1
                goto .bc_loop
            end
            pos += 1
            goto .bc_tail
            .bc_unterm:
            // Unterminated block comment
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_bc
            invoke hsys.diag_err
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
            // SWAR 8-byte scan for ']' or '\n' with exact line/column tracking
            .raw_loop:
            a5 = slen
            if a5 <u 8 then
                goto .raw_tail
            end
            a5 -= 8
            if pos >u a5 then
                goto .raw_tail
            end
            movi @a1, 0x5d5d5d5d5d5d5d5d
            movi @a2, 0x0101010101010101
            movi @a3, 0x8080808080808080
            movi @a4, 0x0a0a0a0a0a0a0a0a
            while pos <=u a5 do
                a0 = mem64[src + pos]
                a0 ~= a1
                t1 = a0
                t1 -= a2
                a0 = ~a0
                t1 &= a0
                t1 &= a3
                a0 = mem64[src + pos]
                a0 ~= a4
                t0 = a0
                t0 -= a2
                a0 = ~a0
                t0 &= a0
                t0 &= a3
                t1 |= t0
                if t1 ~= 0 then
                    a0 = ctz64(t1)
                    a0 >>= 3
                    pos += a0
                    goto .raw_single
                end
                pos += 8
            end
            goto .raw_tail
            .raw_single:
            a0 = mem8[src + pos]
            if a0:32 == 10 then
                pos += 1
                line += 1
                lstart := pos
                goto .raw_loop
            end
            a2 = mem64[stack + frame.sp_k]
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
            goto .raw_loop
            .raw_tail:
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == 10 then
                    pos += 1
                    line += 1
                    lstart := pos
                    continue
                end
                if a0:32 ~= ']' then
                    pos += 1
                    continue
                end
                a2 = mem64[stack + frame.sp_k]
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
            end

            // Unterminated raw block
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_raw
            invoke hsys.diag_err
            goto .eof

        // ---- Identifiers & Keywords ----
        .do_ident:
            addr.near @a1, .ch_class_lut
            pos += 1
            // Fast unrolled 8-byte continuation probe; short identifiers stay branch-light scalar
            a4 = pos
            a4 += 8
            if a4 >u slen then
                goto .ident_scalar
            end
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            a0 = mem8[src + pos]
            a2 = mem8[a1 + a0]
            if a2:32 == 0 then
                goto .ident_done
            end
            pos += 1
            .ident_scalar:
            while pos <u slen do
                a0 = mem8[src + pos]
                a2 = mem8[a1 + a0]
                if a2:32 == 0 then
                    break
                end
                pos += 1
            end
            .ident_done:
            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = 0
            a5 = 0
            if a3 <u 2 then
                a1 = 0
                a0 = defs.TK_IDENT
                goto .emit_tok
            end
            if a3 >u 8 then
                a1 = 0
                a0 = defs.TK_IDENT
                goto .emit_tok
            end
            a0 := a2
            a1 := a3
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
        // Keeps val in a1, ovf in a2, ndig in a3 across all digit loops (zero per-digit spills).
        .do_number:
            a1 = 0              // val
            a2 = 0              // ovf
            a3 = 0              // ndig

            a0 = mem8[src + pos]
            if a0:32 == '0' then
                t0 := pos
                t0 += 1
                if t0 <u slen then
                    t1 = mem8[src + t0]
                    t1:32 |= 32
                    if t1:32 == 'x' then
                        pos += 2
                        goto .num_hex
                    end
                    if t1:32 == 'b' then
                        pos += 2
                        goto .num_bin
                    end
                end
            end

            // Decimal digits with optional '_'
            movi @a4, 1844674407370955161
            a5 = 10
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '_' then
                    pos += 1
                elseif a0:32 >=s '0' then
                    if a0:32 <=s '9' then
                        a0:32 -= '0'
                        if a1 >u a4 then
                            a2 = 1
                        elseif a1 == a4 then
                            if a0 >u 5 then
                                a2 = 1
                            end
                        end
                        a1 *= a5
                        a1 += a0
                        a3 += 1
                        pos += 1
                    else
                        break
                    end
                else
                    break
                end
            end
            // Check for decimal float literal: '.' followed by ASCII digit '0'..'9', or exponent 'e'/'E'
            if pos <u slen then
                a0 = mem8[src + pos]
                if a0:32 == '.' then
                    t0 := pos
                    t0 += 1
                    if t0 <u slen then
                        t1 = mem8[src + t0]
                        if t1:32 >=s '0' then
                            if t1:32 <=s '9' then
                                goto .do_float
                            end
                        end
                    end
                else
                    t0 := a0
                    t0:32 |= 32
                    if t0:32 == 'e' then
                        goto .do_float
                    end
                end
            end
            goto .num_finish

        .do_float:
            // Scan optional fractional part '.' [0-9_]+
            if pos <u slen then
                a0 = mem8[src + pos]
                if a0:32 == '.' then
                    pos += 1
                    while pos <u slen do
                        a0 = mem8[src + pos]
                        if a0:32 == '_' then
                            pos += 1
                        elseif a0:32 >=s '0' then
                            if a0:32 <=s '9' then
                                pos += 1
                            else
                                break
                            end
                        else
                            break
                        end
                    end
                end
            end
            // Scan optional exponent ('e'|'E') ['+'|'-'] [0-9_]+
            a4 = 0              // error flag
            if pos <u slen then
                a0 = mem8[src + pos]
                t0 := a0
                t0:32 |= 32
                if t0:32 == 'e' then
                    pos += 1
                    if pos <u slen then
                        a0 = mem8[src + pos]
                        if a0:32 == '+' then
                            pos += 1
                        elseif a0:32 == '-' then
                            pos += 1
                        end
                    end
                    a3 = 0      // exp digit count
                    while pos <u slen do
                        a0 = mem8[src + pos]
                        if a0:32 == '_' then
                            pos += 1
                        elseif a0:32 >=s '0' then
                            if a0:32 <=s '9' then
                                a3 += 1
                                pos += 1
                            else
                                break
                            end
                        else
                            break
                        end
                    end
                    if a3 == 0 then
                        a4 = 1
                    end
                end
            end
            // Check for trailing ident/digit characters
            if pos <u slen then
                addr.near @a5, .ch_class_lut
                a0 = mem8[src + pos]
                t0 = mem8[a5 + a0]
                if t0:32 ~= 0 then
                    a4 = 1
                    pos += 1
                    while pos <u slen do
                        a0 = mem8[src + pos]
                        t0 = mem8[a5 + a0]
                        if t0:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                end
            end
            if a4 ~= 0 then
                a0 = mem64[stack + frame.sp_line]
                addr.near @a1, .m_bad_flt
                invoke hsys.diag_err
                goto .loop
            end
            // Convert slice [sp_pos .. pos) to exact IEEE-754 f64 and f32 bits in a single pass
            t0 = mem64[stack + frame.sp_pos]
            a0 := src
            a0 += t0
            a1 := pos
            a1 -= t0
            invoke parse_dec_float
            mem64[stack + frame.sp_val] = r0
            mem64[stack + frame.sp_val2] = r1

            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
            a4 = mem64[stack + frame.sp_val]
            a5 = 0
            a0 = defs.TK_FLOAT
            a1 = 0
            goto .emit_tok

        .num_hex:
            addr.near @a5, .hex_val_lut
            while pos <u slen do
                a0 = mem8[src + pos]
                if a0:32 == '_' then
                    pos += 1
                else
                    t0 = mem8[a5 + a0]
                    if t0:32 >u 15 then
                        break
                    end
                    t1 := a1
                    t1 >>= 60
                    if t1 ~= 0 then
                        a2 = 1
                    end
                    a1 <<= 4
                    a1 |= t0
                    a3 += 1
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
                    t0 := a1
                    t0 >>= 63
                    if t0 ~= 0 then
                        a2 = 1
                    end
                    a1 <<= 1
                    a3 += 1
                    pos += 1
                elseif a0:32 == '1' then
                    t0 := a1
                    t0 >>= 63
                    if t0 ~= 0 then
                        a2 = 1
                    end
                    a1 <<= 1
                    a1 |= 1
                    a3 += 1
                    pos += 1
                else
                    break
                end
            end

        .num_finish:
            // On entry: a1=val, a2=ovf, a3=ndig
            // Check for trailing ident/digit characters (e.g., 123abc, 0b102, 0x1g)
            a4 = 0
            if pos <u slen then
                addr.near @a5, .ch_class_lut
                a0 = mem8[src + pos]
                t0 = mem8[a5 + a0]
                if t0:32 ~= 0 then
                    a4 = 1
                    pos += 1
                    while pos <u slen do
                        a0 = mem8[src + pos]
                        t0 = mem8[a5 + a0]
                        if t0:32 == 0 then
                            break
                        end
                        pos += 1
                    end
                end
            end
            if a3 == 0 then
                a4 = 1
            end
            if a4 ~= 0 then
                a0 = mem64[stack + frame.sp_line]
                addr.near @a1, .m_bad_num
                invoke hsys.diag_err
                goto .loop
            end

            a4 := a1
            a5 = 0
            if a2 ~= 0 then
                a5 = defs.TFLG_OVERFLOW
            end
            t0 = mem64[stack + frame.sp_pos]
            a2 := src
            a2 += t0
            a3 := pos
            a3 -= t0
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
                invoke hsys.diag_err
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
                invoke hsys.diag_err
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
            invoke hsys.diag_err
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
            .str_scan:
            a4 = slen
            a4 -= pos
            if a4 <u 32 then
                goto .str_scalar
            end
            a0 := src
            a1 := pos
            a2 := slen
            invoke _hydro_scan_str_swar
            pos := r0
            .str_scalar:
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
                    goto .str_scan
                else
                    pos += 1
                end
            end

        .str_unterm:
            a0 = mem64[stack + frame.sp_line]
            addr.near @a1, .m_unterm_str
            invoke hsys.diag_err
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
                mem64[stack + frame.gt_a0] = a0
                mem64[stack + frame.gt_a1] = a1
                mem64[stack + frame.gt_a2] = a2
                mem64[stack + frame.gt_a3] = a3
                mem64[stack + frame.gt_a4] = a4
                mem64[stack + frame.gt_a5] = a5
                invoke grow_toks
                a0 = mem64[stack + frame.gt_a0]
                a1 = mem64[stack + frame.gt_a1]
                a2 = mem64[stack + frame.gt_a2]
                a3 = mem64[stack + frame.gt_a3]
                a4 = mem64[stack + frame.gt_a4]
                a5 = mem64[stack + frame.gt_a5]
                t0 = mem64[state + defs.State.tok_cnt]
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
            t0 = mem64[stack + frame.sp_val2]
            mem64[t1 + defs.Token._pad0] = t0
            t0 = 0
            mem64[stack + frame.sp_val2] = t0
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
            if t0 >=u t1 then
                invoke grow_toks
                t0 = mem64[state + defs.State.tok_cnt]
            end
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
.m_bad_flt:    byte "invalid float literal", 0
.m_empty_ch:   byte "empty char literal", 0
.m_unterm_ch:  byte "unterminated char literal", 0
.m_unterm_str: byte "unterminated string literal", 0
.m_tok_ovf:    byte "too many tokens", 0


// 256-byte character class LUT: 0=other, 1=digit [0-9], 2=ident_start [A-Za-z_] (nonzero=ident_cont)
align 16
.ch_class_lut:
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0x00..0x0F
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0x10..0x1F
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0x20..0x2F
    byte 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0   // 0x30..0x3F ('0'..'9')
    byte 0, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2   // 0x40..0x4F ('A'..'O')
    byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 2   // 0x50..0x5F ('P'..'Z', '_')
    byte 0, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2   // 0x60..0x6F ('a'..'o')
    byte 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 0, 0, 0, 0, 0   // 0x70..0x7F ('p'..'z')
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0x80..0x8F
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0x90..0x9F
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xA0..0xAF
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xB0..0xBF
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xC0..0xCF
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xD0..0xDF
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xE0..0xEF
    byte 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0   // 0xF0..0xFF

// 256-byte hex digit value LUT: 0..15 for [0-9A-Fa-f], 255 otherwise
align 16
.hex_val_lut:
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x00..0x0F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x10..0x1F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x20..0x2F
    byte   0,   1,   2,   3,   4,   5,   6,   7,   8,   9, 255, 255, 255, 255, 255, 255   // 0x30..0x3F
    byte 255,  10,  11,  12,  13,  14,  15, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x40..0x4F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x50..0x5F
    byte 255,  10,  11,  12,  13,  14,  15, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x60..0x6F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x70..0x7F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x80..0x8F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0x90..0x9F
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xA0..0xAF
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xB0..0xBF
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xC0..0xCF
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xD0..0xDF
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xE0..0xEF
    byte 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255   // 0xF0..0xFF

align 4
// _hydro_scan_str_swar(src, start, slen) -> first byte offset >= start in {"\\", '"', control<0x20}
_hydro_scan_str_swar:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0
        let src @ abi.s0, cur @ abi.s1, endoff @ abi.s2, limit @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            src = a0
            cur = a1
            endoff = a2
            r0 = cur
            if endoff <u 8 then
                goto .done
            end
            limit = endoff
            limit -= 8
            movi @a1, 0x0101010101010101
            movi @a2, 0x8080808080808080
            movi @a3, 0x2020202020202020
            movi @a4, 0x2222222222222222
            movi @a5, 0x5c5c5c5c5c5c5c5c
            while cur <=u limit do
                a0 = mem64[src + cur]
                a0 ~= a4
                t0 = a0
                t0 -= a1
                a0 = ~a0
                t0 &= a0
                t0 &= a2
                t1 = t0
                a0 = mem64[src + cur]
                a0 ~= a5
                t0 = a0
                t0 -= a1
                a0 = ~a0
                t0 &= a0
                t0 &= a2
                t1 |= t0
                a0 = mem64[src + cur]
                t0 = a0
                t0 -= a3
                a0 = ~a0
                t0 &= a0
                t0 &= a2
                t1 |= t0
                if t1 ~= 0 then
                    a0 = ctz64(t1)
                    a0 >>= 3
                    cur += a0
                    r0 = cur
                    goto .done
                end
                cur += 8
            end
            r0 = cur
            .done:
        end
        ret
    end

// ---- Token Kind Name Table & Dumper ----

align 4
// kind_name(arg0=kind) -> ret0=cstr
kind_name:
    do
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
    dword .k_47 - .k_names_base
    dword .k_48 - .k_names_base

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
.k_46: byte "FLOAT", 0
.k_47: byte "SLASH_EQ", 0
.k_48: byte "INVALID", 0

align 4
// lexer.dump_tokens() — dumps 0 .. state.tok_cnt - 1 into OutBuf via sys.out_*
dump_tokens:
    do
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
                invoke hsys.out_u64
                a0 = ':'
                invoke hsys.out_ch
                a0 = mem32[tp + defs.Token.col]
                invoke hsys.out_u64
                a0 = ' '
                invoke hsys.out_ch

                kind = mem32[tp + defs.Token.kind]
                a0 := kind
                invoke kind_name
                a0 := r0
                invoke hsys.out_cstr

                // Optional payload: integer value, quoted string, or raw lexeme
                if kind == defs.TK_INT then
                    a0 = ' '
                    invoke hsys.out_ch
                    a0 = mem64[tp + defs.Token.val]
                    invoke hsys.out_u64
                elseif kind == defs.TK_STR then
                    a0 = ' '
                    invoke hsys.out_ch
                    a0 = '"'
                    invoke hsys.out_ch
                    a0 = mem64[tp + defs.Token.ptr]
                    a1 = mem32[tp + defs.Token.len]
                    invoke hsys.out_bytes
                    a0 = '"'
                    invoke hsys.out_ch
                elseif kind ~= defs.TK_EOF then
                    a1 = mem32[tp + defs.Token.len]
                    if a1 ~= 0 then
                        a0 = ' '
                        invoke hsys.out_ch
                        a0 = mem64[tp + defs.Token.ptr]
                        a1 = mem32[tp + defs.Token.len]
                        invoke hsys.out_bytes
                    end
                end

                invoke hsys.out_nl
                idx += 1
            end
        end
        ret
    end

// ---- Pure Portable Exact Decimal -> IEEE-754 f64/f32 Converter ----

align 4
bi_zero:
    do
        let ptr @ abi.arg0, off @ abi.arg1, z @ abi.arg2
        off = 0
        z = 0
        repeat
            mem64[ptr + off] = z
            off += 8
        until off >=s BI_BYTES
        ret
    end

align 4
bi_is_zero:
    do
        let ptr @ abi.arg0, off @ abi.arg1, w @ abi.arg2, res @ abi.ret0
        off = 0
        repeat
            w = mem64[ptr + off]
            if w ~= 0 then
                res = 0
                ret
            end
            off += 8
        until off >=s BI_BYTES
        res = 1
        ret
    end

align 4
bi_bitlen:
    do
        let ptr @ abi.arg0, idx @ abi.arg1, w @ abi.arg2
        let nbits @ abi.arg3, res @ abi.ret0
        idx = BI_WORDS - 1
        while idx >=s 0 do
            w = mem64[ptr + idx * 8]
            if w ~= 0 then
                nbits = 0
                while w ~= 0 do
                    w >>= 1
                    nbits += 1
                end
                idx <<= 6
                idx += nbits
                res := idx
                ret
            end
            idx -= 1
        end
        res = 0
        ret
    end

align 4
bi_cmp:
    do
        let pa @ abi.arg0, pb @ abi.arg1, idx @ abi.arg2
        let wa @ abi.arg3, wb @ abi.arg4, res @ abi.ret0
        idx = BI_WORDS - 1
        while idx >=s 0 do
            wa = mem64[pa + idx * 8]
            wb = mem64[pb + idx * 8]
            if wa <u wb then
                res = -1
                ret
            end
            if wa >u wb then
                res = 1
                ret
            end
            idx -= 1
        end
        res = 0
        ret
    end

align 4
bi_sub:
    do
        let pa @ abi.arg0, pb @ abi.arg1, off @ abi.arg2
        let wa @ abi.arg3, wb @ abi.arg4, borrow @ abi.arg5, nb @ abi.t0
        off = 0
        borrow = 0
        repeat
            wa = mem64[pa + off]
            wb = mem64[pb + off]
            nb = 0
            if wa <u wb then
                nb = 1
            end
            wa -= wb
            if wa <u borrow then
                nb = 1
            end
            wa -= borrow
            borrow := nb
            mem64[pa + off] = wa
            off += 8
        until off >=s BI_BYTES
        ret
    end

align 4
bi_shl1:
    do
        let ptr @ abi.arg0, off @ abi.arg1, carry @ abi.arg2
        let w @ abi.arg3, nc @ abi.arg4
        off = 0
        carry = 0
        repeat
            w = mem64[ptr + off]
            nc := w
            nc >>= 63
            w <<= 1
            w |= carry
            mem64[ptr + off] = w
            carry := nc
            off += 8
        until off >=s BI_BYTES
        ret
    end

align 4
bi_shl:
    do
        let ptr @ abi.arg0, shift @ abi.arg1, wshift @ abi.arg2, bshift @ abi.arg3
        let idx @ abi.arg4, w @ abi.arg5, prev @ abi.t0, inv @ abi.t1
        assert_distinct ptr, bshift
        assert_distinct w, bshift
        assert_distinct prev, bshift
        if shift == 0 then
            ret
        end
        wshift := shift
        wshift >>= 6
        bshift := shift
        bshift &= 63
        if wshift ~= 0 then
            idx = BI_WORDS - 1
            while idx >=s wshift do
                shift := idx
                shift -= wshift
                w = mem64[ptr + shift * 8]
                mem64[ptr + idx * 8] = w
                idx -= 1
            end
            w = 0
            while idx >=s 0 do
                mem64[ptr + idx * 8] = w
                idx -= 1
            end
        end
        if bshift == 0 then
            ret
        end
        idx = BI_WORDS - 1
        inv = 64
        inv -= bshift
        while idx >s 0 do
            w = mem64[ptr + idx * 8]
            shift := idx
            shift -= 1
            prev = mem64[ptr + shift * 8]
            if_arch aarch64
                lsl @w, @w, @bshift
                lsr @prev, @prev, @inv
            elseif_arch x86
                shl @w, cl
                mov @shift, rcx
                mov rcx, @inv
                shr @prev, cl
                mov rcx, @shift
            end
            w |= prev
            mem64[ptr + idx * 8] = w
            idx -= 1
        end
        w = mem64[ptr]
        if_arch aarch64
            lsl @w, @w, @bshift
        elseif_arch x86
            shl @w, cl
        end
        mem64[ptr] = w
        ret
    end

align 4
// bi_mul_u32_add(arg0=ptr, arg1=mul_u32, arg2=add_u32): ptr = ptr * mul_u32 + add_u32
bi_mul_u32_add:
    do
        let ptr @ abi.arg0, mul_v @ abi.arg1, carry @ abi.arg2
        let off @ abi.arg3, w @ abi.arg4, lo @ abi.arg5
        let hi @ abi.t0, cmid @ abi.t1
        off = 0
        repeat
            w = mem64[ptr + off]
            lo:32 := w:32
            hi := w
            hi >>= 32
            lo *= mul_v
            lo += carry
            cmid := lo
            cmid >>= 32
            lo:32 := lo:32
            hi *= mul_v
            hi += cmid
            carry := hi
            carry >>= 32
            hi <<= 32
            lo |= hi
            mem64[ptr + off] = lo
            off += 8
        until off >=s BI_BYTES
        ret
    end

align 4
bi_mul_pow10:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let s_ptr @ abi.s0, s_k @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_ptr := a0
            s_k := a1
            while s_k >=s 9 do
                a0 := s_ptr
                movi @a1, 1000000000
                a2 = 0
                invoke bi_mul_u32_add
                s_k -= 9
            end
            if s_k >s 0 then
                a1 = 1
                while s_k >s 0 do
                    a2 = 10
                    a1 *= a2
                    s_k -= 1
                end
                a0 := s_ptr
                a2 = 0
                invoke bi_mul_u32_add
            end
        end
        ret
    end

align 4
pack_ratio:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.arg5, t1 @ abi.t0, t2 @ abi.t1
        let res @ abi.ret0
        let pn @ abi.s0, pd @ abi.s1, q @ abi.s2, cnt @ abi.s3, exp @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(sp_f32: u64), align 16
            pn := a0
            pd := a1
            exp := a2
            mem64[stack + frame.sp_f32] = a3

            a0 := pn
            invoke bi_bitlen
            if res == 0 then
                goto .pr_zero
            end
            q := res
            a0 := pd
            invoke bi_bitlen
            cnt := res

            t0 := q
            t0 -= cnt
            exp += t0

            if q <s cnt then
                a0 := pn
                a1 := cnt
                a1 -= q
                invoke bi_shl
            elseif q >s cnt then
                a0 := pd
                a1 := q
                a1 -= cnt
                invoke bi_shl
            end

            a0 := pn
            a1 := pd
            invoke bi_cmp
            if res <s 0 then
                a0 := pn
                invoke bi_shl1
                exp -= 1
            end

            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                t1 = 24
                t2 = 127
                cnt = -126
            else
                t1 = 53
                t2 = 1023
                cnt = -1022
            end

            if exp >s t2 then
                goto .pr_inf
            end
            if exp <s cnt then
                cnt -= exp
                if cnt >s t1 then
                    goto .pr_zero
                end
                t1 -= cnt
                cnt := t1
                exp = 0
            else
                exp += t2
                cnt := t1
            end

            q = 0
            while cnt ~= 0 do
                q <<= 1
                a0 := pn
                a1 := pd
                invoke bi_cmp
                if res >=s 0 then
                    a0 := pn
                    a1 := pd
                    invoke bi_sub
                    q |= 1
                end
                a0 := pn
                invoke bi_shl1
                cnt -= 1
            end

            // Round-to-nearest-even
            cnt = 0
            a0 := pn
            a1 := pd
            invoke bi_cmp
            if res >=s 0 then
                a0 := pn
                a1 := pd
                invoke bi_sub
                cnt = 1
            end
            if cnt ~= 0 then
                a0 := pn
                invoke bi_is_zero
                t0 := q
                t0 &= 1
                if res == 0 then
                    goto .pr_rup
                end
                if t0 ~= 0 then
                .pr_rup:
                    q += 1
                    t0 = mem64[stack + frame.sp_f32]
                    if exp == 0 then
                        t1 = 1
                        if t0 ~= 0 then
                            t1 <<= 23
                        else
                            t1 <<= 52
                        end
                        if q == t1 then
                            exp = 1
                            q = 0
                        end
                    else
                        t1 = 1
                        if t0 ~= 0 then
                            t1 <<= 24
                            t2 = 255
                        else
                            t1 <<= 53
                            t2 = 2047
                        end
                        if q == t1 then
                            q >>= 1
                            exp += 1
                            if exp >=s t2 then
                                goto .pr_inf
                            end
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                q &= 0x7fffff
                exp <<= 23
            else
                t1 = 1
                t1 <<= 52
                t1 -= 1
                q &= t1
                exp <<= 52
            end
            exp |= q
            res := exp
            goto .pr_done

        .pr_zero:
            res = 0
            goto .pr_done
        .pr_inf:
            t0 = mem64[stack + frame.sp_f32]
            if t0 ~= 0 then
                res = 0x7f80
                res <<= 16
            else
                res = 0x7ff0
                res <<= 48
            end
        .pr_done:
        end
        ret
    end

align 4
// parse_dec_float(arg0=ptr, arg1=len) -> ret0=f64_bits, ret1=f32_bits
parse_dec_float:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let t0 @ abi.t0, t1 @ abi.t1, r0 @ abi.ret0, r1 @ abi.ret1
        let ptr @ abi.s0, endp @ abi.s1, pn @ abi.s2, pd @ abi.s3, exp_v @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(buf_n: u8[256], buf_d: u8[256], buf_n2: u8[256], buf_d2: u8[256], sp_dot: u64, sp_sig: u64, sp_tz: u64, sp_dig: u64, sp_f64: u64), align 16
            ptr := a0
            endp := a0
            endp += a1

            addr_stack @pn, frame.buf_n
            addr_stack @pd, frame.buf_d
            a0 := pn
            invoke bi_zero
            a0 := pd
            invoke bi_zero
            t0 = 1
            mem64[pd] = t0

            exp_v = 0
            t0 = 0
            mem64[stack + frame.sp_dot] = t0
            mem64[stack + frame.sp_sig] = t0
            mem64[stack + frame.sp_tz] = t0

        .pd_lp:
            if ptr >=u endp then
                goto .pd_scale
            end
            a2 = mem8[ptr]
            if a2:32 == '_' then
                ptr += 1
                goto .pd_lp
            end
            if a2:32 == '.' then
                t0 = 1
                mem64[stack + frame.sp_dot] = t0
                ptr += 1
                goto .pd_lp
            end
            if a2:32 <s '0' then
                goto .pd_exp
            end
            if a2:32 >s '9' then
                goto .pd_exp
            end
            a2:32 -= '0'
            ptr += 1
            t1 = mem64[stack + frame.sp_sig]
            if t1 >=s 200 then
                if a2:32 ~= 0 then
                    t0 = mem64[pn]
                    t0 |= 1
                    mem64[pn] = t0
                end
                t0 = mem64[stack + frame.sp_dot]
                if t0 == 0 then
                    exp_v += 1
                end
                goto .pd_lp
            end
            if a2:32 == 0 then
                if t1 == 0 then
                    t0 = mem64[stack + frame.sp_dot]
                    if t0 ~= 0 then
                        exp_v -= 1
                    end
                else
                    // Defer trailing zero until a subsequent non-zero digit arrives
                    t0 = mem64[stack + frame.sp_tz]
                    t0 += 1
                    mem64[stack + frame.sp_tz] = t0
                    t0 = mem64[stack + frame.sp_dot]
                    if t0 == 0 then
                        exp_v += 1
                    end
                end
                goto .pd_lp
            end
            // Non-zero digit: flush any deferred zeros up to the 200-digit cap
            t0 = mem64[stack + frame.sp_tz]
            if t0 ~= 0 then
                a0 = 200
                a0 -= t1
                if t0 >u a0 then
                    t0 := a0
                end
                t1 += t0
                mem64[stack + frame.sp_sig] = t1
                exp_v -= t0
                a0 = 0
                mem64[stack + frame.sp_tz] = a0
                mem64[stack + frame.sp_dig] = a2
                a0 := pn
                a1 := t0
                invoke bi_mul_pow10
                a2 = mem64[stack + frame.sp_dig]
                t1 = mem64[stack + frame.sp_sig]
                if t1 >=s 200 then
                    t0 = mem64[pn]
                    t0 |= 1
                    mem64[pn] = t0
                    t0 = mem64[stack + frame.sp_dot]
                    if t0 == 0 then
                        exp_v += 1
                    end
                    goto .pd_lp
                end
            end
            a0 := pn
            a1 = 10
            invoke bi_mul_u32_add
            t1 = mem64[stack + frame.sp_sig]
            t1 += 1
            mem64[stack + frame.sp_sig] = t1
            t0 = mem64[stack + frame.sp_dot]
            if t0 ~= 0 then
                exp_v -= 1
            end
            goto .pd_lp

        .pd_exp:
            if ptr <u endp then
                a2 = mem8[ptr]
                a2:32 |= 32
                if a2:32 == 'e' then
                    ptr += 1
                    a3 = 0          // esign
                    if ptr <u endp then
                        a2 = mem8[ptr]
                        if a2:32 == '-' then
                            a3 = 1
                            ptr += 1
                        elseif a2:32 == '+' then
                            ptr += 1
                        end
                    end
                    t0 = 0          // eval
                    while ptr <u endp do
                        a2 = mem8[ptr]
                        if a2:32 == '_' then
                            ptr += 1
                        elseif a2:32 >=s '0' then
                            if a2:32 <=s '9' then
                                a2:32 -= '0'
                                if t0 <s 4000 then
                                    t1 = 10
                                    t0 *= t1
                                    t0 += a2
                                end
                                ptr += 1
                            else
                                break
                            end
                        else
                            break
                        end
                    end
                    if a3 ~= 0 then
                        t0 = -t0
                    end
                    exp_v += t0
                end
            end

        .pd_scale:
            t0 = mem64[stack + frame.sp_sig]
            if t0 == 0 then
                r0 = 0
                r1 = 0
                goto .pd_done
            end
            // Scientific exponent: sci_exp = exp_v + sp_sig - 1
            t1 := exp_v
            t1 += t0
            t1 -= 1
            if t1 >s 310 then
                r0 = 0x7ff0
                r0 <<= 48
                r1 = 0x7f80
                r1 <<= 16
                goto .pd_done
            end
            t0 = -326
            if t1 <s t0 then
                r0 = 0
                r1 = 0
                goto .pd_done
            end
            if exp_v >s 0 then
                a0 := pn
                a1 := exp_v
                invoke bi_mul_pow10
            elseif exp_v <s 0 then
                a0 := pd
                a1 := exp_v
                a1 = -a1
                invoke bi_mul_pow10
            end
            // Preserve scaled (pn, pd) for f32 packing before pack_ratio mutates them
            addr_stack @a0, frame.buf_n2
            addr_stack @a1, frame.buf_d2
            t0 = 0
            repeat
                t1 = mem64[pn + t0]
                mem64[a0 + t0] = t1
                t1 = mem64[pd + t0]
                mem64[a1 + t0] = t1
                t0 += 8
            until t0 >=s BI_BYTES

            a0 := pn
            a1 := pd
            a2 = 0
            a3 = 0
            invoke pack_ratio
            mem64[stack + frame.sp_f64] = r0

            addr_stack @a0, frame.buf_n2
            addr_stack @a1, frame.buf_d2
            a2 = 0
            a3 = 1
            invoke pack_ratio
            r1 := r0
            r0 = mem64[stack + frame.sp_f64]
        .pd_done:
        end
        ret
    end
