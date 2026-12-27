// Shared WP3 portable test harness (exposes all 17 src/expr.asm routines + helpers)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp3_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "tests/difftest/fixtures/wp3_mock_core.asm" as core
include once "src/expr.asm" as expr

make_node      = expr.make_node
make_int       = expr.make_int
make_priv_sym  = expr.make_priv_sym
make_unary     = expr.make_unary
parse          = expr.parse
parse_primary  = expr.parse_primary
parse_reloc_op = expr.parse_reloc_op
clear_ev_reloc = expr.clear_ev_reloc
parse_unary    = expr.parse_unary
parse_bin      = expr.parse_bin
parse_mul      = expr.parse_mul
parse_add      = expr.parse_add
parse_shift    = expr.parse_shift
parse_and      = expr.parse_and
parse_xor      = expr.parse_xor
parse_or       = expr.parse_or
eval           = expr.eval

align 4
// Helper: eval_wrap(arg0=Expr*, arg1=out_buf[72]) -> ret0=ok
// Stores [lo, hi, flags, ok, err_count, ev_rsym, ev_rreg, ev_radd, ev_rop] into out_buf
eval_wrap:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        let t0 @ abi.t0
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_out = a1
            invoke expr.eval
            mem64[s_out + 0]  = r_lo
            mem64[s_out + 8]  = r_hi
            mem64[s_out + 16] = r_fl
            mem64[s_out + 24] = r_ok
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[s_out + 32] = t0
            t0 = mem64[state + sapphire.ST_EV_RSYM]
            mem64[s_out + 40] = t0
            t0 = mem64[state + sapphire.ST_EV_RREG]
            mem64[s_out + 48] = t0
            t0 = mem64[state + sapphire.ST_EV_RADD]
            mem64[s_out + 56] = t0
            t0 = mem64[state + sapphire.ST_EV_ROP]
            mem64[s_out + 64] = t0
            r_lo = r_ok
        end
        ret
    end

// Helper: lex_parse_eval(arg0=src_cstr, arg1=src_len, arg2=out_buf[88]) -> ret0=eval_ok
// Lexes, parses, and evaluates src_cstr; writes 88-byte canonical record to out_buf:
//   +0: lo, +8: hi, +16: flags, +24: eval_ok, +32: err_count,
//   +40: ev_rsym, +48: ev_rreg, +56: ev_radd, +64: ev_rop,
//   +72: pos_after_parse, +80: parse_ok (0/1)
lex_parse_eval:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r_lo @ abi.ret0, r_hi @ abi.arg1, r_fl @ abi.arg2, r_ok @ abi.arg3
        let ret1 @ abi.ret1
        let t0 @ abi.t0
        let s_out @ abi.s0
        frame save abi.lr, abi.s0, locals(pos: u64), align 16
            s_out = a2
            t0 = 0
            mem64[stack + frame.pos] = t0
            a2 = a1
            a1 = a0
            addr.near @a0, .s_file
            invoke lexer.lex_source
            // ret0 = toks, ret1 = ntoks
            // Note: on x86-64 ret1=rdx (arg2), on A64 ret1=x1 (arg1)
            t0 = ret1
            if_abi sysv_x64
                mov @a0, @r_lo
            elseif_abi aapcs64
            end
            a1 = t0
            addr_stack @a2, frame.pos
            addr.near @a3, .s_file
            invoke expr.parse
            if r_lo == 0 then
                t0 = 0
                mem64[s_out + 0]  = t0
                mem64[s_out + 8]  = t0
                mem64[s_out + 16] = t0
                mem64[s_out + 24] = t0
                t0 = mem64[state + sapphire.ST_ERR_COUNT]
                mem64[s_out + 32] = t0
                t0 = mem64[state + sapphire.ST_EV_RSYM]
                mem64[s_out + 40] = t0
                t0 = mem64[state + sapphire.ST_EV_RREG]
                mem64[s_out + 48] = t0
                t0 = mem64[state + sapphire.ST_EV_RADD]
                mem64[s_out + 56] = t0
                t0 = mem64[state + sapphire.ST_EV_ROP]
                mem64[s_out + 64] = t0
                t0 = mem64[stack + frame.pos]
                mem64[s_out + 72] = t0
                t0 = 0
                mem64[s_out + 80] = t0
                r_lo = 0
                goto .lpe_done
            end
            if_abi sysv_x64
                mov @a0, @r_lo
            elseif_abi aapcs64
            end
            invoke expr.eval
            mem64[s_out + 0]  = r_lo
            mem64[s_out + 8]  = r_hi
            mem64[s_out + 16] = r_fl
            mem64[s_out + 24] = r_ok
            t0 = mem64[state + sapphire.ST_ERR_COUNT]
            mem64[s_out + 32] = t0
            t0 = mem64[state + sapphire.ST_EV_RSYM]
            mem64[s_out + 40] = t0
            t0 = mem64[state + sapphire.ST_EV_RREG]
            mem64[s_out + 48] = t0
            t0 = mem64[state + sapphire.ST_EV_RADD]
            mem64[s_out + 56] = t0
            t0 = mem64[state + sapphire.ST_EV_ROP]
            mem64[s_out + 64] = t0
            t0 = mem64[stack + frame.pos]
            mem64[s_out + 72] = t0
            t0 = 1
            mem64[s_out + 80] = t0
            r_lo = r_ok
        .lpe_done:
        end
        ret
    end
.s_file: byte "test.asm", 0

align 4
// Helper: test_make_nodes(arg0=out_buf[256]) -> ret0=1
// Exercises make_node, make_int, make_priv_sym, make_unary and copies all 4 Expr structs (64B each) to out_buf
test_make_nodes:
    do
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let res @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_out @ abi.s0, s_int @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_out = a0
            // 1. make_node(EXPR_DOLLAR, 11, 0x1234)
            a0 = sapphire.EXPR_DOLLAR
            a1 = 11
            a2 = 0x1234
            invoke expr.make_node
            t0 = mem64[res + 0]
            mem64[s_out + 0] = t0
            t0 = mem64[res + 8]
            mem64[s_out + 8] = t0
            t0 = mem64[res + 56]
            mem64[s_out + 16] = t0

            // 2. make_int(0x11223344, -1, 22, 0x5678)
            movi @a0, 0x11223344
            a1 = -1
            a2 = 22
            a3 = 0x5678
            invoke expr.make_int
            s_int = res
            t0 = mem64[res + 0]
            mem64[s_out + 24] = t0
            t0 = mem64[res + 8]
            mem64[s_out + 32] = t0
            t0 = mem64[res + 16]
            mem64[s_out + 40] = t0
            t0 = mem64[res + 24]
            mem64[s_out + 48] = t0
            t0 = mem64[res + 56]
            mem64[s_out + 56] = t0

            // 3. make_priv_sym(77, 33, 0x9abc)
            a0 = 77
            a1 = 33
            a2 = 0x9abc
            invoke expr.make_priv_sym
            t0 = mem64[res + 0]
            mem64[s_out + 64] = t0
            t0 = mem64[res + 8]
            mem64[s_out + 72] = t0
            t0 = mem64[res + 16]
            mem64[s_out + 80] = t0
            t0 = mem64[res + 56]
            mem64[s_out + 88] = t0

            // 4. make_unary(TOK_MINUS, s_int, 44, 0xdef0)
            a0 = sapphire.TOK_MINUS
            a1 = s_int
            a2 = 44
            a3 = 0xdef0
            invoke expr.make_unary
            t0 = mem64[res + 0]
            mem64[s_out + 96] = t0
            t0 = mem64[res + 8]
            mem64[s_out + 104] = t0
            t0 = mem64[res + 48]
            mem64[s_out + 112] = t0
            t0 = mem64[res + 56]
            mem64[s_out + 120] = t0
            // Evaluate the unary(-s_int) to verify EX_A linkage
            if_abi sysv_x64
                mov @a0, @res
            elseif_abi aapcs64
            end
            invoke expr.eval
            mem64[s_out + 128] = res
            mem64[s_out + 136] = a1
            mem64[s_out + 144] = a2
            mem64[s_out + 152] = a3
            res = 1
        end
        ret
    end
