// x86 x87 FPU Encoder & Disassembler (16-, 32-, 64-bit modes)
// Portable assembly (aapcs64 + sysv_x64).

// EmitMemX87Args layout (64 bytes): caller-owned parameter record for emit_mem_x87(args*)
EMX_INSN = 0
EMX_OP   = 8
EMX_MODE = 16
EMX_ES   = 24
EMX_MEM  = 32
EMX_BEST = 40
EMX_OPW  = 48
EMX_EXT  = 56
EMX_SIZE = 64

// ============================================================================
// Portable Contracts (5/5 in src/x86_x87.asm)
// ============================================================================

contract emit_fixed_x87
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end
contract out_st
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end
contract disasm_x87
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
if_arch aarch64
    contract emit_mem_x87
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 768
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract emit_mem_x87
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 768
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end

align 4
// Helper: emit_fixed_x87(es*, best*, packed_ops, oplen) -> (handled=1, ok=1)
emit_fixed_x87:
    do portable
        let es_p @ abi.arg0, best @ abi.arg1, packed @ abi.arg2, oplen @ abi.arg3
        mem64[es_p + x86_enc.ES_OPLEN] = oplen
        mem64[es_p + x86_enc.ES_OP0] = packed
        tail_invoke x86_simd.finish_cand
    end

// Helper: emit_mem_x87(args: EmitMemX87Args*) -> (handled, ok)
// args.EMX_OPW: bits0..7 = op (D8..DF), bit8 = prepend 0x9B (fwait)
emit_mem_x87:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_args @ abi.s0
        frame save abi.lr, abi.s0, locals(f_aro: u8[56]), align 16
            s_args = a0
            a0 = mem64[s_args + EMX_ES]
            a1 = mem64[s_args + EMX_INSN]
            a2 = mem64[s_args + EMX_MODE]
            invoke x86_enc.es_init

            a3 = mem64[s_args + EMX_ES]
            t0 = mem64[s_args + EMX_OPW]
            t1 = t0
            t1 &= 256
            if t1 ~= 0 then
                t1 = 2
                mem64[a3 + x86_enc.ES_OPLEN] = t1
                t0 &= 255
                t0 <<= 8
                t1 = 0x9b
                t0 |= t1
                mem64[a3 + x86_enc.ES_OP0] = t0
            else
                t1 = 1
                mem64[a3 + x86_enc.ES_OPLEN] = t1
                t0 &= 255
                mem64[a3 + x86_enc.ES_OP0] = t0
            end
            t0 = mem64[s_args + EMX_EXT]
            t0 <<= 16
            mem64[a3 + x86_enc.ES_MODRM] = t0

            addr_stack @a0, frame.f_aro
            t0 = mem64[s_args + EMX_INSN]
            mem64[a0 + x86_simd.ARO_INSN] = t0
            t0 = mem64[s_args + EMX_OP]
            mem64[a0 + x86_simd.ARO_OP] = t0
            t0 = mem64[s_args + EMX_MODE]
            mem64[a0 + x86_simd.ARO_MODE] = t0
            t0 = mem64[s_args + EMX_ES]
            mem64[a0 + x86_simd.ARO_ES] = t0
            t0 = mem64[s_args + EMX_MEM]
            mem64[a0 + x86_simd.ARO_MEM] = t0
            t0 = -3                     // MEM ONLY
            mem64[a0 + x86_simd.ARO_RCLS] = t0
            t0 = 0                      // any mem size
            mem64[a0 + x86_simd.ARO_MSZ] = t0
            invoke x86_simd.apply_rm_op
            if r0 == 0 then
                r0 = 0
                r1 = 0
            elseif r0 == 2 then
                r0 = 1
                r1 = 0
            else
                a0 = mem64[s_args + EMX_ES]
                a1 = mem64[s_args + EMX_BEST]
                invoke x86_simd.finish_cand
            end
        end
        ret
    end

// ---- Main x87 Encoder Entry ----
// try_encode(insn*, mode_bits, best*, es*, mem*) -> (handled, ok)
try_encode:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_insn @ abi.s0, s_mode @ abi.s1, s_mnem @ abi.s2, s_nops @ abi.s3, s_op0 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_best: u64, f_es: u64, f_mem: u64, f_tbl: u64, f_enc: u64, f_szh: u64, f_r0: u64, f_r1: u64, f_emx: u8[64]), align 16
            s_insn = a0
            s_mode = a1
            mem64[stack + frame.f_best] = a2
            mem64[stack + frame.f_es] = a3
            mem64[stack + frame.f_mem] = a4

            s_mnem = mem64[s_insn + x86_enc.XI_MNEM]
            s_nops = mem64[s_insn + x86_enc.XI_NOPS]
            s_op0 = s_insn
            s_op0 += x86_enc.XI_OPS

            // Quick reject: x87 mnemonics start with 'f' or "wait"
            t0 = mem8[s_mnem]
            if t0 ~= 'f' then
                if t0 ~= 'w' then
                    goto .unhandled
                end
            end

            // ==== 0-operand x87 instructions ====
            if s_nops == 0 then
                addr.near @t0, x87_0op_tbl
                mem64[stack + frame.f_tbl] = t0
                .loop_0op:
                    t0 = mem64[stack + frame.f_tbl]
                    a1 = mem64[t0]
                    if a1 == 0 then
                        goto .unhandled
                    end
                    a0 = s_mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.f_tbl]
                        t1 = mem64[t0 + 8]          // op0|(op1<<8)|(op2<<16)|(len<<24)
                        mem64[stack + frame.f_enc] = t1
                        a0 = mem64[stack + frame.f_es]
                        a1 = s_insn
                        a2 = s_mode
                        invoke x86_enc.es_init
                        a0 = mem64[stack + frame.f_es]
                        a1 = mem64[stack + frame.f_best]
                        a2 = mem64[stack + frame.f_enc]
                        a3 = a2
                        a2 &= 0xffffff
                        a3 >>= 24
                        invoke emit_fixed_x87
                        goto .done
                    end
                    t0 = mem64[stack + frame.f_tbl]
                    t0 += 16
                    mem64[stack + frame.f_tbl] = t0
                    goto .loop_0op
            end

            // ==== 1-operand x87 instructions ====
            if s_nops == 1 then
                t0 = mem64[s_op0 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t1 = mem64[s_op0 + x86_enc.XO_RCLS]
                    if t1 == x86_enc.XR_GP16 then
                        // 1a. fnstsw ax (DF E0) / fstsw ax (9B DF E0)
                        t0 = mem64[s_op0 + x86_enc.XO_RNUM]
                        if t0 ~= 0 then
                            goto .unhandled
                        end
                        a0 = s_mnem
                        addr.near @a1, s_fnstsw
                        invoke sys.streq
                        if r0 ~= 0 then
                            movi @t0, 0x0200e0df
                            mem64[stack + frame.f_enc] = t0
                        else
                            a0 = s_mnem
                            addr.near @a1, s_fstsw
                            invoke sys.streq
                            if r0 == 0 then
                                goto .unhandled
                            end
                            movi @t0, 0x03e0df9b
                            mem64[stack + frame.f_enc] = t0
                        end
                        a0 = mem64[stack + frame.f_es]
                        a1 = s_insn
                        a2 = s_mode
                        invoke x86_enc.es_init
                        a0 = mem64[stack + frame.f_es]
                        a1 = mem64[stack + frame.f_best]
                        a2 = mem64[stack + frame.f_enc]
                        a3 = a2
                        a2 &= 0xffffff
                        a3 >>= 24
                        invoke emit_fixed_x87
                        goto .done
                    end

                    // 1b. 1-operand st(i)
                    if t1 ~= x86_enc.XR_ST then
                        goto .unhandled
                    end
                    addr.near @t0, x87_1st_tbl
                    mem64[stack + frame.f_tbl] = t0
                    .loop_1st:
                        t0 = mem64[stack + frame.f_tbl]
                        a1 = mem64[t0]
                        if a1 == 0 then
                            goto .unhandled
                        end
                        a0 = s_mnem
                        invoke sys.streq
                        if r0 ~= 0 then
                            t0 = mem64[stack + frame.f_tbl]
                            t1 = mem64[t0 + 8]      // op0 | (base_modrm << 8)
                            a4 = mem64[s_op0 + x86_enc.XO_RNUM]
                            a4 <<= 8
                            t1 += a4
                            mem64[stack + frame.f_enc] = t1
                            a0 = mem64[stack + frame.f_es]
                            a1 = s_insn
                            a2 = s_mode
                            invoke x86_enc.es_init
                            a0 = mem64[stack + frame.f_es]
                            a1 = mem64[stack + frame.f_best]
                            a2 = mem64[stack + frame.f_enc]
                            a3 = 2
                            invoke emit_fixed_x87
                            goto .done
                        end
                        t0 = mem64[stack + frame.f_tbl]
                        t0 += 16
                        mem64[stack + frame.f_tbl] = t0
                        goto .loop_1st
                end

                // 1c. Sized memory table
                if t0 ~= x86_enc.XOP_MEM then
                    goto .unhandled
                end
                t0 = mem64[s_op0 + x86_enc.XO_SZHINT]
                mem64[stack + frame.f_szh] = t0
                addr.near @t0, x87_mem_tbl
                mem64[stack + frame.f_tbl] = t0
                .loop_1mem:
                    t0 = mem64[stack + frame.f_tbl]
                    a1 = mem64[t0]
                    if a1 == 0 then
                        goto .unhandled
                    end
                    a0 = s_mnem
                    invoke sys.streq
                    if r0 ~= 0 then
                        t0 = mem64[stack + frame.f_tbl]
                        a4 = mem64[t0 + 8]          // sz_req
                        a5 = mem64[stack + frame.f_szh]
                        if a4 == 0 then
                            if a5 ~= 0 then
                                goto .unhandled
                            end
                            goto .m1_go
                        end
                        if a5 == 0 then
                            t1 = mem64[t0 + 16]
                            t1 &= 0x1000000         // X87_UNAMB
                            if t1 ~= 0 then
                                goto .m1_go
                            end
                            goto .unhandled
                        end
                        if a5 == a4 then
                            goto .m1_go
                        end
                    end
                    t0 = mem64[stack + frame.f_tbl]
                    t0 += 24
                    mem64[stack + frame.f_tbl] = t0
                    goto .loop_1mem

                .m1_go:
                    t0 = mem64[stack + frame.f_tbl]
                    t1 = mem64[t0 + 16]
                    a4 = t1
                    a4 >>= 16
                    a4 &= 7                         // ext
                    t1 &= 0x1ff                     // op | wait_flag
                    addr_stack @a0, frame.f_emx
                    mem64[a0 + EMX_INSN] = s_insn
                    mem64[a0 + EMX_OP] = s_op0
                    mem64[a0 + EMX_MODE] = s_mode
                    a1 = mem64[stack + frame.f_es]
                    mem64[a0 + EMX_ES] = a1
                    a1 = mem64[stack + frame.f_mem]
                    mem64[a0 + EMX_MEM] = a1
                    a1 = mem64[stack + frame.f_best]
                    mem64[a0 + EMX_BEST] = a1
                    mem64[a0 + EMX_OPW] = t1
                    mem64[a0 + EMX_EXT] = a4
                    invoke emit_mem_x87
                    goto .done
            end

            // ==== 2-operand x87 instructions: st(0), st(i) or st(i), st(0) ====
            if s_nops ~= 2 then
                goto .unhandled
            end
            a4 = s_op0
            a4 += x86_enc.XO_SIZE                   // op1
            t0 = mem64[s_op0 + x86_enc.XO_KIND]
            if t0 ~= x86_enc.XOP_REG then
                goto .unhandled
            end
            t0 = mem64[a4 + x86_enc.XO_KIND]
            if t0 ~= x86_enc.XOP_REG then
                goto .unhandled
            end
            t0 = mem64[s_op0 + x86_enc.XO_RCLS]
            if t0 ~= x86_enc.XR_ST then
                goto .unhandled
            end
            t0 = mem64[a4 + x86_enc.XO_RCLS]
            if t0 ~= x86_enc.XR_ST then
                goto .unhandled
            end
            t0 = mem64[s_op0 + x86_enc.XO_RNUM]
            mem64[stack + frame.f_r0] = t0
            t1 = mem64[a4 + x86_enc.XO_RNUM]
            mem64[stack + frame.f_r1] = t1

            addr.near @t0, x87_2st_tbl
            mem64[stack + frame.f_tbl] = t0
            .loop_2st:
                t0 = mem64[stack + frame.f_tbl]
                a1 = mem64[t0]
                if a1 == 0 then
                    goto .unhandled
                end
                a0 = s_mnem
                invoke sys.streq
                if r0 ~= 0 then
                    t0 = mem64[stack + frame.f_tbl]
                    a4 = mem64[stack + frame.f_r0]
                    a5 = mem64[stack + frame.f_r1]
                    t1 = 0
                    if a4 == 0 then
                        t1 = mem64[t0 + 8]
                        if t1 ~= 0 then
                            a5 <<= 8
                            t1 += a5
                            goto .s2_emit
                        end
                    end
                    if a5 ~= 0 then
                        goto .unhandled
                    end
                    t1 = mem64[t0 + 16]
                    if t1 == 0 then
                        goto .unhandled
                    end
                    a4 <<= 8
                    t1 += a4
                .s2_emit:
                    mem64[stack + frame.f_enc] = t1
                    a0 = mem64[stack + frame.f_es]
                    a1 = s_insn
                    a2 = s_mode
                    invoke x86_enc.es_init
                    a0 = mem64[stack + frame.f_es]
                    a1 = mem64[stack + frame.f_best]
                    a2 = mem64[stack + frame.f_enc]
                    a3 = 2
                    invoke emit_fixed_x87
                    goto .done
                end
                t0 = mem64[stack + frame.f_tbl]
                t0 += 24
                mem64[stack + frame.f_tbl] = t0
                goto .loop_2st

        .unhandled:
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ============================================================================
// x87 FPU Disassembler: disasm_x87(Dec*, op [0x9B or 0xD8..0xDF]) -> ok
// ============================================================================
out_st:
    do portable
        let a0 @ abi.arg0, s_idx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_idx = a0
            addr.near @a0, s_st_lp
            invoke sys.out_cstr
            a0 = s_idx
            invoke sys.out_dec
            a0 = ')'
            invoke sys.out_push_byte
        end
        ret
    end

disasm_x87:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let s_dc @ abi.s0, s_op @ abi.s1, s_mrm @ abi.s2, s_name @ abi.s3, s_aux @ abi.s4
        assert_distinct r0, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_rmstr: u64), align 16
            s_dc = a0
            s_op = a1

            if s_op == 0x9b then
                addr.near @a0, s_wait
                invoke sys.out_cstr
                r0 = 1
                goto .dx_ret
            end

            // Peek modrm byte
            t0 = mem64[s_dc + x86_dis.DC_POS]
            t1 = mem64[s_dc + x86_dis.DC_LEN]
            if t0 >=s t1 then
                goto .dx_fail
            end
            a2 = mem64[s_dc + x86_dis.DC_CODE]
            s_mrm = mem8[a2 + t0]
            a3 = s_mrm
            a3 >>= 6
            if a3 == 3 then
                goto .dx_reg
            end

            // ---- Memory form (mod != 3): lookup in x87_dis_mem_tbl[(op-0xD8)*8 + ext] ----
            a3 = s_mrm
            a3 >>= 3
            a3 &= 7                         // ext
            t0 = s_op
            t0 -= 0xd8
            t0 <<= 3
            t0 += a3                        // 0..63
            t0 <<= 4                        // * 16 bytes per entry
            addr.near @t1, x87_dis_mem_tbl
            t1 += t0
            s_name = mem64[t1]
            if s_name == 0 then
                goto .dx_fail
            end
            s_aux = mem64[t1 + 8]           // sz (0=unsized, 2/4/8/10)
            a0 = s_dc
            a1 = s_aux
            a2 = 0
            if s_aux ~= 0 then
                a2 = 1                      // show_sz = (sz != 0)
            end
            a3 = 0
            invoke x86_dis.decode_modrm_str
            if r0 == 0 then
                goto .dx_fail
            end
            mem64[stack + frame.f_rmstr] = a2
            a0 = s_name
            invoke sys.out_cstr
            a0 = ' '
            invoke sys.out_push_byte
            a0 = mem64[stack + frame.f_rmstr]
            invoke sys.out_cstr
            r0 = 1
            goto .dx_ret

            // ---- Register form (mod == 3, modrm in C0..FF) ----
        .dx_reg:
            t0 += 1
            mem64[s_dc + x86_dis.DC_POS] = t0
            // Check exact 2-byte fixed opcodes (op | (modrm<<8)) in x87_dis_fix_tbl
            t0 = s_mrm
            t0 <<= 8
            t0 |= s_op
            addr.near @t1, x87_dis_fix_tbl
            .loop_fix:
                a2 = mem64[t1]
                if a2 == 0 then
                    goto .dx_reg_grp
                end
                if a2 == t0 then
                    a0 = mem64[t1 + 8]
                    invoke sys.out_cstr
                    r0 = 1
                    goto .dx_ret
                end
                t1 += 16
                goto .loop_fix

        .dx_reg_grp:
            // Group lookup: idx = (op - 0xD8)*8 + ((modrm >> 3) & 7), sti = modrm & 7
            a3 = s_mrm
            a3 >>= 3
            a3 &= 7
            t0 = s_op
            t0 -= 0xd8
            t0 <<= 3
            t0 += a3                        // 0..63
            t0 <<= 4
            addr.near @t1, x87_dis_reg_tbl
            t1 += t0
            s_name = mem64[t1]
            if s_name == 0 then
                goto .dx_fail
            end
            s_aux = mem64[t1 + 8]           // fmt: 1="st(i)", 2="st(0), st(i)", 3="st(i), st(0)"
            s_mrm &= 7                      // sti (0..7)
            a0 = s_name
            invoke sys.out_cstr
            a0 = ' '
            invoke sys.out_push_byte
            if s_aux == 1 then
                a0 = s_mrm
                invoke out_st
                r0 = 1
                goto .dx_ret
            elseif s_aux == 2 then
                a0 = 0
                invoke out_st
                addr.near @a0, s_xcm
                invoke sys.out_cstr
                a0 = s_mrm
                invoke out_st
                r0 = 1
                goto .dx_ret
            else
                a0 = s_mrm
                invoke out_st
                addr.near @a0, s_xcm
                invoke sys.out_cstr
                a0 = 0
                invoke out_st
                r0 = 1
                goto .dx_ret
            end

        .dx_fail:
            r0 = 0
        .dx_ret:
        end
        ret
    end

// ============================================================================
// x87 Tables & Strings
// ============================================================================
s_st_lp:   byte "st(",0
s_xcm:     byte ", ",0
s_wait:    byte "wait",0
s_fwait:   byte "fwait",0
s_fnop:    byte "fnop",0
s_fchs:    byte "fchs",0
s_fabs:    byte "fabs",0
s_ftst:    byte "ftst",0
s_fxam:    byte "fxam",0
s_fld1:    byte "fld1",0
s_fldl2t:  byte "fldl2t",0
s_fldl2e:  byte "fldl2e",0
s_fldpi:   byte "fldpi",0
s_fldlg2:  byte "fldlg2",0
s_fldln2:  byte "fldln2",0
s_fldz:    byte "fldz",0
s_f2xm1:   byte "f2xm1",0
s_fyl2x:   byte "fyl2x",0
s_fptan:   byte "fptan",0
s_fpatan:  byte "fpatan",0
s_fxtract: byte "fxtract",0
s_fprem1:  byte "fprem1",0
s_fdecstp: byte "fdecstp",0
s_fincstp: byte "fincstp",0
s_fprem:   byte "fprem",0
s_fyl2xp1: byte "fyl2xp1",0
s_fsqrt:   byte "fsqrt",0
s_fsincos: byte "fsincos",0
s_frndint: byte "frndint",0
s_fscale:  byte "fscale",0
s_fsin:    byte "fsin",0
s_fcos:    byte "fcos",0
s_fcompp:  byte "fcompp",0
s_fucompp: byte "fucompp",0
s_fnclex:  byte "fnclex",0
s_fclex:   byte "fclex",0
s_fninit:  byte "fninit",0
s_finit:   byte "finit",0
s_fnstsw_ax: byte "fnstsw ax",0

s_fld:     byte "fld",0
s_fst:     byte "fst",0
s_fstp:    byte "fstp",0
s_fxch:    byte "fxch",0
s_fild:    byte "fild",0
s_fist:    byte "fist",0
s_fistp:   byte "fistp",0
s_fisttp:  byte "fisttp",0
s_fbld:    byte "fbld",0
s_fbstp:   byte "fbstp",0
s_fadd:    byte "fadd",0
s_fmul:    byte "fmul",0
s_fcom:    byte "fcom",0
s_fcomp:   byte "fcomp",0
s_fsub:    byte "fsub",0
s_fsubr:   byte "fsubr",0
s_fdiv:    byte "fdiv",0
s_fdivr:   byte "fdivr",0
s_faddp:   byte "faddp",0
s_fmulp:   byte "fmulp",0
s_fsubp:   byte "fsubp",0
s_fsubrp:  byte "fsubrp",0
s_fdivp:   byte "fdivp",0
s_fdivrp:  byte "fdivrp",0
s_fiadd:   byte "fiadd",0
s_fimul:   byte "fimul",0
s_ficom:   byte "ficom",0
s_ficomp:  byte "ficomp",0
s_fisub:   byte "fisub",0
s_fisubr:  byte "fisubr",0
s_fidiv:   byte "fidiv",0
s_fidivr:  byte "fidivr",0
s_fucom:   byte "fucom",0
s_fucomp:  byte "fucomp",0
s_fcomi:   byte "fcomi",0
s_fcomip:  byte "fcomip",0
s_fucomi:  byte "fucomi",0
s_fucomip: byte "fucomip",0
s_ffree:   byte "ffree",0
s_ffreep:  byte "ffreep",0
s_fcmovb:  byte "fcmovb",0
s_fcmove:  byte "fcmove",0
s_fcmovbe: byte "fcmovbe",0
s_fcmovu:  byte "fcmovu",0
s_fcmovnb: byte "fcmovnb",0
s_fcmovne: byte "fcmovne",0
s_fcmovnbe: byte "fcmovnbe",0
s_fcmovnu: byte "fcmovnu",0
s_fldcw:   byte "fldcw",0
s_fnstcw:  byte "fnstcw",0
s_fstcw:   byte "fstcw",0
s_fnstsw:  byte "fnstsw",0
s_fstsw:   byte "fstsw",0
s_fldenv:  byte "fldenv",0
s_fnstenv: byte "fnstenv",0
s_fstenv:  byte "fstenv",0
s_frstor:  byte "frstor",0
s_fnsave:  byte "fnsave",0
s_fsave:   byte "fsave",0

align 8
x87_0op_tbl:
    qword s_wait,    0x9b | (1<<24)
    qword s_fwait,   0x9b | (1<<24)
    qword s_fnop,    0xd0d9 | (2<<24)
    qword s_fchs,    0xe0d9 | (2<<24)
    qword s_fabs,    0xe1d9 | (2<<24)
    qword s_ftst,    0xe4d9 | (2<<24)
    qword s_fxam,    0xe5d9 | (2<<24)
    qword s_fld1,    0xe8d9 | (2<<24)
    qword s_fldl2t,  0xe9d9 | (2<<24)
    qword s_fldl2e,  0xead9 | (2<<24)
    qword s_fldpi,   0xebd9 | (2<<24)
    qword s_fldlg2,  0xecd9 | (2<<24)
    qword s_fldln2,  0xedd9 | (2<<24)
    qword s_fldz,    0xeed9 | (2<<24)
    qword s_f2xm1,   0xf0d9 | (2<<24)
    qword s_fyl2x,   0xf1d9 | (2<<24)
    qword s_fptan,   0xf2d9 | (2<<24)
    qword s_fpatan,  0xf3d9 | (2<<24)
    qword s_fxtract, 0xf4d9 | (2<<24)
    qword s_fprem1,  0xf5d9 | (2<<24)
    qword s_fdecstp, 0xf6d9 | (2<<24)
    qword s_fincstp, 0xf7d9 | (2<<24)
    qword s_fprem,   0xf8d9 | (2<<24)
    qword s_fyl2xp1, 0xf9d9 | (2<<24)
    qword s_fsqrt,   0xfad9 | (2<<24)
    qword s_fsincos, 0xfbd9 | (2<<24)
    qword s_frndint, 0xfcd9 | (2<<24)
    qword s_fscale,  0xfdd9 | (2<<24)
    qword s_fsin,    0xfed9 | (2<<24)
    qword s_fcos,    0xffd9 | (2<<24)
    qword s_fcompp,  0xd9de | (2<<24)
    qword s_fucompp, 0xe9da | (2<<24)
    qword s_fnclex,  0xe2db | (2<<24)
    qword s_fclex,   0xe2db9b | (3<<24)
    qword s_fninit,  0xe3db | (2<<24)
    qword s_finit,   0xe3db9b | (3<<24)
    // Implicit-operand 0-op forms (st(1))
    qword s_fxch,    0xc9d9 | (2<<24)
    qword s_fcom,    0xd1d8 | (2<<24)
    qword s_fcomp,   0xd9d8 | (2<<24)
    qword s_fucom,   0xe1dd | (2<<24)
    qword s_fucomp,  0xe9dd | (2<<24)
    qword s_faddp,   0xc1de | (2<<24)
    qword s_fmulp,   0xc9de | (2<<24)
    qword s_fsubrp,  0xe1de | (2<<24)
    qword s_fsubp,   0xe9de | (2<<24)
    qword s_fdivrp,  0xf1de | (2<<24)
    qword s_fdivp,   0xf9de | (2<<24)
    qword 0, 0

x87_1st_tbl:
    qword s_fld,     0xc0d9
    qword s_fxch,    0xc8d9
    qword s_fst,     0xd0dd
    qword s_fstp,    0xd8dd
    qword s_fcom,    0xd0d8
    qword s_fcomp,   0xd8d8
    qword s_fucom,   0xe0dd
    qword s_fucomp,  0xe8dd
    qword s_ffree,   0xc0dd
    qword s_ffreep,  0xc0df
    qword s_fcomi,   0xf0db
    qword s_fcomip,  0xf0df
    qword s_fucomi,  0xe8db
    qword s_fucomip, 0xe8df
    qword s_faddp,   0xc0de
    qword s_fmulp,   0xc8de
    qword s_fsubrp,  0xe0de
    qword s_fsubp,   0xe8de
    qword s_fdivrp,  0xf0de
    qword s_fdivp,   0xf8de
    qword 0, 0

x87_2st_tbl:
    // name, st(0),st(i) enc, st(i),st(0) enc
    qword s_fadd,     0xc0d8, 0xc0dc
    qword s_fmul,     0xc8d8, 0xc8dc
    qword s_fsub,     0xe0d8, 0xe8dc
    qword s_fsubr,    0xe8d8, 0xe0dc
    qword s_fdiv,     0xf0d8, 0xf8dc
    qword s_fdivr,    0xf8d8, 0xf0dc
    qword s_faddp,    0,      0xc0de
    qword s_fmulp,    0,      0xc8de
    qword s_fsubp,    0,      0xe8de
    qword s_fsubrp,   0,      0xe0de
    qword s_fdivp,    0,      0xf8de
    qword s_fdivrp,   0,      0xf0de
    qword s_fcomi,    0xf0db, 0
    qword s_fcomip,   0xf0df, 0
    qword s_fucomi,   0xe8db, 0
    qword s_fucomip,  0xe8df, 0
    qword s_fcmovb,   0xc0da, 0
    qword s_fcmove,   0xc8da, 0
    qword s_fcmovbe,  0xd0da, 0
    qword s_fcmovu,   0xd8da, 0
    qword s_fcmovnb,  0xc0db, 0
    qword s_fcmovne,  0xc8db, 0
    qword s_fcmovnbe, 0xd0db, 0
    qword s_fcmovnu,  0xd8db, 0
    qword 0, 0, 0

X87_UNAMB = 1 << 24
X87_WAIT  = 1 << 8

x87_mem_tbl:
    // name, sz_req (0=unsized), op | wait | (ext<<16) | (X87_UNAMB if single size)
    qword s_fld,     4,  0xd9 | (0<<16)
    qword s_fld,     8,  0xdd | (0<<16)
    qword s_fld,     10, 0xdb | (5<<16)
    qword s_fst,     4,  0xd9 | (2<<16)
    qword s_fst,     8,  0xdd | (2<<16)
    qword s_fstp,    4,  0xd9 | (3<<16)
    qword s_fstp,    8,  0xdd | (3<<16)
    qword s_fstp,    10, 0xdb | (7<<16)
    qword s_fbld,    10, 0xdf | (4<<16) | X87_UNAMB
    qword s_fbstp,   10, 0xdf | (6<<16) | X87_UNAMB
    qword s_fild,    2,  0xdf | (0<<16)
    qword s_fild,    4,  0xdb | (0<<16)
    qword s_fild,    8,  0xdf | (5<<16)
    qword s_fist,    2,  0xdf | (2<<16)
    qword s_fist,    4,  0xdb | (2<<16)
    qword s_fistp,   2,  0xdf | (3<<16)
    qword s_fistp,   4,  0xdb | (3<<16)
    qword s_fistp,   8,  0xdf | (7<<16)
    qword s_fisttp,  2,  0xdf | (1<<16)
    qword s_fisttp,  4,  0xdb | (1<<16)
    qword s_fisttp,  8,  0xdd | (1<<16)
    // FP arithmetic m32fp (D8) / m64fp (DC)
    qword s_fadd,    4,  0xd8 | (0<<16)
    qword s_fadd,    8,  0xdc | (0<<16)
    qword s_fmul,    4,  0xd8 | (1<<16)
    qword s_fmul,    8,  0xdc | (1<<16)
    qword s_fcom,    4,  0xd8 | (2<<16)
    qword s_fcom,    8,  0xdc | (2<<16)
    qword s_fcomp,   4,  0xd8 | (3<<16)
    qword s_fcomp,   8,  0xdc | (3<<16)
    qword s_fsub,    4,  0xd8 | (4<<16)
    qword s_fsub,    8,  0xdc | (4<<16)
    qword s_fsubr,   4,  0xd8 | (5<<16)
    qword s_fsubr,   8,  0xdc | (5<<16)
    qword s_fdiv,    4,  0xd8 | (6<<16)
    qword s_fdiv,    8,  0xdc | (6<<16)
    qword s_fdivr,   4,  0xd8 | (7<<16)
    qword s_fdivr,   8,  0xdc | (7<<16)
    // Integer arithmetic m16int (DE) / m32int (DA)
    qword s_fiadd,   2,  0xde | (0<<16)
    qword s_fiadd,   4,  0xda | (0<<16)
    qword s_fimul,   2,  0xde | (1<<16)
    qword s_fimul,   4,  0xda | (1<<16)
    qword s_ficom,   2,  0xde | (2<<16)
    qword s_ficom,   4,  0xda | (2<<16)
    qword s_ficomp,  2,  0xde | (3<<16)
    qword s_ficomp,  4,  0xda | (3<<16)
    qword s_fisub,   2,  0xde | (4<<16)
    qword s_fisub,   4,  0xda | (4<<16)
    qword s_fisubr,  2,  0xde | (5<<16)
    qword s_fisubr,  4,  0xda | (5<<16)
    qword s_fidiv,   2,  0xde | (6<<16)
    qword s_fidiv,   4,  0xda | (6<<16)
    qword s_fidivr,  2,  0xde | (7<<16)
    qword s_fidivr,  4,  0xda | (7<<16)
    // Control / environment / state
    qword s_fldcw,   2,  0xd9 | (5<<16) | X87_UNAMB
    qword s_fnstcw,  2,  0xd9 | (7<<16) | X87_UNAMB
    qword s_fstcw,   2,  0xd9 | X87_WAIT | (7<<16) | X87_UNAMB
    qword s_fnstsw,  2,  0xdd | (7<<16) | X87_UNAMB
    qword s_fstsw,   2,  0xdd | X87_WAIT | (7<<16) | X87_UNAMB
    qword s_fldenv,  0,  0xd9 | (4<<16)
    qword s_fnstenv, 0,  0xd9 | (6<<16)
    qword s_fstenv,  0,  0xd9 | X87_WAIT | (6<<16)
    qword s_frstor,  0,  0xdd | (4<<16)
    qword s_fnsave,  0,  0xdd | (6<<16)
    qword s_fsave,   0,  0xdd | X87_WAIT | (6<<16)
    qword 0, 0, 0

// Disassembler memory table: 64 entries = (op - 0xD8)*8 + ext -> (name, sz)
x87_dis_mem_tbl:
    // D8 /0..7 (m32fp)
    qword s_fadd, 4,    s_fmul, 4,    s_fcom, 4,    s_fcomp, 4
    qword s_fsub, 4,    s_fsubr, 4,   s_fdiv, 4,    s_fdivr, 4
    // D9 /0..7
    qword s_fld, 4,     0, 0,         s_fst, 4,     s_fstp, 4
    qword s_fldenv, 0,  s_fldcw, 2,   s_fnstenv, 0, s_fnstcw, 2
    // DA /0..7 (m32int)
    qword s_fiadd, 4,   s_fimul, 4,   s_ficom, 4,   s_ficomp, 4
    qword s_fisub, 4,   s_fisubr, 4,  s_fidiv, 4,   s_fidivr, 4
    // DB /0..7
    qword s_fild, 4,    s_fisttp, 4,  s_fist, 4,    s_fistp, 4
    qword 0, 0,         s_fld, 10,    0, 0,         s_fstp, 10
    // DC /0..7 (m64fp)
    qword s_fadd, 8,    s_fmul, 8,    s_fcom, 8,    s_fcomp, 8
    qword s_fsub, 8,    s_fsubr, 8,   s_fdiv, 8,    s_fdivr, 8
    // DD /0..7
    qword s_fld, 8,     s_fisttp, 8,  s_fst, 8,     s_fstp, 8
    qword s_frstor, 0,  0, 0,         s_fnsave, 0,  s_fnstsw, 2
    // DE /0..7 (m16int)
    qword s_fiadd, 2,   s_fimul, 2,   s_ficom, 2,   s_ficomp, 2
    qword s_fisub, 2,   s_fisubr, 2,  s_fidiv, 2,   s_fidivr, 2
    // DF /0..7
    qword s_fild, 2,    s_fisttp, 2,  s_fist, 2,    s_fistp, 2
    qword s_fbld, 10,   s_fild, 8,    s_fbstp, 10,  s_fistp, 8

// Disassembler exact 2-byte fixed reg-form table: (op | (modrm<<8), cstr*)
x87_dis_fix_tbl:
    qword 0xd0d9, s_fnop
    qword 0xe0d9, s_fchs
    qword 0xe1d9, s_fabs
    qword 0xe4d9, s_ftst
    qword 0xe5d9, s_fxam
    qword 0xe8d9, s_fld1
    qword 0xe9d9, s_fldl2t
    qword 0xead9, s_fldl2e
    qword 0xebd9, s_fldpi
    qword 0xecd9, s_fldlg2
    qword 0xedd9, s_fldln2
    qword 0xeed9, s_fldz
    qword 0xf0d9, s_f2xm1
    qword 0xf1d9, s_fyl2x
    qword 0xf2d9, s_fptan
    qword 0xf3d9, s_fpatan
    qword 0xf4d9, s_fxtract
    qword 0xf5d9, s_fprem1
    qword 0xf6d9, s_fdecstp
    qword 0xf7d9, s_fincstp
    qword 0xf8d9, s_fprem
    qword 0xf9d9, s_fyl2xp1
    qword 0xfad9, s_fsqrt
    qword 0xfbd9, s_fsincos
    qword 0xfcd9, s_frndint
    qword 0xfdd9, s_fscale
    qword 0xfed9, s_fsin
    qword 0xffd9, s_fcos
    qword 0xe9da, s_fucompp
    qword 0xe2db, s_fnclex
    qword 0xe3db, s_fninit
    qword 0xd9de, s_fcompp
    qword 0xe0df, s_fnstsw_ax
    qword 0, 0

// Disassembler register-group table: 64 entries = (op - 0xD8)*8 + ((modrm>>3)&7)
// fmt: 1="st(i)", 2="st(0), st(i)", 3="st(i), st(0)"
x87_dis_reg_tbl:
    // D8 C0..FF
    qword s_fadd, 2,    s_fmul, 2,    s_fcom, 1,    s_fcomp, 1
    qword s_fsub, 2,    s_fsubr, 2,   s_fdiv, 2,    s_fdivr, 2
    // D9 C0..FF (C0=fld, C8=fxch; D0..FF handled in fix_tbl)
    qword s_fld, 1,     s_fxch, 1,    0, 0,         0, 0
    qword 0, 0,         0, 0,         0, 0,         0, 0
    // DA C0..FF (fcmovb/e/be/u)
    qword s_fcmovb, 2,  s_fcmove, 2,  s_fcmovbe, 2, s_fcmovu, 2
    qword 0, 0,         0, 0,         0, 0,         0, 0
    // DB C0..FF (fcmovnb/ne/nbe/nu, fucomi, fcomi)
    qword s_fcmovnb, 2, s_fcmovne, 2, s_fcmovnbe, 2, s_fcmovnu, 2
    qword 0, 0,         s_fucomi, 2,  s_fcomi, 2,   0, 0
    // DC C0..FF (reversed sub/subr/div/divr!)
    qword s_fadd, 3,    s_fmul, 3,    0, 0,         0, 0
    qword s_fsubr, 3,   s_fsub, 3,    s_fdivr, 3,   s_fdiv, 3
    // DD C0..FF (ffree, fst, fstp, fucom, fucomp)
    qword s_ffree, 1,   0, 0,         s_fst, 1,     s_fstp, 1
    qword s_fucom, 1,   s_fucomp, 1,  0, 0,         0, 0
    // DE C0..FF (faddp, fmulp, fsubrp, fsubp, fdivrp, fdivp)
    qword s_faddp, 3,   s_fmulp, 3,   0, 0,         0, 0
    qword s_fsubrp, 3,  s_fsubp, 3,   s_fdivrp, 3,  s_fdivp, 3
    // DF C0..FF (ffreep, fucomip, fcomip)
    qword s_ffreep, 1,  0, 0,         0, 0,         0, 0
    qword 0, 0,         s_fucomip, 2, s_fcomip, 2,  0, 0
