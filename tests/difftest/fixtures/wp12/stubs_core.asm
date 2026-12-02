// Minimal core mock for WP12 difftest
align 4
emit_insn_stmt:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0
        frame save abi.lr, align 16
            a0 = 256
            invoke sys.alloc
        end
        ret
    end

find_mod_in_scope:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

find_ordinary_sym:
    do portable
        let r0 @ abi.ret0
        r0 = -1
        ret
    end

sym_ptr:
    do portable
        let r0 @ abi.ret0
        r0 = 0
        ret
    end

eval_layout_int:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, t0 @ abi.t0
        assert_distinct r0, a1, a2, t0
        t0 = a0
        r0 = mem64[t0 + kyogre.EX_LO]
        a1 = mem64[t0 + kyogre.EX_HI]
        a2 = 1
        ret
    end

expect_eol:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_pos @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_toks = a0
            s_ntoks = a1
            s_pos = a2
            a1 = mem64[s_pos]
            if a1 <s s_ntoks then
                a0 = s_toks
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                if t0 == kyogre.TOK_NEWLINE then
                    t0 = mem64[s_pos]
                    t0 += 1
                    mem64[s_pos] = t0
                end
            end
        end
        ret
    end

skip_eol:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_toks @ abi.s0, s_ntoks @ abi.s1, s_pos @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_toks = a0
            s_ntoks = a1
            s_pos = a2
            a1 = mem64[s_pos]
            while a1 <s s_ntoks do
                a0 = s_toks
                invoke lexer.tok_ptr
                t0 = mem64[r0 + kyogre.TK_KIND]
                a1 = mem64[s_pos]
                a1 += 1
                mem64[s_pos] = a1
                if t0 == kyogre.TOK_NEWLINE then
                    goto .se_done
                end
                if t0 == 0 then
                    goto .se_done
                end
            end
        .se_done:
        end
        ret
    end

reset_const_caches:
    do portable
        ret
    end

resolve_sym:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        assert_distinct r0, a1, a2, a3
        // Unresolved symbol -> set EVF_UNRES so try_eval_const_quiet returns ok=0
        r0 = 0
        a1 = 0
        a2 = kyogre.EVF_UNRES
        a3 = 1
        ret
    end
