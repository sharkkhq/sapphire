// Minimal recording mocks for WP12 (src/frames.asm) differential tests.
// Records all synthetic instructions emitted via emit_synth_str -> parse_insn -> core.emit_insn_stmt
// into state's ST_OUT_BUF so portable (sysv_x64 & aapcs64) and ref_a64 outputs are diffed byte-for-byte.

// Helper: append token stream from lexer to ST_OUT_BUF and return a 256-byte dummy Insn*
align 4
_wp12_rec_parse_insn:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_pos @ abi.s2, s_i @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_toks = a0
            s_ntoks = a1
            s_pos = a2
            s_i = mem64[s_pos]
            while s_i <s s_ntoks do
                a0 = s_toks
                a1 = s_i
                invoke lexer.tok_ptr
                t0 = mem64[r0 + sapphire.TK_KIND]
                if t0 == sapphire.TOK_NEWLINE then
                    goto .rpi_done
                end
                if t0 == 0 then
                    goto .rpi_done
                end
                if s_i ~= 0 then
                    a0 = ' '
                    invoke sys.out_push_byte
                end
                a0 = s_toks
                a1 = s_i
                invoke lexer.tok_ptr
                t0 = mem64[r0 + sapphire.TK_KIND]
                if t0 == sapphire.TOK_INT then
                    a0 = mem64[r0 + sapphire.TK_LO]
                    invoke sys.out_dec
                elseif t0 == sapphire.TOK_IDENT then
                    a0 = mem64[r0 + sapphire.TK_TEXT]
                    invoke sys.out_cstr
                elseif t0 == sapphire.TOK_DOT_IDENT then
                    a0 = mem64[r0 + sapphire.TK_TEXT]
                    invoke sys.out_cstr
                elseif t0 == sapphire.TOK_COMMA then
                    a0 = ','
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_LBRACKET then
                    a0 = '['
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_RBRACKET then
                    a0 = ']'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_LPAREN then
                    a0 = '('
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_RPAREN then
                    a0 = ')'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_PLUS then
                    a0 = '+'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_MINUS then
                    a0 = '-'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_AMP then
                    a0 = '&'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_BANG then
                    a0 = '!'
                    invoke sys.out_push_byte
                elseif t0 == sapphire.TOK_SHR then
                    a0 = '>'
                    invoke sys.out_push_byte
                    a0 = '>'
                    invoke sys.out_push_byte
                else
                    a0 = '?'
                    invoke sys.out_push_byte
                end
                s_i += 1
            end
        .rpi_done:
            mem64[s_pos] = s_i
            a0 = '\n'
            invoke sys.out_push_byte
            a0 = 64
            invoke sys.alloc
        end
        ret
    end
