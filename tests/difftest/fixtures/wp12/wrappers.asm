// Shared portable wrappers for WP12 difftest (used by both portable.asm and ref_a64.asm)

align 4
_wp12_init_arena:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        // mmap(0, 1048576, PROT_RW=3, MAP_PRIV_ANON=0x22, -1, 0)
        if_arch aarch64
            mov x0, 0
            mov x1, 0x100000
            mov x2, 3
            mov x3, 0x22
            mov x4, -1
            mov x5, 0
            mov x8, 222
            svc 0
        elseif_arch x86
            mov rax, 9
            xor edi, edi
            mov esi, 0x100000
            mov edx, 3
            mov r10d, 0x22
            mov r8, -1
            xor r9d, r9d
            syscall
        end
        mem64[state + kyogre.ST_ARENA_CUR] = r0
        t0 = r0
        movi @t1, 0x100000
        t0 += t1
        mem64[state + kyogre.ST_ARENA_END] = t0
        // Reserve 64 KiB for ST_OUT_BUF at base of arena
        mem64[state + kyogre.ST_OUT_BUF] = r0
        t0 = 0
        mem64[state + kyogre.ST_OUT_LEN] = t0
        movi @t0, 65536
        mem64[state + kyogre.ST_OUT_CAP] = t0
        r0 += t0
        mem64[state + kyogre.ST_ARENA_CUR] = r0
        t0 = 0
        mem64[state + kyogre.ST_ERR_COUNT] = t0
        mem64[state + kyogre.ST_FRAME_CONSTS] = t0
        mem64[state + kyogre.ST_FRAME_CONST_LEN] = t0
        mem64[state + kyogre.ST_NEXT_FRAME] = t0
        mem64[state + kyogre.ST_ACT_FRAME] = t0
        ret
    end

// Copy ST_OUT_BUF (clamped to cap) into dst, return copied len
_wp12_copy_out:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let a2 @ abi.arg2, a3 @ abi.arg3
        assert_distinct a0, a1, a2, a3, t0, t1
        a2 = mem64[state + kyogre.ST_OUT_BUF]
        a3 = mem64[state + kyogre.ST_OUT_LEN]
        if a3 >u a1 then
            a3 = a1
        end
        t0 = 0
        while t0 <u a3 do
            t1 = mem8[a2 + t0]
            mem8[a0 + t0] = t1
            t0 += 1
        end
        r0 = a3
        ret
    end

// w_add_lookup_const(a0=fid, a1=name, a2=val, a3=qfid, a4=qname, a5=out[16]) -> r0=found
w_add_lookup_const:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_fid @ abi.s0, s_nm @ abi.s1, s_val @ abi.s2, s_qfid @ abi.s3, s_qnm @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(out_sp: u64), align 16
            s_fid = a0
            s_nm = a1
            s_val = a2
            s_qfid = a3
            s_qnm = a4
            mem64[stack + frame.out_sp] = a5
            invoke _wp12_init_arena
            a0 = s_fid
            a1 = s_nm
            a2 = s_val
            invoke frames.add_const
            a0 = s_qfid
            a1 = s_qnm
            invoke frames.lookup_const
            a5 = mem64[stack + frame.out_sp]
            mem64[a5 + 0] = r0
            mem64[a5 + 8] = r1
            r0 = r1
        end
        ret
    end

// w_buf_cstr(a0=dst, a1=cstr) -> r0=len
w_buf_cstr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, s_dst @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_dst = a0
            invoke frames.buf_cstr
            r0 -= s_dst
        end
        ret
    end

// w_buf_u64(a0=dst, a1=val) -> r0=len
w_buf_u64:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, s_dst @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_dst = a0
            invoke frames.buf_u64
            r0 -= s_dst
        end
        ret
    end

// w_buf_hex(a0=dst, a1=val) -> r0=len
w_buf_hex:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, s_dst @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_dst = a0
            invoke frames.buf_hex
            r0 -= s_dst
        end
        ret
    end

// w_parse_save_reg(a0=arch, a1=name, a2=out[16]) -> r0=rnum
w_parse_save_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1, s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            mem64[state + kyogre.ST_ARCH] = a0
            s_out = a2
            a0 = a1
            invoke frames.parse_save_reg
            mem64[s_out + 0] = r0
            mem64[s_out + 8] = r1
        end
        ret
    end

// w_parse_mech_gp_reg(a0=arch, a1=name, a2=out[24]) -> r0=ok
w_parse_mech_gp_reg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, s_out @ abi.s0
        frame save abi.lr, abi.s0, align 16
            mem64[state + kyogre.ST_ARCH] = a0
            s_out = a2
            a0 = a1
            invoke frames.parse_mech_gp_reg
            mem64[s_out + 0] = r0
            mem64[s_out + 8] = a1
            mem64[s_out + 16] = a2
        end
        ret
    end

// w_format_tok_span(a0=src, a1=cap, a2=out_buf) -> r0=ok
w_format_tok_span:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let s_src @ abi.s0, s_cap @ abi.s1, s_out @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s_src = a0
            s_cap = a1
            s_out = a2
            invoke _wp12_init_arena
            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _w_f_nm
            a1 = s_src
            invoke lexer.lex_source
            // Exclude trailing TOK_EOF
            a2 = r1
            if a2 >s 0 then
                a2 -= 1
            end
            a0 := r0
            a1 = 0
            a3 = s_out
            a4 = s_cap
            invoke frames.format_tok_span
        end
        ret
    end

// w_try_eval_const_quiet(a0=src, a1=out[24]) -> r0=ok
w_try_eval_const_quiet:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_src @ abi.s0, s_out @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, locals(pos_sp: u64), align 16
            s_src = a0
            s_out = a1
            invoke _wp12_init_arena
            t0 = 0
            mem64[stack + frame.pos_sp] = t0
            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _w_f_nm
            a1 = s_src
            invoke lexer.lex_source
            a0 := r0
            a1 := r1
            addr_stack @a2, frame.pos_sp
            addr.near @a3, _w_f_nm
            invoke expr.parse
            a0 := r0
            a1 = 0
            a2 = -1
            invoke frames.try_eval_const_quiet
            mem64[s_out + 0] = r0
            mem64[s_out + 8] = a1
            mem64[s_out + 16] = a2
            r0 = a2
        end
        ret
    end

// w_emit_helpers(a0=which, a1=arch, a2=out_buf[256]) -> r0=out_len
// which: 0=emit_synth_str, 1=pair_off, 2=pair_pre, 3=pair_post, 4=single, 5=pfx_u64, 6=pfx_str, 7=xmm_st0, 8=xmm_st16, 9=xmm_ld0, 10=xmm_ld16
w_emit_helpers:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, t0 @ abi.t0
        let s_wh @ abi.s0, s_arch @ abi.s1, s_out @ abi.s2, s_ctx @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(ctx: u64[5], epa: u64[7]), align 16
            s_wh = a0
            s_arch = a1
            s_out = a2
            invoke _wp12_init_arena
            mem64[state + kyogre.ST_ARCH] = s_arch
            addr_stack @s_ctx, frame.ctx
            t0 = 0
            mem64[s_ctx + 0] = t0
            t0 = -1
            mem64[s_ctx + 8] = t0
            t0 = 64
            mem64[s_ctx + 16] = t0
            addr.near @t0, _w_f_nm
            mem64[s_ctx + 24] = t0
            t0 = 7
            mem64[s_ctx + 32] = t0

            if s_wh == 0 then
                addr.near @a0, _w_s_nop
                a1 = 0
                a2 = -1
                a3 = 64
                addr.near @a4, _w_f_nm
                a5 = 7
                invoke frames.emit_synth_str
            elseif s_wh <=u 3 then
                if s_wh == 3 then
                    addr.near @t0, frames.s_ldp
                else
                    addr.near @t0, frames.s_stp
                end
                mem64[stack + frame.epa + 0] = t0
                t0 = 'x'
                mem64[stack + frame.epa + 8] = t0
                t0 = 19
                mem64[stack + frame.epa + 16] = t0
                t0 = 20
                mem64[stack + frame.epa + 24] = t0
                t0 = 32
                mem64[stack + frame.epa + 32] = t0
                t0 = s_wh
                t0 -= 1
                mem64[stack + frame.epa + 40] = t0
                mem64[stack + frame.epa + 48] = s_ctx
                addr_stack @a0, frame.epa
                invoke fcall.emit_a64_pair
            elseif s_wh == 4 then
                addr.near @a0, frames.s_str
                a1 = 'd'
                a2 = 8
                a3 = 24
                a4 = s_ctx
                invoke frames.emit_a64_single
            elseif s_wh == 5 then
                addr.near @a0, frames.s_a64_sub
                a1 = 48
                a2 = s_ctx
                invoke frames.emit_prefix_u64
            elseif s_wh == 6 then
                addr.near @a0, frames.s_x64_push
                addr.near @a1, _w_s_rbx
                a2 = s_ctx
                invoke frames.emit_prefix_str
            elseif s_wh == 7 then
                a0 = 0
                a1 = 6
                a2 = 0
                a3 = s_ctx
                invoke frames.emit_x64_xmm
            elseif s_wh == 8 then
                a0 = 0
                a1 = 7
                a2 = 16
                a3 = s_ctx
                invoke frames.emit_x64_xmm
            elseif s_wh == 9 then
                a0 = 1
                a1 = 6
                a2 = 0
                a3 = s_ctx
                invoke frames.emit_x64_xmm
            else
                a0 = 1
                a1 = 7
                a2 = 16
                a3 = s_ctx
                invoke frames.emit_x64_xmm
            end
            a0 = s_out
            a1 = 256
            invoke _wp12_copy_out
        end
        ret
    end

// w_proepi(a0=arch, a1=is_epi, a2=fr_in, a3=out_buf[512]) -> r0=out_len
w_proepi:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0
        let s_arch @ abi.s0, s_epi @ abi.s1, s_fr @ abi.s2, s_out @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            s_arch = a0
            s_epi = a1
            s_fr = a2
            s_out = a3
            invoke _wp12_init_arena
            mem64[state + kyogre.ST_ARCH] = s_arch
            a0 = 0
            a1 = -1
            a2 = 64
            a3 = s_fr
            addr.near @a4, _w_f_nm
            a5 = 10
            if s_epi == 0 then
                invoke frames.emit_prologue
            else
                invoke frames.emit_epilogue
            end
            a0 = s_out
            a1 = 512
            invoke _wp12_copy_out
        end
        ret
    end

// w_parse_open(a0=arch, a1=abi, a2=bits, a3=is_port, a4=src, a5=out_buf[512]) -> r0=ok
w_parse_open:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_src @ abi.s0, s_out @ abi.s1, s_port @ abi.s2, s_bits @ abi.s3, s_ok @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(arch_sp: u64, abi_sp: u64, pos_sp: u64, poa: u64[11], fr: u8[184]), align 16
            mem64[stack + frame.arch_sp] = a0
            mem64[stack + frame.abi_sp] = a1
            s_bits = a2
            s_port = a3
            s_src = a4
            s_out = a5
            invoke _wp12_init_arena
            t0 = mem64[stack + frame.arch_sp]
            mem64[state + kyogre.ST_ARCH] = t0
            t0 = mem64[stack + frame.abi_sp]
            mem64[state + kyogre.ST_ABI] = t0
            t0 = 1
            mem64[state + kyogre.ST_DIAG_QUIET] = t0
            t0 = 0
            mem64[stack + frame.pos_sp] = t0

            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _w_f_nm
            a1 = s_src
            invoke lexer.lex_source

            t0 = 0
            mem64[stack + frame.poa + 0] = t0       // mod
            t0 = -1
            mem64[stack + frame.poa + 8] = t0       // scope
            mem64[stack + frame.poa + 16] = s_bits  // bits
            mem64[stack + frame.poa + 24] = r0      // toks
            mem64[stack + frame.poa + 32] = r1      // ntoks
            addr_stack @t0, frame.pos_sp
            mem64[stack + frame.poa + 40] = t0      // pos_ptr
            addr.near @t0, _w_f_nm
            mem64[stack + frame.poa + 48] = t0      // file
            t0 = 12
            mem64[stack + frame.poa + 56] = t0      // kw_line
            t0 = 0
            mem64[stack + frame.poa + 64] = t0      // cond_depth
            addr_stack @t0, frame.fr
            mem64[stack + frame.poa + 72] = t0      // out_fr
            mem64[stack + frame.poa + 80] = s_port  // is_portable

            addr_stack @a0, frame.poa
            if s_port == 0 then
                invoke fcall.parse_open
            else
                invoke fcall.parse_open_portable
            end
            s_ok = r0

            // Append summary of fr sizes + err_count to ST_OUT_BUF
            a0 = '|'
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_FRAME_SZ]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_LOCALS_SZ]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_OUTARGS_SZ]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_SAVE_AREA]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_SPLIT_SUB]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.fr + frames.FR_A64_PRE]
            invoke sys.out_dec
            a0 = ','
            invoke sys.out_push_byte
            a0 = mem64[state + kyogre.ST_ERR_COUNT]
            invoke sys.out_dec

            a0 = s_out
            a1 = 512
            invoke _wp12_copy_out
            r0 = s_ok
        end
        ret
    end

// w_mech(a0=arch, a1=out_fmt, a2=bits, a3=src, a4=out_buf[512]) -> r0=handled
w_mech:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1, t0 @ abi.t0
        let s_src @ abi.s0, s_out @ abi.s1, s_bits @ abi.s2, s_ok @ abi.s3
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, locals(arch_sp: u64, fmt_sp: u64, pos_sp: u64, ma: u64[7]), align 16
            mem64[stack + frame.arch_sp] = a0
            mem64[stack + frame.fmt_sp] = a1
            s_bits = a2
            s_src = a3
            s_out = a4
            invoke _wp12_init_arena
            t0 = mem64[stack + frame.arch_sp]
            mem64[state + kyogre.ST_ARCH] = t0
            t0 = mem64[stack + frame.fmt_sp]
            mem64[state + kyogre.ST_OUT_FMT] = t0
            t0 = 1
            mem64[state + kyogre.ST_DIAG_QUIET] = t0
            t0 = 0
            mem64[stack + frame.pos_sp] = t0

            a0 = s_src
            invoke sys.strlen
            a2 = r0
            addr.near @a0, _w_f_nm
            a1 = s_src
            invoke lexer.lex_source

            mem64[stack + frame.ma + 0] = r0        // toks
            mem64[stack + frame.ma + 8] = r1        // ntoks
            addr_stack @t0, frame.pos_sp
            mem64[stack + frame.ma + 16] = t0       // pos_ptr
            addr.near @t0, _w_f_nm
            mem64[stack + frame.ma + 24] = t0       // file
            t0 = 0
            mem64[stack + frame.ma + 32] = t0       // mod
            t0 = -1
            mem64[stack + frame.ma + 40] = t0       // scope
            mem64[stack + frame.ma + 48] = s_bits   // bits

            addr_stack @a0, frame.ma
            invoke fcall.try_expand_mech_insn
            s_ok = r0

            a0 = '|'
            invoke sys.out_push_byte
            a0 = mem64[state + kyogre.ST_ERR_COUNT]
            invoke sys.out_dec

            a0 = s_out
            a1 = 512
            invoke _wp12_copy_out
            r0 = s_ok
        end
        ret
    end

_w_f_nm:  byte "t.asm", 0
_w_s_nop: byte "nop", 0
_w_s_rbx: byte "rbx", 0
align 4
