// Kyogre Advisor — Proven Optimization Rules (AArch64 & x86-64, portable assembly)

AO_SIZE2 = 2 * a64_enc.AO_SIZE

// ============================================================================
// Portable Contracts (8 self-contained routines; check_zero_branch,
// check_x86_proven_rules, check_address_arithmetic, and
// check_constant_materialization call uncontracted advise.eval_pure_* and are
// proven standalone against contracted stubs on both ABIs)
// ============================================================================

contract check_branch_to_next
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract check_redundant_move
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract check_multiply_add
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract next_insn_idx
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, flags
    stack_max 64
    stack_net 0
end

contract a64_can_single_mov_imm
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end

contract check_repeat_zero_test
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract check_flag_source
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract check_direct_match_dispatch
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

if_arch aarch64
    contract check_zero_branch
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract check_x86_proven_rules
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract check_address_arithmetic
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract check_constant_materialization
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 640
        stack_net 0
    end
elseif_arch x86
    contract check_zero_branch
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract check_x86_proven_rules
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract check_address_arithmetic
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract check_constant_materialization
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 640
        stack_net 0
    end
end

// ============================================================================
// Core Proven Optimization Rules
// ============================================================================

align 4
// check_zero_branch(arg0=AdviseCtx*) — AArch64: cmp Xn/Wn, #0 + b.eq/b.ne -> cbz/cbnz
check_zero_branch:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, bs @ abi.s3, bins @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, s2s: u64, is_eq: u64, cs_st: u64, cins: u64, rcls: u64, rnum: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem64[ctx + advise.AC_CFG_CONV]
                if t0 ~= 0 then
                    addr.near @a0, d_r_zbr
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        t0 = mem64[ctx + advise.AC_CFG]
                        mem64[stack + frame.cfg] = t0
                        t0 = mem64[ctx + advise.AC_SYM2STMT]
                        mem64[stack + frame.s2s] = t0
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            bs = r0
                            t0 = mem64[bs + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[bs + kyogre.SN_SUGAR]
                                if t0 == 0 then
                                    bins = mem64[bs + kyogre.SN_ARG1]
                                    if bins ~= 0 then
                                        a0 = mem64[bins + a64_enc.AI_MNEM]
                                        if a0 ~= 0 then
                                            t0 = 0
                                            addr.near @a1, d_m_beq
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                t0 = 1
                                                t1 = 1
                                                mem64[stack + frame.is_eq] = t1
                                            else
                                                a0 = mem64[bins + a64_enc.AI_MNEM]
                                                addr.near @a1, d_m_bne
                                                invoke sys.streq
                                                if r0 ~= 0 then
                                                    t0 = 1
                                                    t1 = 0
                                                    mem64[stack + frame.is_eq] = t1
                                                end
                                            end
                                            if t0 ~= 0 then
                                                t0 = mem64[bins + a64_enc.AI_NOPS]
                                                if t0 == 1 then
                                                    t0 = bins
                                                    t0 += a64_enc.AI_OPS
                                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                                    if t1 == a64_enc.AOP_IMM then
                                                        a0 = ctx
                                                        a1 = idx
                                                        invoke advise.find_single_entry_prev_insn
                                                        if r0 >=s 0 then
                                                            a0 := r0
                                                            invoke core.stmt_ptr
                                                            mem64[stack + frame.cs_st] = r0
                                                            t0 = mem64[r0 + kyogre.SN_SUGAR]
                                                            if t0 == 0 then
                                                                t1 = mem64[r0 + kyogre.SN_ARG1]
                                                                if t1 ~= 0 then
                                                                    mem64[stack + frame.cins] = t1
                                                                    a0 = mem64[t1 + a64_enc.AI_MNEM]
                                                                    addr.near @a1, advise.m_cmp
                                                                    invoke sys.streq
                                                                    if r0 ~= 0 then
                                                                        t1 = mem64[stack + frame.cins]
                                                                        t0 = mem64[t1 + a64_enc.AI_NOPS]
                                                                        if t0 == 2 then
                                                                            t1 += a64_enc.AI_OPS
                                                                            t0 = mem64[t1 + a64_enc.AO_KIND]
                                                                            if t0 == a64_enc.AOP_REG then
                                                                                t0 = mem64[t1 + a64_enc.AO_A]
                                                                                u0 = mem64[t1 + a64_enc.AO_B]
                                                                                mem64[stack + frame.rcls] = t0
                                                                                mem64[stack + frame.rnum] = u0
                                                                                if t0 == a64_enc.RCLS_X then
                                                                                    t0 = 1
                                                                                else
                                                                                    if t0 == a64_enc.RCLS_W then
                                                                                        t0 = 1
                                                                                    else
                                                                                        t0 = 0
                                                                                    end
                                                                                end
                                                                                if t0 ~= 0 then
                                                                                    if u0 <=u 30 then
                                                                                        t1 += a64_enc.AO_SIZE
                                                                                        t0 = mem64[t1 + a64_enc.AO_KIND]
                                                                                        if t0 == a64_enc.AOP_IMM then
                                                                                            a0 = mem64[stack + frame.cs_st]
                                                                                            a1 = mem64[t1 + a64_enc.AO_E]
                                                                                            invoke advise.eval_pure_i64
                                                                                            if r1 ~= 0 then
                                                                                                if r0 == 0 then
                                                                                                    // Require ALL NZCV dead on exit of b.eq/b.ne
                                                                                                    t0 = idx
                                                                                                    t1 = advise.CF_SIZE
                                                                                                    t0 *= t1
                                                                                                    t1 = mem64[stack + frame.cfg]
                                                                                                    t0 += t1
                                                                                                    t0 = mem64[t0 + advise.CF_LIVE_F]
                                                                                                    t0 >>= 32
                                                                                                    t0 &= advise.AF_ALL
                                                                                                    if t0 == 0 then
                                                                                                        t0 = bins
                                                                                                        t0 += a64_enc.AI_OPS
                                                                                                        a0 = bs
                                                                                                        a1 = mem64[t0 + a64_enc.AO_E]
                                                                                                        invoke advise.resolve_expr_to_label_sym
                                                                                                        if r0 >=s 0 then
                                                                                                            t0 = mem64[stack + frame.s2s]
                                                                                                            a0 = mem64[t0 + r0 * 8]
                                                                                                            if a0 >=s 0 then
                                                                                                                invoke core.stmt_ptr
                                                                                                                t0 = mem64[r0 + kyogre.SN_OFFSET]
                                                                                                                t1 = mem64[stack + frame.cs_st]
                                                                                                                t1 = mem64[t1 + kyogre.SN_OFFSET]
                                                                                                                t0 -= t1
                                                                                                                movi @t1, 1 << 20
                                                                                                                if t0 <s t1 then
                                                                                                                    t1 = -t1
                                                                                                                    if t0 >=s t1 then
                                                                                                                        t1 = mem64[stack + frame.cs_st]
                                                                                                                        a0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                                        a1 = mem64[t1 + kyogre.SN_LINE]
                                                                                                                        addr.near @a2, d_r_zbr
                                                                                                                        invoke advise.is_suppressed_at
                                                                                                                        if r0 == 0 then
                                                                                                                            invoke advise.sb_begin
                                                                                                                            mem64[stack + frame.sbp] = r0
                                                                                                                            a0 = '`'
                                                                                                                            invoke advise.sb_ch
                                                                                                                            t0 = mem64[stack + frame.is_eq]
                                                                                                                            if t0 ~= 0 then
                                                                                                                                addr.near @a0, advise.m_cbz
                                                                                                                            else
                                                                                                                                addr.near @a0, advise.m_cbnz
                                                                                                                            end
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            a0 = ' '
                                                                                                                            invoke advise.sb_ch
                                                                                                                            a0 = mem64[stack + frame.rcls]
                                                                                                                            a1 = mem64[stack + frame.rnum]
                                                                                                                            invoke advise.sb_a64_reg
                                                                                                                            addr.near @a0, advise.s_cma
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            t0 = bins
                                                                                                                            t0 += a64_enc.AI_OPS
                                                                                                                            a0 = mem64[t0 + a64_enc.AO_E]
                                                                                                                            invoke advise.sb_target_expr
                                                                                                                            addr.near @a0, d_s_zb_m2
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            a0 = mem64[stack + frame.rcls]
                                                                                                                            a1 = mem64[stack + frame.rnum]
                                                                                                                            invoke advise.sb_a64_reg
                                                                                                                            addr.near @a0, d_s_zb_m3
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            a0 = mem64[bins + a64_enc.AI_MNEM]
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            a0 = ' '
                                                                                                                            invoke advise.sb_ch
                                                                                                                            t0 = bins
                                                                                                                            t0 += a64_enc.AI_OPS
                                                                                                                            a0 = mem64[t0 + a64_enc.AO_E]
                                                                                                                            invoke advise.sb_target_expr
                                                                                                                            addr.near @a0, d_s_zb_m4
                                                                                                                            invoke advise.sb_cstr
                                                                                                                            a0 = mem64[stack + frame.sbp]
                                                                                                                            invoke advise.sb_end
                                                                                                                            addr_stack @a1, frame.fd
                                                                                                                            addr.near @t0, d_r_zbr
                                                                                                                            mem64[a1 + advise.FD_RULE] = t0
                                                                                                                            t1 = mem64[stack + frame.cs_st]
                                                                                                                            t0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                                            mem64[a1 + advise.FD_FILE] = t0
                                                                                                                            t0 = mem64[t1 + kyogre.SN_LINE]
                                                                                                                            mem64[a1 + advise.FD_LINE] = t0
                                                                                                                            mem64[a1 + advise.FD_MSG] = r0
                                                                                                                            addr.near @t0, d_s_zb_act
                                                                                                                            mem64[a1 + advise.FD_ACT] = t0
                                                                                                                            addr.near @t0, d_s_zb_can
                                                                                                                            mem64[a1 + advise.FD_CAN] = t0
                                                                                                                            addr.near @t0, d_s_zb_evs
                                                                                                                            mem64[a1 + advise.FD_EVS] = t0
                                                                                                                            addr.near @t0, s_zb_cs
                                                                                                                            mem64[a1 + advise.FD_CS] = t0
                                                                                                                            a0 = ctx
                                                                                                                            invoke advise.push_finding_rec
                                                                                                                        end
                                                                                                                    end
                                                                                                                end
                                                                                                            end
                                                                                                        end
                                                                                                    end
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_zbr:    byte "zero-branch", 0
d_m_beq:    byte "b.eq", 0
d_m_bne:    byte "b.ne", 0
d_s_zb_m2:  byte "` replaces `cmp ", 0
d_s_zb_m3:  byte ", #0` + `", 0
d_s_zb_m4:  byte "` when NZCV is unused. It saves 1 instruction (4 bytes here).", 0
d_s_zb_act: byte "cmp reg, #0 + b.eq/b.ne (8 bytes)", 0
d_s_zb_can: byte "cbz/cbnz reg, target (4 bytes)", 0
d_s_zb_evs: byte "single entry through cmp; NZCV is proven dead on both taken and fallthrough paths; target fits 19-bit range", 0
s_zb_cs:  byte "local: -1 instruction, -4 bytes (8 -> 4)", 0

align 4
// check_branch_to_next(arg0=AdviseCtx*) — Both architectures
check_branch_to_next:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, st @ abi.s3, tgt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, s2s: u64, arch: u64, t_idx: u64, gap_i: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            addr.near @a0, d_r_b2n
            invoke advise.is_rule_hidden
            if r0 == 0 then
                stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                t0 = mem64[ctx + advise.AC_CFG]
                mem64[stack + frame.cfg] = t0
                t0 = mem64[ctx + advise.AC_SYM2STMT]
                mem64[stack + frame.s2s] = t0
                t0 = mem64[state + kyogre.ST_ARCH]
                mem64[stack + frame.arch] = t0
                idx = 0
                while idx <s stmt_len do
                    a0 = idx
                    invoke core.stmt_ptr
                    st = r0
                    t0 = mem64[st + kyogre.SN_KIND]
                    if t0 == kyogre.STMT_INSN then
                        t0 = mem64[st + kyogre.SN_BITS]
                        if t0 == 64 then
                            t0 = mem64[st + kyogre.SN_SUGAR]
                            if t0 == 0 then
                                t0 = mem64[st + kyogre.SN_SIZE_B]
                                if t0 ~= 0 then
                                    t0 = idx
                                    t1 = advise.CF_SIZE
                                    t0 *= t1
                                    t1 = mem64[stack + frame.cfg]
                                    t0 += t1
                                    t1 = mem64[t0 + advise.CF_META]
                                    t1 &= advise.CFM_UNCOND | advise.CFM_COND
                                    if t1 ~= 0 then
                                        tgt = mem64[t0 + advise.CF_BRTGT]
                                        if tgt ~= 0 then
                                            u0 = 1
                                            t0 = mem64[stack + frame.arch]
                                            if t0 == kyogre.ARCH_X86 then
                                                t0 = mem64[st + kyogre.SN_ARG1]
                                                t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                u0 = mem64[t0 + x86_enc.XI_REP]
                                                t1 |= u0
                                                u0 = mem64[t0 + x86_enc.XI_OSZ]
                                                t1 |= u0
                                                u0 = mem64[t0 + x86_enc.XI_ASZ]
                                                t1 |= u0
                                                if t1 ~= 0 then
                                                    u0 = 0
                                                else
                                                    t0 += x86_enc.XI_OPS
                                                    t1 = mem64[t0 + x86_enc.XO_BRHINT]
                                                    if t1 ~= 0 then
                                                        u0 = 0
                                                    else
                                                        u0 = 1
                                                    end
                                                end
                                            end
                                            if u0 ~= 0 then
                                                a0 = st
                                                a1 = tgt
                                                invoke advise.resolve_expr_to_label_sym
                                                if r0 >=s 0 then
                                                    t0 = mem64[stack + frame.s2s]
                                                    t0 = mem64[t0 + r0 * 8]
                                                    if t0 >s idx then
                                                        mem64[stack + frame.t_idx] = t0
                                                        t1 = idx
                                                        t1 += 1
                                                        mem64[stack + frame.gap_i] = t1
                                                        u0 = 1
                                                        while t1 <s t0 do
                                                            a0 = t1
                                                            invoke core.stmt_ptr
                                                            t0 = mem64[r0 + kyogre.SN_KIND]
                                                            if t0 ~= 0 then
                                                                if t0 ~= kyogre.STMT_ANCHOR then
                                                                    u0 = 0
                                                                    break
                                                                end
                                                            end
                                                            t1 = mem64[stack + frame.gap_i]
                                                            t1 += 1
                                                            mem64[stack + frame.gap_i] = t1
                                                            t0 = mem64[stack + frame.t_idx]
                                                        end
                                                        if u0 ~= 0 then
                                                            a0 = mem64[st + kyogre.SN_FILE]
                                                            a1 = mem64[st + kyogre.SN_LINE]
                                                            addr.near @a2, d_r_b2n
                                                            invoke advise.is_suppressed_at
                                                            if r0 == 0 then
                                                                invoke advise.sb_begin
                                                                mem64[stack + frame.sbp] = r0
                                                                a0 = '`'
                                                                invoke advise.sb_ch
                                                                t0 = mem64[st + kyogre.SN_ARG1]
                                                                a0 = mem64[t0]
                                                                invoke advise.sb_cstr
                                                                a0 = ' '
                                                                invoke advise.sb_ch
                                                                a0 = tgt
                                                                invoke advise.sb_target_expr
                                                                addr.near @a0, d_s_b2n_m2
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[st + kyogre.SN_SIZE_B]
                                                                invoke advise.sb_u64
                                                                addr.near @a0, s_b2n_m3
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[stack + frame.sbp]
                                                                invoke advise.sb_end
                                                                addr_stack @a1, frame.fd
                                                                addr.near @t0, d_r_b2n
                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                t0 = mem64[st + kyogre.SN_FILE]
                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                t0 = mem64[st + kyogre.SN_LINE]
                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                addr.near @t0, d_s_b2n_act
                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                addr.near @t0, d_s_b2n_can
                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                addr.near @t0, d_s_b2n_evs
                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                addr.near @t0, s_b2n_cs
                                                                mem64[a1 + advise.FD_CS] = t0
                                                                a0 = ctx
                                                                invoke advise.push_finding_rec
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    idx += 1
                end
            end
        end
        ret
    end
d_r_b2n:     byte "branch-to-next", 0
d_s_b2n_m2:  byte "` targets the immediately following instruction. Removing it saves 1 instruction (", 0
s_b2n_m3:  byte " bytes here).", 0
d_s_b2n_act: byte "branch to fallthrough label", 0
d_s_b2n_can: byte "(fall through directly, 0 bytes)", 0
d_s_b2n_evs: byte "resolved target lies at the exact fallthrough address with no intervening code or data", 0
s_b2n_cs:  byte "local: -1 instruction", 0

align 4
// check_redundant_move(arg0=AdviseCtx*) — Both architectures (excludes 32-bit zero-extending mov!)
check_redundant_move:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3, u1 @ abi.arg4
        let ctx @ abi.s0, stmt_len @ abi.s1, arch @ abi.s2, idx @ abi.s3, st @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ins: u64, rcls: u64, rnum: u64, rnm: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            addr.near @a0, d_r_rmov
            invoke advise.is_rule_hidden
            if r0 == 0 then
                stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                arch = mem64[state + kyogre.ST_ARCH]
                idx = 0
                while idx <s stmt_len do
                    a0 = idx
                    invoke core.stmt_ptr
                    st = r0
                    t0 = mem64[st + kyogre.SN_KIND]
                    if t0 == kyogre.STMT_INSN then
                        t0 = mem64[st + kyogre.SN_BITS]
                        if t0 == 64 then
                            t0 = mem64[st + kyogre.SN_ARG1]
                            if t0 ~= 0 then
                                mem64[stack + frame.ins] = t0
                                a0 = mem64[t0]
                                addr.near @a1, advise.m_mov
                                invoke sys.streq
                                if r0 ~= 0 then
                                    u1 = 0
                                    t0 = mem64[stack + frame.ins]
                                    if arch == kyogre.ARCH_AARCH64 then
                                        t1 = mem64[t0 + a64_enc.AI_NOPS]
                                        if t1 == 2 then
                                            t0 += a64_enc.AI_OPS
                                            t1 = t0
                                            t1 += a64_enc.AO_SIZE
                                            u0 = mem64[t0 + a64_enc.AO_KIND]
                                            if u0 == a64_enc.AOP_REG then
                                                u0 = mem64[t1 + a64_enc.AO_KIND]
                                                if u0 == a64_enc.AOP_REG then
                                                    a0 = mem64[t0 + a64_enc.AO_A]
                                                    a1 = mem64[t0 + a64_enc.AO_B]
                                                    u0 = mem64[t1 + a64_enc.AO_A]
                                                    if a0 == u0 then
                                                        u0 = mem64[t1 + a64_enc.AO_B]
                                                        if a1 == u0 then
                                                            mem64[stack + frame.rcls] = a0
                                                            mem64[stack + frame.rnum] = a1
                                                            if a0 == a64_enc.RCLS_SP then
                                                                u1 = 1
                                                            else
                                                                if a0 == a64_enc.RCLS_X then
                                                                    if a1 <=u 30 then
                                                                        u1 = 1
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    else
                                        // x86-64
                                        t1 = mem64[t0 + x86_enc.XI_NOPS]
                                        if t1 == 2 then
                                            t1 = mem64[t0 + x86_enc.XI_LOCK]
                                            u0 = mem64[t0 + x86_enc.XI_REP]
                                            t1 |= u0
                                            u0 = mem64[t0 + x86_enc.XI_OSZ]
                                            t1 |= u0
                                            u0 = mem64[t0 + x86_enc.XI_ASZ]
                                            t1 |= u0
                                            if t1 == 0 then
                                                t0 += x86_enc.XI_OPS
                                                t1 = t0
                                                t1 += x86_enc.XO_SIZE
                                                u0 = mem64[t0 + x86_enc.XO_KIND]
                                                if u0 == x86_enc.XOP_REG then
                                                    u0 = mem64[t1 + x86_enc.XO_KIND]
                                                    if u0 == x86_enc.XOP_REG then
                                                        a0 = mem64[t0 + x86_enc.XO_RCLS]
                                                        a1 = mem64[t0 + x86_enc.XO_RNUM]
                                                        u0 = mem64[t1 + x86_enc.XO_RCLS]
                                                        if a0 == u0 then
                                                            u0 = mem64[t1 + x86_enc.XO_RNUM]
                                                            if a1 == u0 then
                                                                mem64[stack + frame.rcls] = a0
                                                                mem64[stack + frame.rnum] = a1
                                                                // Exclude XR_GP32!
                                                                if a0 == x86_enc.XR_GP64 then
                                                                    u1 = 1
                                                                else
                                                                    if a0 == x86_enc.XR_GP16 then
                                                                        u1 = 1
                                                                    else
                                                                        if a0 == x86_enc.XR_GP8 then
                                                                            u1 = 1
                                                                        else
                                                                            if a0 == x86_enc.XR_GP8H then
                                                                                u1 = 1
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    if u1 ~= 0 then
                                        a0 = mem64[st + kyogre.SN_FILE]
                                        a1 = mem64[st + kyogre.SN_LINE]
                                        addr.near @a2, d_r_rmov
                                        invoke advise.is_suppressed_at
                                        if r0 == 0 then
                                            invoke advise.sb_begin
                                            mem64[stack + frame.sbp] = r0
                                            addr.near @a0, s_rm_m1
                                            invoke advise.sb_cstr
                                            if arch == kyogre.ARCH_AARCH64 then
                                                a0 = mem64[stack + frame.rcls]
                                                a1 = mem64[stack + frame.rnum]
                                                invoke advise.sb_a64_reg
                                                addr.near @a0, advise.s_cma
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.rcls]
                                                a1 = mem64[stack + frame.rnum]
                                                invoke advise.sb_a64_reg
                                            else
                                                a0 = mem64[stack + frame.rcls]
                                                a1 = mem64[stack + frame.rnum]
                                                invoke advise.x64_reg_name
                                                mem64[stack + frame.rnm] = r0
                                                a0 := r0
                                                invoke advise.sb_cstr
                                                addr.near @a0, advise.s_cma
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.rnm]
                                                invoke advise.sb_cstr
                                            end
                                            addr.near @a0, d_s_rm_m2
                                            invoke advise.sb_cstr
                                            a0 = mem64[st + kyogre.SN_SIZE_B]
                                            invoke advise.sb_u64
                                            addr.near @a0, s_b2n_m3
                                            invoke advise.sb_cstr
                                            a0 = mem64[stack + frame.sbp]
                                            invoke advise.sb_end
                                            addr_stack @a1, frame.fd
                                            addr.near @t0, d_r_rmov
                                            mem64[a1 + advise.FD_RULE] = t0
                                            t0 = mem64[st + kyogre.SN_FILE]
                                            mem64[a1 + advise.FD_FILE] = t0
                                            t0 = mem64[st + kyogre.SN_LINE]
                                            mem64[a1 + advise.FD_LINE] = t0
                                            mem64[a1 + advise.FD_MSG] = r0
                                            addr.near @t0, d_s_rm_act
                                            mem64[a1 + advise.FD_ACT] = t0
                                            addr.near @t0, d_s_rm_can
                                            mem64[a1 + advise.FD_CAN] = t0
                                            addr.near @t0, d_s_rm_evs
                                            mem64[a1 + advise.FD_EVS] = t0
                                            addr.near @t0, s_b2n_cs
                                            mem64[a1 + advise.FD_CS] = t0
                                            a0 = ctx
                                            invoke advise.push_finding_rec
                                        end
                                    end
                                end
                            end
                        end
                    end
                    idx += 1
                end
            end
        end
        ret
    end
d_r_rmov:   byte "redundant-move", 0
s_rm_m1:  byte "`mov ", 0
d_s_rm_m2:  byte "` copies a register to itself. Removing it saves 1 instruction (", 0
d_s_rm_act: byte "mov r, r", 0
d_s_rm_can: byte "(remove self-copy, 0 bytes)", 0
d_s_rm_evs: byte "full-width self-move leaves all architectural registers and flags unchanged", 0

align 4
// check_multiply_add(arg0=AdviseCtx*) — AArch64: mul tmp, a, b + add dst, acc, tmp -> madd
check_multiply_add:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3, u1 @ abi.arg4
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, ms @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ains: u64, mins: u64, dcls: u64, dnum: u64, r_a1: u64, r_a2: u64, acc: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem64[ctx + advise.AC_CFG_CONV]
                if t0 ~= 0 then
                    addr.near @a0, d_r_madd
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        cfg = mem64[ctx + advise.AC_CFG]
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            t0 = mem64[r0 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[r0 + kyogre.SN_SUGAR]
                                if t0 == 0 then
                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                    if t0 ~= 0 then
                                        mem64[stack + frame.ains] = t0
                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                        addr.near @a1, advise.m_add
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = mem64[stack + frame.ains]
                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                            if t1 == 3 then
                                                t0 += a64_enc.AI_OPS
                                                u0 = 0
                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                if t1 == a64_enc.AOP_REG then
                                                    t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                    if t1 == a64_enc.AOP_REG then
                                                        t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                        if t1 == a64_enc.AOP_REG then
                                                            a0 = mem64[t0 + a64_enc.AO_A]
                                                            a1 = mem64[t0 + a64_enc.AO_B]
                                                            if a0 == a64_enc.RCLS_X then
                                                                u1 = 1
                                                            else
                                                                if a0 == a64_enc.RCLS_W then
                                                                    u1 = 1
                                                                else
                                                                    u1 = 0
                                                                end
                                                            end
                                                            if u1 ~= 0 then
                                                                if a1 <=u 30 then
                                                                    t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                    if t1 == a0 then
                                                                        t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_A]
                                                                        if t1 == a0 then
                                                                            mem64[stack + frame.dcls] = a0
                                                                            mem64[stack + frame.dnum] = a1
                                                                            t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                            u1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
                                                                            if t1 <=u 30 then
                                                                                if u1 <=u 30 then
                                                                                    mem64[stack + frame.r_a1] = t1
                                                                                    mem64[stack + frame.r_a2] = u1
                                                                                    u0 = 1
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                                if u0 ~= 0 then
                                                    a0 = ctx
                                                    a1 = idx
                                                    invoke advise.find_single_entry_prev_insn
                                                    if r0 >=s 0 then
                                                        a0 := r0
                                                        invoke core.stmt_ptr
                                                        ms = r0
                                                        t0 = mem64[ms + kyogre.SN_SUGAR]
                                                        if t0 == 0 then
                                                            t0 = mem64[ms + kyogre.SN_ARG1]
                                                            if t0 ~= 0 then
                                                                mem64[stack + frame.mins] = t0
                                                                a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                addr.near @a1, advise.m_mul
                                                                invoke sys.streq
                                                                if r0 ~= 0 then
                                                                    t0 = mem64[stack + frame.mins]
                                                                    t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                    if t1 == 3 then
                                                                        t0 += a64_enc.AI_OPS
                                                                        u0 = 0
                                                                        t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                        if t1 == a64_enc.AOP_REG then
                                                                            t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                            if t1 == a64_enc.AOP_REG then
                                                                                t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                                                if t1 == a64_enc.AOP_REG then
                                                                                    a0 = mem64[stack + frame.dcls]
                                                                                    t1 = mem64[t0 + a64_enc.AO_A]
                                                                                    if t1 == a0 then
                                                                                        t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                                        if t1 == a0 then
                                                                                            t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_A]
                                                                                            if t1 == a0 then
                                                                                                t1 = mem64[t0 + a64_enc.AO_B]
                                                                                                if t1 <=u 30 then
                                                                                                    a0 = mem64[stack + frame.r_a1]
                                                                                                    a1 = mem64[stack + frame.r_a2]
                                                                                                    if a0 == t1 then
                                                                                                        if a1 ~= t1 then
                                                                                                            mem64[stack + frame.acc] = a1
                                                                                                            u0 = 1
                                                                                                        end
                                                                                                    else
                                                                                                        if a1 == t1 then
                                                                                                            mem64[stack + frame.acc] = a0
                                                                                                            u0 = 1
                                                                                                        end
                                                                                                    end
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                        if u0 ~= 0 then
                                                                            // t1 still holds tmp reg num; check tmp == dst or tmp dead after add
                                                                            u1 = mem64[stack + frame.dnum]
                                                                            if t1 ~= u1 then
                                                                                a0 = a64_enc.RCLS_X
                                                                                a1 = t1
                                                                                invoke advise.a64_reg_bit
                                                                                t0 = idx
                                                                                t1 = advise.CF_SIZE
                                                                                t0 *= t1
                                                                                t0 += cfg
                                                                                t0 = mem64[t0 + advise.CF_LIVE_R]
                                                                                t0 >>= 32
                                                                                t0 &= r0
                                                                                if t0 ~= 0 then
                                                                                    u0 = 0
                                                                                end
                                                                            end
                                                                        end
                                                                        if u0 ~= 0 then
                                                                            a0 = mem64[ms + kyogre.SN_FILE]
                                                                            a1 = mem64[ms + kyogre.SN_LINE]
                                                                            addr.near @a2, d_r_madd
                                                                            invoke advise.is_suppressed_at
                                                                            if r0 == 0 then
                                                                                invoke advise.sb_begin
                                                                                mem64[stack + frame.sbp] = r0
                                                                                addr.near @a0, d_s_ma_m1
                                                                                invoke advise.sb_cstr
                                                                                a0 = mem64[stack + frame.dcls]
                                                                                a1 = mem64[stack + frame.dnum]
                                                                                invoke advise.sb_a64_reg
                                                                                addr.near @a0, advise.s_cma
                                                                                invoke advise.sb_cstr
                                                                                t0 = mem64[stack + frame.mins]
                                                                                t0 += a64_enc.AI_OPS
                                                                                a0 = mem64[stack + frame.dcls]
                                                                                a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                invoke advise.sb_a64_reg
                                                                                addr.near @a0, advise.s_cma
                                                                                invoke advise.sb_cstr
                                                                                t0 = mem64[stack + frame.mins]
                                                                                t0 += a64_enc.AI_OPS
                                                                                a0 = mem64[stack + frame.dcls]
                                                                                a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
                                                                                invoke advise.sb_a64_reg
                                                                                addr.near @a0, advise.s_cma
                                                                                invoke advise.sb_cstr
                                                                                a0 = mem64[stack + frame.dcls]
                                                                                a1 = mem64[stack + frame.acc]
                                                                                invoke advise.sb_a64_reg
                                                                                addr.near @a0, d_s_ma_m2
                                                                                invoke advise.sb_cstr
                                                                                a0 = mem64[stack + frame.sbp]
                                                                                invoke advise.sb_end
                                                                                addr_stack @a1, frame.fd
                                                                                addr.near @t0, d_r_madd
                                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                                t0 = mem64[ms + kyogre.SN_FILE]
                                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                                t0 = mem64[ms + kyogre.SN_LINE]
                                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                                addr.near @t0, d_s_ma_act
                                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                                addr.near @t0, d_s_ma_can
                                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                                addr.near @t0, d_s_ma_evs
                                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                                addr.near @t0, s_zb_cs
                                                                                mem64[a1 + advise.FD_CS] = t0
                                                                                a0 = ctx
                                                                                invoke advise.push_finding_rec
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_madd:   byte "multiply-add", 0
d_s_ma_m1:  byte "`madd ", 0
d_s_ma_m2:  byte "` computes the same result and preserves NZCV. It saves 1 instruction (4 bytes here).", 0
d_s_ma_act: byte "mul + add (8 bytes)", 0
d_s_ma_can: byte "madd dst, a, b, acc (4 bytes)", 0
d_s_ma_evs: byte "single entry through mul; intermediate is overwritten or dead after add; madd preserves NZCV", 0

align 4
// check_x86_proven_rules(arg0=AdviseCtx*) — x86-64: smaller-immediate, zero-idiom, test-immediate-zero
check_x86_proven_rules:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, st @ abi.s3, ops @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, conv: u64, ins: u64, rcls: u64, rnum: u64, val: u64, saved: u64, rnm: u64, sbp: u64, emitted: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_X86 then
                stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                t0 = mem64[ctx + advise.AC_CFG]
                mem64[stack + frame.cfg] = t0
                t0 = mem64[ctx + advise.AC_CFG_CONV]
                mem64[stack + frame.conv] = t0
                idx = 0
                while idx <s stmt_len do
                    a0 = idx
                    invoke core.stmt_ptr
                    st = r0
                    t0 = mem64[st + kyogre.SN_KIND]
                    if t0 == kyogre.STMT_INSN then
                        t0 = mem64[st + kyogre.SN_BITS]
                        if t0 == 64 then
                            t0 = mem64[st + kyogre.SN_SUGAR]
                            if t0 == 0 then
                                t0 = mem64[st + kyogre.SN_ARG1]
                                if t0 ~= 0 then
                                    mem64[stack + frame.ins] = t0
                                    t1 = mem64[t0 + x86_enc.XI_NOPS]
                                    if t1 == 2 then
                                        t1 = mem64[t0 + x86_enc.XI_LOCK]
                                        u0 = mem64[t0 + x86_enc.XI_REP]
                                        t1 |= u0
                                        u0 = mem64[t0 + x86_enc.XI_OSZ]
                                        t1 |= u0
                                        u0 = mem64[t0 + x86_enc.XI_ASZ]
                                        t1 |= u0
                                        if t1 == 0 then
                                            ops = t0
                                            ops += x86_enc.XI_OPS
                                            t1 = mem64[ops + x86_enc.XO_KIND]
                                            if t1 == x86_enc.XOP_REG then
                                                t1 = mem64[ops + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                if t1 == x86_enc.XOP_IMM then
                                                    t1 = mem64[ops + x86_enc.XO_SIZE + x86_enc.XO_SZHINT]
                                                    if t1 == 0 then
                                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                        addr.near @a1, advise.m_mov
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            // ---- mov r64/r32, imm -> zero-idiom or smaller-immediate ----
                                                            t0 = mem64[ops + x86_enc.XO_RCLS]
                                                            t1 = mem64[ops + x86_enc.XO_RNUM]
                                                            if t1 ~= 4 then
                                                                u0 = 0
                                                                if t0 == x86_enc.XR_GP64 then
                                                                    u0 = 1
                                                                else
                                                                    if t0 == x86_enc.XR_GP32 then
                                                                        u0 = 1
                                                                    end
                                                                end
                                                                if u0 ~= 0 then
                                                                    mem64[stack + frame.rcls] = t0
                                                                    mem64[stack + frame.rnum] = t1
                                                                    a0 = st
                                                                    a1 = mem64[ops + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                                    invoke advise.eval_pure_u32
                                                                    if r1 ~= 0 then
                                                                        mem64[stack + frame.val] = r0
                                                                        t0 = 0
                                                                        mem64[stack + frame.emitted] = t0
                                                                        // 1. zero-idiom if val == 0 and flags dead
                                                                        if r0 == 0 then
                                                                            t0 = mem64[stack + frame.conv]
                                                                            if t0 ~= 0 then
                                                                                t0 = idx
                                                                                t1 = advise.CF_SIZE
                                                                                t0 *= t1
                                                                                t1 = mem64[stack + frame.cfg]
                                                                                t0 += t1
                                                                                t0 = mem64[t0 + advise.CF_LIVE_F]
                                                                                t0 >>= 32
                                                                                t0 &= advise.XF_ALL
                                                                                if t0 == 0 then
                                                                                    addr.near @a0, d_r_zidiom
                                                                                    invoke advise.is_rule_hidden
                                                                                    if r0 == 0 then
                                                                                        a0 = mem64[st + kyogre.SN_FILE]
                                                                                        a1 = mem64[st + kyogre.SN_LINE]
                                                                                        addr.near @a2, d_r_zidiom
                                                                                        invoke advise.is_suppressed_at
                                                                                        if r0 == 0 then
                                                                                            t0 = mem64[stack + frame.rnum]
                                                                                            if t0 <s 8 then
                                                                                                t0 = 2
                                                                                            else
                                                                                                t0 = 3
                                                                                            end
                                                                                            t1 = mem64[st + kyogre.SN_SIZE_B]
                                                                                            if t0 <s t1 then
                                                                                                t1 -= t0
                                                                                                mem64[stack + frame.saved] = t1
                                                                                                invoke advise.sb_begin
                                                                                                mem64[stack + frame.sbp] = r0
                                                                                                addr.near @a0, d_s_zi_m1
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.rnum]
                                                                                                invoke advise.x64_reg32_name
                                                                                                mem64[stack + frame.rnm] = r0
                                                                                                a0 := r0
                                                                                                invoke advise.sb_cstr
                                                                                                addr.near @a0, advise.s_cma
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.rnm]
                                                                                                invoke advise.sb_cstr
                                                                                                addr.near @a0, d_s_zi_m2
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.saved]
                                                                                                invoke advise.sb_u64
                                                                                                addr.near @a0, d_s_bh
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.sbp]
                                                                                                invoke advise.sb_end
                                                                                                addr_stack @a1, frame.fd
                                                                                                addr.near @t0, d_r_zidiom
                                                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                                                t0 = mem64[st + kyogre.SN_FILE]
                                                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                                                t0 = mem64[st + kyogre.SN_LINE]
                                                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                                                addr.near @t0, d_s_zi_act
                                                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                                                addr.near @t0, d_s_zi_can
                                                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                                                addr.near @t0, d_s_zi_evs
                                                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                                                addr.near @t0, d_s_zi_cs
                                                                                                mem64[a1 + advise.FD_CS] = t0
                                                                                                a0 = ctx
                                                                                                invoke advise.push_finding_rec
                                                                                                t0 = 1
                                                                                                mem64[stack + frame.emitted] = t0
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                        // 2. smaller-immediate if rcls == GP64
                                                                        t0 = mem64[stack + frame.emitted]
                                                                        if t0 == 0 then
                                                                            t0 = mem64[stack + frame.rcls]
                                                                            if t0 == x86_enc.XR_GP64 then
                                                                                t0 = mem64[stack + frame.rnum]
                                                                                if t0 <s 8 then
                                                                                    t0 = 5
                                                                                else
                                                                                    t0 = 6
                                                                                end
                                                                                t1 = mem64[st + kyogre.SN_SIZE_B]
                                                                                if t0 <s t1 then
                                                                                    t1 -= t0
                                                                                    mem64[stack + frame.saved] = t1
                                                                                    addr.near @a0, d_r_simm
                                                                                    invoke advise.is_rule_hidden
                                                                                    if r0 == 0 then
                                                                                        a0 = mem64[st + kyogre.SN_FILE]
                                                                                        a1 = mem64[st + kyogre.SN_LINE]
                                                                                        addr.near @a2, d_r_simm
                                                                                        invoke advise.is_suppressed_at
                                                                                        if r0 == 0 then
                                                                                            invoke advise.sb_begin
                                                                                            mem64[stack + frame.sbp] = r0
                                                                                            addr.near @a0, s_rm_m1
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.rnum]
                                                                                            invoke advise.x64_reg32_name
                                                                                            a0 := r0
                                                                                            invoke advise.sb_cstr
                                                                                            addr.near @a0, advise.s_cma
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.val]
                                                                                            invoke advise.sb_u64
                                                                                            addr.near @a0, d_s_si_m2
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.saved]
                                                                                            invoke advise.sb_u64
                                                                                            addr.near @a0, d_s_bh
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.sbp]
                                                                                            invoke advise.sb_end
                                                                                            addr_stack @a1, frame.fd
                                                                                            addr.near @t0, d_r_simm
                                                                                            mem64[a1 + advise.FD_RULE] = t0
                                                                                            t0 = mem64[st + kyogre.SN_FILE]
                                                                                            mem64[a1 + advise.FD_FILE] = t0
                                                                                            t0 = mem64[st + kyogre.SN_LINE]
                                                                                            mem64[a1 + advise.FD_LINE] = t0
                                                                                            mem64[a1 + advise.FD_MSG] = r0
                                                                                            addr.near @t0, d_s_si_act
                                                                                            mem64[a1 + advise.FD_ACT] = t0
                                                                                            addr.near @t0, d_s_si_can
                                                                                            mem64[a1 + advise.FD_CAN] = t0
                                                                                            addr.near @t0, d_s_si_evs
                                                                                            mem64[a1 + advise.FD_EVS] = t0
                                                                                            addr.near @t0, d_s_si_cs
                                                                                            mem64[a1 + advise.FD_CS] = t0
                                                                                            a0 = ctx
                                                                                            invoke advise.push_finding_rec
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        else
                                                            // ---- cmp r, 0 -> test r, r when AF dead ----
                                                            t0 = mem64[stack + frame.ins]
                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                            addr.near @a1, advise.m_cmp
                                                            invoke sys.streq
                                                            if r0 ~= 0 then
                                                                t0 = mem64[stack + frame.conv]
                                                                if t0 ~= 0 then
                                                                    t0 = mem64[ops + x86_enc.XO_RCLS]
                                                                    t1 = mem64[ops + x86_enc.XO_RNUM]
                                                                    u0 = 0
                                                                    if t0 == x86_enc.XR_GP64 then
                                                                        u0 = 1
                                                                    else
                                                                        if t0 == x86_enc.XR_GP32 then
                                                                            u0 = 1
                                                                        else
                                                                            if t0 == x86_enc.XR_GP16 then
                                                                                u0 = 1
                                                                            else
                                                                                if t0 == x86_enc.XR_GP8 then
                                                                                    if t1 ~= 0 then
                                                                                        u0 = 1
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                    if u0 ~= 0 then
                                                                        mem64[stack + frame.rcls] = t0
                                                                        mem64[stack + frame.rnum] = t1
                                                                        a0 = st
                                                                        a1 = mem64[ops + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                                        invoke advise.eval_pure_i64
                                                                        if r1 ~= 0 then
                                                                            if r0 == 0 then
                                                                                t0 = idx
                                                                                t1 = advise.CF_SIZE
                                                                                t0 *= t1
                                                                                t1 = mem64[stack + frame.cfg]
                                                                                t0 += t1
                                                                                t0 = mem64[t0 + advise.CF_LIVE_F]
                                                                                t0 >>= 32
                                                                                t0 &= advise.XF_AF
                                                                                if t0 == 0 then
                                                                                    addr.near @a0, d_r_tiz
                                                                                    invoke advise.is_rule_hidden
                                                                                    if r0 == 0 then
                                                                                        a0 = mem64[st + kyogre.SN_FILE]
                                                                                        a1 = mem64[st + kyogre.SN_LINE]
                                                                                        addr.near @a2, d_r_tiz
                                                                                        invoke advise.is_suppressed_at
                                                                                        if r0 == 0 then
                                                                                            invoke advise.sb_begin
                                                                                            mem64[stack + frame.sbp] = r0
                                                                                            addr.near @a0, d_s_ti_m1
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.rcls]
                                                                                            a1 = mem64[stack + frame.rnum]
                                                                                            invoke advise.x64_reg_name
                                                                                            mem64[stack + frame.rnm] = r0
                                                                                            a0 := r0
                                                                                            invoke advise.sb_cstr
                                                                                            addr.near @a0, advise.s_cma
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.rnm]
                                                                                            invoke advise.sb_cstr
                                                                                            addr.near @a0, d_s_ti_m2
                                                                                            invoke advise.sb_cstr
                                                                                            a0 = mem64[stack + frame.sbp]
                                                                                            invoke advise.sb_end
                                                                                            addr_stack @a1, frame.fd
                                                                                            addr.near @t0, d_r_tiz
                                                                                            mem64[a1 + advise.FD_RULE] = t0
                                                                                            t0 = mem64[st + kyogre.SN_FILE]
                                                                                            mem64[a1 + advise.FD_FILE] = t0
                                                                                            t0 = mem64[st + kyogre.SN_LINE]
                                                                                            mem64[a1 + advise.FD_LINE] = t0
                                                                                            mem64[a1 + advise.FD_MSG] = r0
                                                                                            addr.near @t0, d_s_ti_act
                                                                                            mem64[a1 + advise.FD_ACT] = t0
                                                                                            addr.near @t0, d_s_ti_can
                                                                                            mem64[a1 + advise.FD_CAN] = t0
                                                                                            addr.near @t0, d_s_ti_evs
                                                                                            mem64[a1 + advise.FD_EVS] = t0
                                                                                            addr.near @t0, d_s_ti_cs
                                                                                            mem64[a1 + advise.FD_CS] = t0
                                                                                            a0 = ctx
                                                                                            invoke advise.push_finding_rec
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    idx += 1
                end
            end
        end
        ret
    end
d_r_zidiom: byte "zero-idiom", 0
d_r_simm:   byte "smaller-immediate", 0
d_r_tiz:    byte "test-immediate-zero", 0
d_s_zi_m1:  byte "`xor ", 0
d_s_bh:     byte " bytes here.", 0
d_s_zi_m2:  byte "` zeroes the full 64-bit register and RFLAGS are dead here. It saves ", 0
d_s_zi_act: byte "mov r, 0", 0
d_s_zi_can: byte "xor r32, r32", 0
d_s_zi_evs: byte "32-bit xor zeroes full 64-bit register; all modified RFLAGS are proven dead", 0
d_s_zi_cs:  byte "local: shorter encoding", 0
d_s_si_m2:  byte "` zero-extends to 64-bit and preserves flags. It saves ", 0
d_s_si_act: byte "mov r64, imm32", 0
d_s_si_can: byte "mov r32, imm32", 0
d_s_si_evs: byte "32-bit write zero-extends to 64-bit and leaves RFLAGS unchanged", 0
d_s_si_cs:  byte "local: shorter encoding", 0
d_s_ti_m1:  byte "`test ", 0
d_s_ti_m2:  byte "` sets identical ZF/SF/PF/CF/OF to `cmp r, 0` (AF is dead). It saves 1 byte here.", 0
d_s_ti_act: byte "cmp r, 0", 0
d_s_ti_can: byte "test r, r", 0
d_s_ti_evs: byte "test agrees with cmp 0 on ZF/SF/PF/CF/OF; AF is proven dead on exit", 0
d_s_ti_cs:  byte "local: -1 byte", 0

// ============================================================================
// Batch 1 Rules: repeat-zero-test, flag-source, address-arithmetic,
//                constant-materialization, direct-match-dispatch
// ============================================================================

align 4
// next_insn_idx(arg0=start_idx) -> ret0=idx or -1
next_insn_idx:
    do portable
        let a0 @ abi.arg0, r0 @ abi.ret0, k @ abi.arg1
        let idx @ abi.s0, slen @ abi.s1, res @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            idx = a0
            slen = mem64[state + kyogre.ST_STMT_LEN]
            res = -1
            while idx <s slen do
                a0 = idx
                invoke core.stmt_ptr
                k = mem64[r0 + kyogre.SN_KIND]
                if k == kyogre.STMT_INSN then
                    res = idx
                    break
                end
                if k ~= 0 then
                    if k ~= kyogre.STMT_ANCHOR then
                        break
                    end
                end
                idx += 1
            end
            r0 = res
        end
        ret
    end

// a64_can_single_mov_imm(arg0=val, arg1=is_64) -> ret0=1 if fits movz/movn/bitmask else 0
a64_can_single_mov_imm:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let inv @ abi.arg2, mask @ abi.arg3, tmp @ abi.t0, lanes @ abi.t1
        let val @ abi.s0, nbits @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            if a1 ~= 0 then
                val = a0
                nbits = 64
                lanes = 4
            else
                val:32 = a0:32
                nbits = 32
                lanes = 2
            end
            inv = val
            inv = ~inv
            if nbits == 32 then
                inv:32 = inv:32
            end
            mask = 0xffff
            r0 = 0
            while lanes ~= 0 do
                tmp = mask
                tmp = ~tmp
                tmp &= val
                if tmp == 0 then
                    r0 = 1
                    break
                end
                tmp = mask
                tmp = ~tmp
                tmp &= inv
                if tmp == 0 then
                    r0 = 1
                    break
                end
                mask <<= 16
                lanes -= 1
            end
            if r0 == 0 then
                a0 = val
                a1 = nbits
                invoke a64_enc.encode_bitmask
            end
        end
        ret
    end

// check_repeat_zero_test(arg0=AdviseCtx*) — x86-64 proven
// Matches: sub r64, ... ; (sugar) test r64, r64 ; (sugar) jnz <backward> with CF|OF|AF dead
align 4
check_repeat_zero_test:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, ts @ abi.s3, bs @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, reg: u64, tins: u64, pins: u64, rnm: u64, sbp: u64, ok: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_X86 then
                t0 = mem64[ctx + advise.AC_CFG_CONV]
                if t0 ~= 0 then
                    addr.near @a0, d_r_rzt
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        t0 = mem64[ctx + advise.AC_CFG]
                        mem64[stack + frame.cfg] = t0
                        idx = 0
                        t0 = 1
                        while t0 <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            ts = r0
                            a0 = idx
                            a0 += 1
                            invoke core.stmt_ptr
                            bs = r0
                            u0 = 0
                            t0 = mem64[ts + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[bs + kyogre.SN_KIND]
                                if t0 == kyogre.STMT_INSN then
                                    t0 = mem64[ts + kyogre.SN_BITS]
                                    if t0 == 64 then
                                        t0 = mem64[ts + kyogre.SN_SUGAR]
                                        if t0 == 2 then
                                            t0 = mem64[bs + kyogre.SN_SUGAR]
                                            if t0 == 2 then
                                                // bs must have in_branches == 0, cond, backward, CF|OF|AF dead
                                                t0 = idx
                                                t0 += 1
                                                t1 = advise.CF_SIZE
                                                t0 *= t1
                                                t1 = mem64[stack + frame.cfg]
                                                t0 += t1
                                                t1 = mem64[t0 + advise.CF_INBR]
                                                if t1 == 0 then
                                                    t1 = mem64[t0 + advise.CF_META]
                                                    t1 &= advise.CFM_COND
                                                    if t1 ~= 0 then
                                                        t1 = mem64[t0 + advise.CF_SUCC1]
                                                        if t1 >=s 0 then
                                                            if t1 <s idx then
                                                                t1 = mem64[t0 + advise.CF_LIVE_F]
                                                                t1 >>= 32
                                                                t0 = advise.XF_CF | advise.XF_OF | advise.XF_AF
                                                                t1 &= t0
                                                                if t1 == 0 then
                                                                    u0 = 1
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            if u0 ~= 0 then
                                // ts must be `test r64, r64`
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                t0 = mem64[ts + kyogre.SN_ARG1]
                                if t0 ~= 0 then
                                    mem64[stack + frame.tins] = t0
                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                    addr.near @a1, advise.xm_test
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = mem64[stack + frame.tins]
                                        t1 = mem64[t0 + x86_enc.XI_NOPS]
                                        if t1 == 2 then
                                            t0 += x86_enc.XI_OPS
                                            t1 = mem64[t0 + x86_enc.XO_KIND]
                                            if t1 == x86_enc.XOP_REG then
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                if t1 == x86_enc.XR_GP64 then
                                                    t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                    mem64[stack + frame.reg] = t1
                                                    t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                    if t1 == x86_enc.XOP_REG then
                                                        t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
                                                        if t1 == x86_enc.XR_GP64 then
                                                            t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
                                                            t0 = mem64[stack + frame.reg]
                                                            if t1 == t0 then
                                                                // bs mnemonic must be jnz or jne
                                                                t0 = mem64[bs + kyogre.SN_ARG1]
                                                                if t0 ~= 0 then
                                                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                    addr.near @a1, d_xm_jnz
                                                                    invoke sys.streq
                                                                    if r0 == 0 then
                                                                        t0 = mem64[bs + kyogre.SN_ARG1]
                                                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                        addr.near @a1, d_xm_jne
                                                                        invoke sys.streq
                                                                    end
                                                                    if r0 ~= 0 then
                                                                        t0 = 1
                                                                        mem64[stack + frame.ok] = t0
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            else
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                            end
                            t0 = mem64[stack + frame.ok]
                            if t0 ~= 0 then
                                a0 = ctx
                                a1 = idx
                                invoke advise.find_single_entry_prev_insn
                                if r0 >=s 0 then
                                    a0 := r0
                                    invoke core.stmt_ptr
                                    t0 = mem64[r0 + kyogre.SN_BITS]
                                    if t0 == 64 then
                                        t0 = mem64[r0 + kyogre.SN_ARG1]
                                        if t0 ~= 0 then
                                            mem64[stack + frame.pins] = t0
                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                            addr.near @a1, advise.m_sub
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                t0 = mem64[stack + frame.pins]
                                                t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                if t1 == 2 then
                                                    t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                    u0 = mem64[t0 + x86_enc.XI_REP]
                                                    t1 |= u0
                                                    u0 = mem64[t0 + x86_enc.XI_OSZ]
                                                    t1 |= u0
                                                    u0 = mem64[t0 + x86_enc.XI_ASZ]
                                                    t1 |= u0
                                                    if t1 == 0 then
                                                        t0 += x86_enc.XI_OPS
                                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                                        if t1 == x86_enc.XOP_REG then
                                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                            if t1 == x86_enc.XR_GP64 then
                                                                t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                t0 = mem64[stack + frame.reg]
                                                                if t1 == t0 then
                                                                    a0 = mem64[bs + kyogre.SN_FILE]
                                                                    a1 = mem64[bs + kyogre.SN_LINE]
                                                                    addr.near @a2, d_r_rzt
                                                                    invoke advise.is_suppressed_at
                                                                    if r0 == 0 then
                                                                        a0 = mem64[stack + frame.reg]
                                                                        invoke advise.x64_reg64_name
                                                                        mem64[stack + frame.rnm] = r0
                                                                        t0 = mem64[bs + kyogre.SN_ARG3]
                                                                        if t0 ~= 0 then
                                                                            t1 = mem64[stack + frame.reg]
                                                                            t0 = mem64[t0 + t1 * 8]
                                                                            if t0 ~= 0 then
                                                                                mem64[stack + frame.rnm] = t0
                                                                            end
                                                                        end
                                                                        invoke advise.sb_begin
                                                                        mem64[stack + frame.sbp] = r0
                                                                        addr.near @a0, d_s_rzt_m1
                                                                        invoke advise.sb_cstr
                                                                        a0 = mem64[stack + frame.rnm]
                                                                        invoke advise.sb_cstr
                                                                        addr.near @a0, d_s_rzt_m2
                                                                        invoke advise.sb_cstr
                                                                        a0 = mem64[ts + kyogre.SN_SIZE_B]
                                                                        invoke advise.sb_u64
                                                                        addr.near @a0, d_s_rzt_m3
                                                                        invoke advise.sb_cstr
                                                                        a0 = mem64[stack + frame.sbp]
                                                                        invoke advise.sb_end
                                                                        addr_stack @a1, frame.fd
                                                                        addr.near @t0, d_r_rzt
                                                                        mem64[a1 + advise.FD_RULE] = t0
                                                                        t0 = mem64[bs + kyogre.SN_FILE]
                                                                        mem64[a1 + advise.FD_FILE] = t0
                                                                        t0 = mem64[bs + kyogre.SN_LINE]
                                                                        mem64[a1 + advise.FD_LINE] = t0
                                                                        mem64[a1 + advise.FD_MSG] = r0
                                                                        addr.near @t0, d_s_rzt_act
                                                                        mem64[a1 + advise.FD_ACT] = t0
                                                                        addr.near @t0, d_s_rzt_can
                                                                        mem64[a1 + advise.FD_CAN] = t0
                                                                        addr.near @t0, d_s_rzt_evs
                                                                        mem64[a1 + advise.FD_EVS] = t0
                                                                        addr.near @t0, d_s_rzt_cs
                                                                        mem64[a1 + advise.FD_CS] = t0
                                                                        a0 = ctx
                                                                        invoke advise.push_finding_rec
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                            t0 = idx
                            t0 += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_rzt:     byte "repeat-zero-test", 0
d_xm_jnz:    byte "jnz", 0
d_xm_jne:    byte "jne", 0
d_s_rzt_m1:  byte "The decrement already sets ZF from `", 0
d_s_rzt_m2:  byte "`. `until flags.z` saves one test (", 0
d_s_rzt_m3:  byte " bytes here).", 0
d_s_rzt_act: byte "test reg, reg + jnz", 0
d_s_rzt_can: byte "until flags.z -> jnz", 0
d_s_rzt_evs: byte "single entry from 64-bit `sub` sets ZF identically to `test`; differing CF/OF/AF are proven dead", 0
d_s_rzt_cs:  byte "local: -1 instruction, -3 bytes", 0

// check_flag_source(arg0=AdviseCtx*) — AArch64 --intent
// Matches: plain `sub xN, ...` immediately before sugar `b.ne <backward>` (`until flags.z`)
align 4
check_flag_source:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, bs @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pins: u64, rnum: u64, anm: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                t0 &= kyogre.ADVF_INTENT
                if t0 ~= 0 then
                    addr.near @a0, d_r_flgs
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        cfg = mem64[ctx + advise.AC_CFG]
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            bs = r0
                            t0 = mem64[bs + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[bs + kyogre.SN_SUGAR]
                                if t0 == 2 then
                                    t0 = mem64[bs + kyogre.SN_ARG1]
                                    if t0 ~= 0 then
                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                        addr.near @a1, d_m_bne
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = idx
                                            t1 = advise.CF_SIZE
                                            t0 *= t1
                                            t0 += cfg
                                            t0 = mem64[t0 + advise.CF_SUCC1]
                                            if t0 >=s 0 then
                                                if t0 <s idx then
                                                    a0 = ctx
                                                    a1 = idx
                                                    invoke advise.find_single_entry_prev_insn
                                                    if r0 >=s 0 then
                                                        a0 := r0
                                                        invoke core.stmt_ptr
                                                        t0 = mem64[r0 + kyogre.SN_ARG1]
                                                        if t0 ~= 0 then
                                                            mem64[stack + frame.pins] = t0
                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                            addr.near @a1, advise.m_sub
                                                            invoke sys.streq
                                                            if r0 ~= 0 then
                                                                t0 = mem64[stack + frame.pins]
                                                                t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                if t1 >=s 2 then
                                                                    t0 += a64_enc.AI_OPS
                                                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                    if t1 == a64_enc.AOP_REG then
                                                                        t1 = mem64[t0 + a64_enc.AO_A]
                                                                        if t1 == a64_enc.RCLS_X then
                                                                            t1 = mem64[t0 + a64_enc.AO_B]
                                                                            if t1 <=u 30 then
                                                                                mem64[stack + frame.rnum] = t1
                                                                                a0 = mem64[bs + kyogre.SN_FILE]
                                                                                a1 = mem64[bs + kyogre.SN_LINE]
                                                                                addr.near @a2, d_r_flgs
                                                                                invoke advise.is_suppressed_at
                                                                                if r0 == 0 then
                                                                                    t0 = 0
                                                                                    mem64[stack + frame.anm] = t0
                                                                                    t0 = mem64[bs + kyogre.SN_ARG3]
                                                                                    if t0 ~= 0 then
                                                                                        t1 = mem64[stack + frame.rnum]
                                                                                        t0 = mem64[t0 + t1 * 8]
                                                                                        mem64[stack + frame.anm] = t0
                                                                                    end
                                                                                    invoke advise.sb_begin
                                                                                    mem64[stack + frame.sbp] = r0
                                                                                    addr.near @a0, d_s_fs_m1
                                                                                    invoke advise.sb_cstr
                                                                                    a0 = mem64[stack + frame.anm]
                                                                                    if a0 ~= 0 then
                                                                                        invoke advise.sb_cstr
                                                                                    else
                                                                                        a0 = 'x'
                                                                                        invoke advise.sb_ch
                                                                                        a0 = mem64[stack + frame.rnum]
                                                                                        invoke advise.sb_u64
                                                                                    end
                                                                                    addr.near @a0, d_s_fs_m2
                                                                                    invoke advise.sb_cstr
                                                                                    a0 = mem64[stack + frame.sbp]
                                                                                    invoke advise.sb_end
                                                                                    addr_stack @a1, frame.fd
                                                                                    addr.near @t0, d_r_flgs
                                                                                    mem64[a1 + advise.FD_RULE] = t0
                                                                                    t0 = mem64[bs + kyogre.SN_FILE]
                                                                                    mem64[a1 + advise.FD_FILE] = t0
                                                                                    t0 = mem64[bs + kyogre.SN_LINE]
                                                                                    mem64[a1 + advise.FD_LINE] = t0
                                                                                    mem64[a1 + advise.FD_MSG] = r0
                                                                                    addr.near @t0, d_s_fs_act
                                                                                    mem64[a1 + advise.FD_ACT] = t0
                                                                                    addr.near @t0, d_s_fs_can
                                                                                    mem64[a1 + advise.FD_CAN] = t0
                                                                                    addr.near @t0, d_s_fs_evs
                                                                                    mem64[a1 + advise.FD_EVS] = t0
                                                                                    addr.near @t0, d_s_fs_cs
                                                                                    mem64[a1 + advise.FD_CS] = t0
                                                                                    a0 = ctx
                                                                                    invoke advise.push_finding_rec
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_flgs:   byte "flag-source", 0
d_s_fs_m1:  byte "The decrement leaves Z alone, so this tests an earlier flag. If you meant to test the new count, use `until ", 0
d_s_fs_m2:  byte " == 0`.", 0
d_s_fs_act: byte "sub xN, ... + b.ne (tests existing Z flag)", 0
d_s_fs_can: byte "until reg == 0 -> cbnz xN, head", 0
d_s_fs_evs: byte "every path into `until flags.z` passes plain `sub`, which preserves NZCV", 0
d_s_fs_cs:  byte "intent question: no equivalence claimed; same 4-byte branch instruction size", 0

// check_address_arithmetic(arg0=AdviseCtx*) — x86-64 proven
// Matches: mov dst, base ; add/sub dst, reg/imm32 OR shl dst, 1 with ALL RFLAGS dead -> lea dst, [...]
align 4
check_address_arithmetic:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, stmt1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, ins2: u64, dst: u64, base: u64, disp: u64, saved: u64, sbp: u64, kind: u64, ok: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_X86 then
                t0 = mem64[ctx + advise.AC_CFG_CONV]
                if t0 ~= 0 then
                    addr.near @a0, d_r_aa
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        t0 = mem64[ctx + advise.AC_CFG]
                        mem64[stack + frame.cfg] = t0
                        stmt1 = 0
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            stmt2 = r0
                            u0 = 0
                            t0 = mem64[stmt2 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[stmt2 + kyogre.SN_BITS]
                                if t0 == 64 then
                                    t0 = mem64[stmt2 + kyogre.SN_SUGAR]
                                    if t0 == 0 then
                                        t0 = idx
                                        t1 = advise.CF_SIZE
                                        t0 *= t1
                                        t1 = mem64[stack + frame.cfg]
                                        t0 += t1
                                        t0 = mem64[t0 + advise.CF_LIVE_F]
                                        t0 >>= 32
                                        t0 &= advise.XF_ALL
                                        if t0 == 0 then
                                            t0 = mem64[stmt2 + kyogre.SN_ARG1]
                                            if t0 ~= 0 then
                                                mem64[stack + frame.ins2] = t0
                                                t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                if t1 == 2 then
                                                    t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                    u0 = mem64[t0 + x86_enc.XI_REP]
                                                    t1 |= u0
                                                    u0 = mem64[t0 + x86_enc.XI_OSZ]
                                                    t1 |= u0
                                                    u0 = mem64[t0 + x86_enc.XI_ASZ]
                                                    t1 |= u0
                                                    u0 = 0
                                                    if t1 == 0 then
                                                        t0 += x86_enc.XI_OPS
                                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                                        if t1 == x86_enc.XOP_REG then
                                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                            if t1 == x86_enc.XR_GP64 then
                                                                t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                mem64[stack + frame.dst] = t1
                                                                u0 = 1
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            if u0 ~= 0 then
                                // Single-entry predecessor stmt1 must be `mov dst, base` (GP64)
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                a0 = ctx
                                a1 = idx
                                invoke advise.find_single_entry_prev_insn
                                if r0 >=s 0 then
                                    a0 := r0
                                    invoke core.stmt_ptr
                                    stmt1 = r0
                                    t0 = mem64[stmt1 + kyogre.SN_BITS]
                                    if t0 == 64 then
                                        t0 = mem64[stmt1 + kyogre.SN_SUGAR]
                                        if t0 == 0 then
                                            t0 = mem64[stmt1 + kyogre.SN_ARG1]
                                            if t0 ~= 0 then
                                                a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                addr.near @a1, advise.m_mov
                                                invoke sys.streq
                                                if r0 ~= 0 then
                                                    t0 = mem64[stmt1 + kyogre.SN_ARG1]
                                                    t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                    if t1 == 2 then
                                                        t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                        u0 = mem64[t0 + x86_enc.XI_REP]
                                                        t1 |= u0
                                                        u0 = mem64[t0 + x86_enc.XI_OSZ]
                                                        t1 |= u0
                                                        u0 = mem64[t0 + x86_enc.XI_ASZ]
                                                        t1 |= u0
                                                        if t1 == 0 then
                                                            t0 += x86_enc.XI_OPS
                                                            t1 = mem64[t0 + x86_enc.XO_KIND]
                                                            if t1 == x86_enc.XOP_REG then
                                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                                if t1 == x86_enc.XR_GP64 then
                                                                    t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                    a0 = mem64[stack + frame.dst]
                                                                    if t1 == a0 then
                                                                        t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                                        if t1 == x86_enc.XOP_REG then
                                                                            t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
                                                                            if t1 == x86_enc.XR_GP64 then
                                                                                t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
                                                                                mem64[stack + frame.base] = t1
                                                                                t0 = 1
                                                                                mem64[stack + frame.ok] = t0
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            else
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                            end
                            t0 = mem64[stack + frame.ok]
                            if t0 ~= 0 then
                                // kind: 0=none, 1=imm_disp, 2=reg_idx
                                t0 = 0
                                mem64[stack + frame.kind] = t0
                                t0 = mem64[stack + frame.ins2]
                                a0 = mem64[t0 + x86_enc.XI_MNEM]
                                addr.near @a1, advise.m_add
                                invoke sys.streq
                                if r0 ~= 0 then
                                    t0 = mem64[stack + frame.ins2]
                                    t0 += x86_enc.XI_OPS
                                    t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                    if t1 == x86_enc.XOP_REG then
                                        t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
                                        if t1 == x86_enc.XR_GP64 then
                                            t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
                                            a0 = mem64[stack + frame.dst]
                                            a1 = mem64[stack + frame.base]
                                            if t1 == a0 then
                                                t1 = a1
                                            end
                                            u0 = 1
                                            if t1 == 4 then
                                                if a1 == 4 then
                                                    u0 = 0
                                                else
                                                    mem64[stack + frame.base] = t1
                                                    t1 = a1
                                                end
                                            end
                                            if u0 ~= 0 then
                                                mem64[stack + frame.disp] = t1
                                                t0 = 2
                                                mem64[stack + frame.kind] = t0
                                            end
                                        end
                                    else
                                        if t1 == x86_enc.XOP_IMM then
                                            a0 = stmt2
                                            a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                            invoke advise.eval_pure_i64
                                            if r1 ~= 0 then
                                                mem64[stack + frame.disp] = r0
                                                t0 = 1
                                                mem64[stack + frame.kind] = t0
                                            end
                                        end
                                    end
                                else
                                    t0 = mem64[stack + frame.ins2]
                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                    addr.near @a1, advise.m_sub
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = mem64[stack + frame.ins2]
                                        t0 += x86_enc.XI_OPS
                                        t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                        if t1 == x86_enc.XOP_IMM then
                                            a0 = stmt2
                                            a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                            invoke advise.eval_pure_i64
                                            if r1 ~= 0 then
                                                r0 = -r0
                                                mem64[stack + frame.disp] = r0
                                                t0 = 1
                                                mem64[stack + frame.kind] = t0
                                            end
                                        end
                                    else
                                        t0 = mem64[stack + frame.ins2]
                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                        addr.near @a1, d_xm_shl
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = mem64[stack + frame.base]
                                            if t0 ~= 4 then
                                                t0 = mem64[stack + frame.ins2]
                                                t0 += x86_enc.XI_OPS
                                                t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                if t1 == x86_enc.XOP_IMM then
                                                    a0 = stmt2
                                                    a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                    invoke advise.eval_pure_i64
                                                    if r1 ~= 0 then
                                                        if r0 == 1 then
                                                            t0 = mem64[stack + frame.base]
                                                            mem64[stack + frame.disp] = t0
                                                            t0 = 2
                                                            mem64[stack + frame.kind] = t0
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end

                                t0 = mem64[stack + frame.kind]
                                if t0 == 1 then
                                    t0 = mem64[stack + frame.disp]
                                    if t0 ~= 0 then
                                        t1 = sext32(t0)
                                        if t0 == t1 then
                                            t1 = sext8(t0)
                                            if t0 == t1 then
                                                u0 = 4
                                            else
                                                u0 = 7
                                            end
                                            t1 = mem64[stack + frame.base]
                                            t1 &= 7
                                            if t1 == 4 then
                                                u0 += 1
                                            end
                                            t0 = mem64[stmt1 + kyogre.SN_SIZE_B]
                                            t1 = mem64[stmt2 + kyogre.SN_SIZE_B]
                                            t0 += t1
                                            if u0 <s t0 then
                                                t0 -= u0
                                                mem64[stack + frame.saved] = t0
                                                a0 = mem64[stmt1 + kyogre.SN_FILE]
                                                a1 = mem64[stmt1 + kyogre.SN_LINE]
                                                addr.near @a2, d_r_aa
                                                invoke advise.is_suppressed_at
                                                if r0 == 0 then
                                                    invoke advise.sb_begin
                                                    mem64[stack + frame.sbp] = r0
                                                    addr.near @a0, d_s_aa_m1
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.dst]
                                                    invoke advise.x64_reg64_name
                                                    a0 := r0
                                                    invoke advise.sb_cstr
                                                    addr.near @a0, d_s_aa_lb
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.base]
                                                    invoke advise.x64_reg64_name
                                                    a0 := r0
                                                    invoke advise.sb_cstr
                                                    t0 = mem64[stack + frame.disp]
                                                    if t0 >=s 0 then
                                                        addr.near @a0, d_s_aa_pl
                                                        invoke advise.sb_cstr
                                                        a0 = mem64[stack + frame.disp]
                                                        invoke advise.sb_u64
                                                    else
                                                        addr.near @a0, d_s_aa_mn
                                                        invoke advise.sb_cstr
                                                        a0 = mem64[stack + frame.disp]
                                                        a0 = -a0
                                                        invoke advise.sb_u64
                                                    end
                                                    addr.near @a0, d_s_aa_m2
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.saved]
                                                    invoke advise.sb_u64
                                                    addr.near @a0, d_s_rzt_m3
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.sbp]
                                                    invoke advise.sb_end
                                                    addr_stack @a1, frame.fd
                                                    addr.near @t0, d_r_aa
                                                    mem64[a1 + advise.FD_RULE] = t0
                                                    t0 = mem64[stmt1 + kyogre.SN_FILE]
                                                    mem64[a1 + advise.FD_FILE] = t0
                                                    t0 = mem64[stmt1 + kyogre.SN_LINE]
                                                    mem64[a1 + advise.FD_LINE] = t0
                                                    mem64[a1 + advise.FD_MSG] = r0
                                                    addr.near @t0, d_s_aa_act
                                                    mem64[a1 + advise.FD_ACT] = t0
                                                    addr.near @t0, d_s_aa_can
                                                    mem64[a1 + advise.FD_CAN] = t0
                                                    addr.near @t0, d_s_aa_evs
                                                    mem64[a1 + advise.FD_EVS] = t0
                                                    addr.near @t0, d_s_aa_cs
                                                    mem64[a1 + advise.FD_CS] = t0
                                                    a0 = ctx
                                                    invoke advise.push_finding_rec
                                                end
                                            end
                                        end
                                    end
                                else
                                    if t0 == 2 then
                                        t1 = mem64[stack + frame.base]
                                        t1 &= 7
                                        u0 = 4
                                        if t1 == 5 then
                                            u0 = 5
                                        end
                                        t0 = mem64[stmt1 + kyogre.SN_SIZE_B]
                                        t1 = mem64[stmt2 + kyogre.SN_SIZE_B]
                                        t0 += t1
                                        if u0 <s t0 then
                                            t0 -= u0
                                            mem64[stack + frame.saved] = t0
                                            a0 = mem64[stmt1 + kyogre.SN_FILE]
                                            a1 = mem64[stmt1 + kyogre.SN_LINE]
                                            addr.near @a2, d_r_aa
                                            invoke advise.is_suppressed_at
                                            if r0 == 0 then
                                                invoke advise.sb_begin
                                                mem64[stack + frame.sbp] = r0
                                                addr.near @a0, d_s_aa_m1
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.dst]
                                                invoke advise.x64_reg64_name
                                                a0 := r0
                                                invoke advise.sb_cstr
                                                addr.near @a0, d_s_aa_lb
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.base]
                                                invoke advise.x64_reg64_name
                                                a0 := r0
                                                invoke advise.sb_cstr
                                                addr.near @a0, d_s_aa_pl
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.disp]
                                                invoke advise.x64_reg64_name
                                                a0 := r0
                                                invoke advise.sb_cstr
                                                addr.near @a0, d_s_aa_m2
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.saved]
                                                invoke advise.sb_u64
                                                addr.near @a0, d_s_rzt_m3
                                                invoke advise.sb_cstr
                                                a0 = mem64[stack + frame.sbp]
                                                invoke advise.sb_end
                                                addr_stack @a1, frame.fd
                                                addr.near @t0, d_r_aa
                                                mem64[a1 + advise.FD_RULE] = t0
                                                t0 = mem64[stmt1 + kyogre.SN_FILE]
                                                mem64[a1 + advise.FD_FILE] = t0
                                                t0 = mem64[stmt1 + kyogre.SN_LINE]
                                                mem64[a1 + advise.FD_LINE] = t0
                                                mem64[a1 + advise.FD_MSG] = r0
                                                addr.near @t0, d_s_aa_act
                                                mem64[a1 + advise.FD_ACT] = t0
                                                addr.near @t0, d_s_aa_can
                                                mem64[a1 + advise.FD_CAN] = t0
                                                addr.near @t0, d_s_aa_evs
                                                mem64[a1 + advise.FD_EVS] = t0
                                                addr.near @t0, d_s_aa_cs
                                                mem64[a1 + advise.FD_CS] = t0
                                                a0 = ctx
                                                invoke advise.push_finding_rec
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_aa:     byte "address-arithmetic", 0
d_xm_shl:   byte "shl", 0
d_s_aa_m1:  byte "`lea ", 0
d_s_aa_lb:  byte ", [", 0
d_s_aa_pl:  byte " + ", 0
d_s_aa_mn:  byte " - ", 0
d_s_aa_m2:  byte "]` computes the same 64-bit result (RFLAGS are dead after). It saves 1 instruction (", 0
d_s_aa_act: byte "mov dst, base + add/sub/shl dst, ...", 0
d_s_aa_can: byte "lea dst, [base + ...]", 0
d_s_aa_evs: byte "single entry through mov; all RFLAGS are proven dead after arithmetic; `lea` produces identical 64-bit result", 0
d_s_aa_cs:  byte "local: -1 instruction", 0

// check_constant_materialization(arg0=AdviseCtx*) — Both architectures proven
align 4
check_constant_materialization:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt0 @ abi.s3, ins0 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cfg: u64, rcls: u64, rnum: u64, val: u64, end_idx: u64, cnt: u64, nx: u64, stn: u64, insn: u64, k16: u64, op_k: u64, stmt1: u64, k1: u64, hi32: u64, saved: u64, sbp: u64, ok: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[ctx + advise.AC_CFG_CONV]
            if t0 ~= 0 then
                addr.near @a0, d_r_cmat
                invoke advise.is_rule_hidden
                if r0 == 0 then
                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    t0 = mem64[ctx + advise.AC_CFG]
                    mem64[stack + frame.cfg] = t0
                    ins0 = 0
                    t0 = mem64[state + kyogre.ST_ARCH]
                    if t0 == kyogre.ARCH_AARCH64 then
                        // ---- AArch64: movz + movk... that fits single 4-byte `mov` ----
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            stmt0 = r0
                            t0 = mem64[stmt0 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[stmt0 + kyogre.SN_SUGAR]
                                if t0 == 0 then
                                    ins0 = mem64[stmt0 + kyogre.SN_ARG1]
                                    if ins0 ~= 0 then
                                        a0 = mem64[ins0 + a64_enc.AI_MNEM]
                                        addr.near @a1, advise.d_m_movz
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = mem64[ins0 + a64_enc.AI_NOPS]
                                            if t0 >=s 2 then
                                                t0 = ins0
                                                t0 += a64_enc.AI_OPS
                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                if t1 == a64_enc.AOP_REG then
                                                    a0 = mem64[t0 + a64_enc.AO_A]
                                                    a1 = mem64[t0 + a64_enc.AO_B]
                                                    u0 = 0
                                                    if a0 == a64_enc.RCLS_X then
                                                        u0 = 1
                                                    else
                                                        if a0 == a64_enc.RCLS_W then
                                                            u0 = 1
                                                        end
                                                    end
                                                    if u0 ~= 0 then
                                                        if a1 <=u 30 then
                                                            mem64[stack + frame.rcls] = a0
                                                            mem64[stack + frame.rnum] = a1
                                                            t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                            if t1 == a64_enc.AOP_IMM then
                                                                a0 = stmt0
                                                                a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
                                                                invoke advise.eval_pure_u32
                                                                if r1 ~= 0 then
                                                                    t0 = r0
                                                                    t0 >>= 16
                                                                    if t0 == 0 then
                                                                        mem64[stack + frame.val] = r0
                                                                        u0 = 1
                                                                        t0 = mem64[ins0 + a64_enc.AI_NOPS]
                                                                        if t0 >=s 3 then
                                                                            t0 = ins0
                                                                            t0 += a64_enc.AI_OPS + AO_SIZE2
                                                                            t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                            if t1 == a64_enc.AOP_MOD then
                                                                                a0 = stmt0
                                                                                a1 = mem64[t0 + a64_enc.AO_B]
                                                                                invoke advise.eval_pure_u32
                                                                                if r1 ~= 0 then
                                                                                    t0 = mem64[stack + frame.val]
                                                                                    if r0 == 16 then
                                                                                        t0 <<= 16
                                                                                    else
                                                                                        if r0 == 32 then
                                                                                            t0 <<= 32
                                                                                        else
                                                                                            if r0 == 48 then
                                                                                                t0 <<= 48
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                    mem64[stack + frame.val] = t0
                                                                                    u0 = 1
                                                                                else
                                                                                    u0 = 0
                                                                                end
                                                                            else
                                                                                u0 = 0
                                                                            end
                                                                        end
                                                                        if u0 ~= 0 then
                                                                            mem64[stack + frame.end_idx] = idx
                                                                            t0 = 1
                                                                            mem64[stack + frame.cnt] = t0
                                                                            mem64[stack + frame.ok] = t0
                                                                            while t0 ~= 0 do
                                                                                t0 = 0
                                                                                mem64[stack + frame.ok] = t0
                                                                                a0 = mem64[stack + frame.end_idx]
                                                                                a0 += 1
                                                                                invoke next_insn_idx
                                                                                if r0 >=s 0 then
                                                                                    mem64[stack + frame.nx] = r0
                                                                                    a1 = r0
                                                                                    a0 = ctx
                                                                                    invoke advise.find_single_entry_prev_insn
                                                                                    t0 = mem64[stack + frame.end_idx]
                                                                                    if r0 == t0 then
                                                                                        a0 = mem64[stack + frame.nx]
                                                                                        invoke core.stmt_ptr
                                                                                        mem64[stack + frame.stn] = r0
                                                                                        t0 = mem64[r0 + kyogre.SN_SUGAR]
                                                                                        if t0 == 0 then
                                                                                            t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                            if t0 ~= 0 then
                                                                                                mem64[stack + frame.insn] = t0
                                                                                                a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                                addr.near @a1, advise.d_m_movk
                                                                                                invoke sys.streq
                                                                                                if r0 ~= 0 then
                                                                                                    t0 = mem64[stack + frame.insn]
                                                                                                    t0 += a64_enc.AI_OPS
                                                                                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                                                    if t1 == a64_enc.AOP_REG then
                                                                                                        t1 = mem64[t0 + a64_enc.AO_A]
                                                                                                        a0 = mem64[stack + frame.rcls]
                                                                                                        if t1 == a0 then
                                                                                                            t1 = mem64[t0 + a64_enc.AO_B]
                                                                                                            a0 = mem64[stack + frame.rnum]
                                                                                                            if t1 == a0 then
                                                                                                                t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                                                                if t1 == a64_enc.AOP_IMM then
                                                                                                                    a0 = mem64[stack + frame.stn]
                                                                                                                    a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
                                                                                                                    invoke advise.eval_pure_u32
                                                                                                                    if r1 ~= 0 then
                                                                                                                        t0 = r0
                                                                                                                        t0 >>= 16
                                                                                                                        if t0 == 0 then
                                                                                                                            mem64[stack + frame.k16] = r0
                                                                                                                            t0 = mem64[stack + frame.insn]
                                                                                                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                                                                            r0 = 0
                                                                                                                            u0 = 1
                                                                                                                            if t1 >=s 3 then
                                                                                                                                t0 += a64_enc.AI_OPS + AO_SIZE2
                                                                                                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                                                                                if t1 == a64_enc.AOP_MOD then
                                                                                                                                    a0 = mem64[stack + frame.stn]
                                                                                                                                    a1 = mem64[t0 + a64_enc.AO_B]
                                                                                                                                    invoke advise.eval_pure_u32
                                                                                                                                    if r1 == 0 then
                                                                                                                                        u0 = 0
                                                                                                                                    else
                                                                                                                                        u0 = 1
                                                                                                                                    end
                                                                                                                                else
                                                                                                                                    u0 = 0
                                                                                                                                end
                                                                                                                            end
                                                                                                                            if u0 ~= 0 then
                                                                                                                                t0 = 0xffff
                                                                                                                                t1 = mem64[stack + frame.k16]
                                                                                                                                if r0 == 16 then
                                                                                                                                    t0 <<= 16
                                                                                                                                    t1 <<= 16
                                                                                                                                else
                                                                                                                                    if r0 == 32 then
                                                                                                                                        t0 <<= 32
                                                                                                                                        t1 <<= 32
                                                                                                                                    else
                                                                                                                                        if r0 == 48 then
                                                                                                                                            t0 <<= 48
                                                                                                                                            t1 <<= 48
                                                                                                                                        end
                                                                                                                                    end
                                                                                                                                end
                                                                                                                                t0 = ~t0
                                                                                                                                a0 = mem64[stack + frame.val]
                                                                                                                                a0 &= t0
                                                                                                                                a0 |= t1
                                                                                                                                mem64[stack + frame.val] = a0
                                                                                                                                t0 = mem64[stack + frame.nx]
                                                                                                                                mem64[stack + frame.end_idx] = t0
                                                                                                                                t0 = mem64[stack + frame.cnt]
                                                                                                                                t0 += 1
                                                                                                                                mem64[stack + frame.cnt] = t0
                                                                                                                                t0 = 1
                                                                                                                                mem64[stack + frame.ok] = t0
                                                                                                                            end
                                                                                                                        end
                                                                                                                    end
                                                                                                                end
                                                                                                            end
                                                                                                        end
                                                                                                    end
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                                t0 = mem64[stack + frame.ok]
                                                                            end
                                                                            t0 = mem64[stack + frame.cnt]
                                                                            if t0 >=s 2 then
                                                                                t0 = mem64[stack + frame.rcls]
                                                                                if t0 == a64_enc.RCLS_X then
                                                                                    a1 = 1
                                                                                else
                                                                                    a1 = 0
                                                                                end
                                                                                a0 = mem64[stack + frame.val]
                                                                                invoke a64_can_single_mov_imm
                                                                                if r0 ~= 0 then
                                                                                    a0 = mem64[stmt0 + kyogre.SN_FILE]
                                                                                    a1 = mem64[stmt0 + kyogre.SN_LINE]
                                                                                    addr.near @a2, d_r_cmat
                                                                                    invoke advise.is_suppressed_at
                                                                                    if r0 == 0 then
                                                                                        t0 = mem64[stack + frame.cnt]
                                                                                        t0 -= 1
                                                                                        mem64[stack + frame.cnt] = t0
                                                                                        invoke advise.sb_begin
                                                                                        mem64[stack + frame.sbp] = r0
                                                                                        addr.near @a0, s_rm_m1
                                                                                        invoke advise.sb_cstr
                                                                                        a0 = mem64[stack + frame.rcls]
                                                                                        a1 = mem64[stack + frame.rnum]
                                                                                        invoke advise.sb_a64_reg
                                                                                        addr.near @a0, d_s_cm_hx
                                                                                        invoke advise.sb_cstr
                                                                                        a0 = mem64[stack + frame.val]
                                                                                        invoke advise.sb_u64
                                                                                        addr.near @a0, d_s_cm_a2
                                                                                        invoke advise.sb_cstr
                                                                                        a0 = mem64[stack + frame.cnt]
                                                                                        invoke advise.sb_u64
                                                                                        addr.near @a0, d_s_cm_a3
                                                                                        invoke advise.sb_cstr
                                                                                        a0 = mem64[stack + frame.cnt]
                                                                                        a0 <<= 2
                                                                                        invoke advise.sb_u64
                                                                                        addr.near @a0, d_s_rzt_m3
                                                                                        invoke advise.sb_cstr
                                                                                        a0 = mem64[stack + frame.sbp]
                                                                                        invoke advise.sb_end
                                                                                        addr_stack @a1, frame.fd
                                                                                        addr.near @t0, d_r_cmat
                                                                                        mem64[a1 + advise.FD_RULE] = t0
                                                                                        t0 = mem64[stmt0 + kyogre.SN_FILE]
                                                                                        mem64[a1 + advise.FD_FILE] = t0
                                                                                        t0 = mem64[stmt0 + kyogre.SN_LINE]
                                                                                        mem64[a1 + advise.FD_LINE] = t0
                                                                                        mem64[a1 + advise.FD_MSG] = r0
                                                                                        addr.near @t0, d_s_cm_aact
                                                                                        mem64[a1 + advise.FD_ACT] = t0
                                                                                        addr.near @t0, d_s_cm_acan
                                                                                        mem64[a1 + advise.FD_CAN] = t0
                                                                                        addr.near @t0, d_s_cm_aevs
                                                                                        mem64[a1 + advise.FD_EVS] = t0
                                                                                        addr.near @t0, d_s_cm_cs
                                                                                        mem64[a1 + advise.FD_CS] = t0
                                                                                        a0 = ctx
                                                                                        invoke advise.push_finding_rec
                                                                                    end
                                                                                end
                                                                                idx = mem64[stack + frame.end_idx]
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    else
                        // ---- x86-64: mov dst, k1 ; add/sub/or/xor dst, k2 (flags dead) -> shorter single mov ----
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            stmt0 = r0
                            u0 = 0
                            t0 = mem64[stmt0 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[stmt0 + kyogre.SN_BITS]
                                if t0 == 64 then
                                    t0 = mem64[stmt0 + kyogre.SN_SUGAR]
                                    if t0 == 0 then
                                        t0 = idx
                                        t1 = advise.CF_SIZE
                                        t0 *= t1
                                        t1 = mem64[stack + frame.cfg]
                                        t0 += t1
                                        t0 = mem64[t0 + advise.CF_LIVE_F]
                                        t0 >>= 32
                                        t0 &= advise.XF_ALL
                                        if t0 == 0 then
                                            ins0 = mem64[stmt0 + kyogre.SN_ARG1]
                                            if ins0 ~= 0 then
                                                t1 = mem64[ins0 + x86_enc.XI_NOPS]
                                                if t1 == 2 then
                                                    t1 = mem64[ins0 + x86_enc.XI_LOCK]
                                                    u0 = mem64[ins0 + x86_enc.XI_REP]
                                                    t1 |= u0
                                                    u0 = mem64[ins0 + x86_enc.XI_OSZ]
                                                    t1 |= u0
                                                    u0 = mem64[ins0 + x86_enc.XI_ASZ]
                                                    t1 |= u0
                                                    u0 = 0
                                                    if t1 == 0 then
                                                        t0 = ins0
                                                        t0 += x86_enc.XI_OPS
                                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                                        if t1 == x86_enc.XOP_REG then
                                                            t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                            if t1 == x86_enc.XOP_IMM then
                                                                a0 = mem64[t0 + x86_enc.XO_RCLS]
                                                                a1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                if a1 ~= 4 then
                                                                    if a0 == x86_enc.XR_GP64 then
                                                                        u0 = 1
                                                                    else
                                                                        if a0 == x86_enc.XR_GP32 then
                                                                            u0 = 1
                                                                        end
                                                                    end
                                                                    if u0 ~= 0 then
                                                                        mem64[stack + frame.rcls] = a0
                                                                        mem64[stack + frame.rnum] = a1
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            if u0 ~= 0 then
                                t0 = -1
                                mem64[stack + frame.op_k] = t0
                                a0 = mem64[ins0 + x86_enc.XI_MNEM]
                                addr.near @a1, advise.m_add
                                invoke sys.streq
                                if r0 ~= 0 then
                                    t0 = 0
                                    mem64[stack + frame.op_k] = t0
                                else
                                    a0 = mem64[ins0 + x86_enc.XI_MNEM]
                                    addr.near @a1, advise.m_sub
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = 1
                                        mem64[stack + frame.op_k] = t0
                                    else
                                        a0 = mem64[ins0 + x86_enc.XI_MNEM]
                                        addr.near @a1, advise.d_xm_or
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = 2
                                            mem64[stack + frame.op_k] = t0
                                        else
                                            a0 = mem64[ins0 + x86_enc.XI_MNEM]
                                            addr.near @a1, advise.d_xm_xor
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                t0 = 3
                                                mem64[stack + frame.op_k] = t0
                                            end
                                        end
                                    end
                                end
                                t0 = mem64[stack + frame.op_k]
                                if t0 >=s 0 then
                                    a0 = ctx
                                    a1 = idx
                                    invoke advise.find_single_entry_prev_insn
                                    if r0 >=s 0 then
                                        a0 := r0
                                        invoke core.stmt_ptr
                                        mem64[stack + frame.stmt1] = r0
                                        t0 = mem64[r0 + kyogre.SN_BITS]
                                        if t0 == 64 then
                                            t0 = mem64[r0 + kyogre.SN_SUGAR]
                                            if t0 == 0 then
                                                t0 = mem64[r0 + kyogre.SN_ARG1]
                                                if t0 ~= 0 then
                                                    mem64[stack + frame.insn] = t0
                                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                    addr.near @a1, advise.m_mov
                                                    invoke sys.streq
                                                    if r0 ~= 0 then
                                                        t0 = mem64[stack + frame.insn]
                                                        t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                        if t1 == 2 then
                                                            t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                            u0 = mem64[t0 + x86_enc.XI_REP]
                                                            t1 |= u0
                                                            u0 = mem64[t0 + x86_enc.XI_OSZ]
                                                            t1 |= u0
                                                            u0 = mem64[t0 + x86_enc.XI_ASZ]
                                                            t1 |= u0
                                                            if t1 == 0 then
                                                                t0 += x86_enc.XI_OPS
                                                                t1 = mem64[t0 + x86_enc.XO_KIND]
                                                                if t1 == x86_enc.XOP_REG then
                                                                    t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                                    if t1 == x86_enc.XOP_IMM then
                                                                        a0 = mem64[t0 + x86_enc.XO_RCLS]
                                                                        t1 = mem64[stack + frame.rcls]
                                                                        if a0 == t1 then
                                                                            a0 = mem64[t0 + x86_enc.XO_RNUM]
                                                                            t1 = mem64[stack + frame.rnum]
                                                                            if a0 == t1 then
                                                                                a0 = mem64[stack + frame.stmt1]
                                                                                a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                                                invoke advise.eval_pure_i64
                                                                                if r1 ~= 0 then
                                                                                    mem64[stack + frame.k1] = r0
                                                                                    t0 = ins0
                                                                                    t0 += x86_enc.XI_OPS
                                                                                    a0 = stmt0
                                                                                    a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                                                    invoke advise.eval_pure_i64
                                                                                    if r1 ~= 0 then
                                                                                        t0 = mem64[stack + frame.k1]
                                                                                        t1 = mem64[stack + frame.op_k]
                                                                                        if t1 == 0 then
                                                                                            t0 += r0
                                                                                        else
                                                                                            if t1 == 1 then
                                                                                                t0 -= r0
                                                                                            else
                                                                                                if t1 == 2 then
                                                                                                    t0 |= r0
                                                                                                else
                                                                                                    t0 ~= r0
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                        t1 = mem64[stack + frame.rcls]
                                                                                        if t1 == x86_enc.XR_GP32 then
                                                                                            t0:32 = t0:32
                                                                                        end
                                                                                        t1 = t0
                                                                                        t1 >>= 32
                                                                                        mem64[stack + frame.hi32] = t1
                                                                                        if t1 == 0 then
                                                                                            t1 = mem64[stack + frame.rnum]
                                                                                            if t1 <s 8 then
                                                                                                u0 = 5
                                                                                            else
                                                                                                u0 = 6
                                                                                            end
                                                                                        else
                                                                                            t1 = sext32(t0)
                                                                                            if t0 == t1 then
                                                                                                u0 = 7
                                                                                            else
                                                                                                u0 = 10
                                                                                            end
                                                                                        end
                                                                                        t1 = mem64[stack + frame.stmt1]
                                                                                        t0 = mem64[t1 + kyogre.SN_SIZE_B]
                                                                                        t1 = mem64[stmt0 + kyogre.SN_SIZE_B]
                                                                                        t0 += t1
                                                                                        if u0 <s t0 then
                                                                                            t0 -= u0
                                                                                            mem64[stack + frame.saved] = t0
                                                                                            t1 = mem64[stack + frame.stmt1]
                                                                                            a0 = mem64[t1 + kyogre.SN_FILE]
                                                                                            a1 = mem64[t1 + kyogre.SN_LINE]
                                                                                            addr.near @a2, d_r_cmat
                                                                                            invoke advise.is_suppressed_at
                                                                                            if r0 == 0 then
                                                                                                invoke advise.sb_begin
                                                                                                mem64[stack + frame.sbp] = r0
                                                                                                addr.near @a0, d_s_cm_x1
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.rnum]
                                                                                                t1 = mem64[stack + frame.hi32]
                                                                                                if t1 ~= 0 then
                                                                                                    invoke advise.x64_reg64_name
                                                                                                else
                                                                                                    invoke advise.x64_reg32_name
                                                                                                end
                                                                                                a0 := r0
                                                                                                invoke advise.sb_cstr
                                                                                                addr.near @a0, d_s_cm_x2
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.saved]
                                                                                                invoke advise.sb_u64
                                                                                                addr.near @a0, d_s_rzt_m3
                                                                                                invoke advise.sb_cstr
                                                                                                a0 = mem64[stack + frame.sbp]
                                                                                                invoke advise.sb_end
                                                                                                addr_stack @a1, frame.fd
                                                                                                addr.near @t0, d_r_cmat
                                                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                                                t1 = mem64[stack + frame.stmt1]
                                                                                                t0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                                                t0 = mem64[t1 + kyogre.SN_LINE]
                                                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                                                addr.near @t0, d_s_cm_xact
                                                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                                                addr.near @t0, d_s_cm_xcan
                                                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                                                addr.near @t0, d_s_cm_xevs
                                                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                                                addr.near @t0, d_s_cm_cs
                                                                                                mem64[a1 + advise.FD_CS] = t0
                                                                                                a0 = ctx
                                                                                                invoke advise.push_finding_rec
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_cmat:    byte "constant-materialization", 0
d_s_cm_hx:   byte ", ", 0
d_s_cm_a2:   byte "` materializes the same constant in 1 instruction and preserves NZCV. It saves ", 0
d_s_cm_a3:   byte " instruction(s) (", 0
d_s_cm_aact: byte "multi-instruction movz/movk chain", 0
d_s_cm_acan: byte "single native AArch64 mov", 0
d_s_cm_aevs: byte "single-entry movz/movk sequence builds a value encodable in one movz/movn/bitmask mov", 0
d_s_cm_x1:   byte "Single `mov ", 0
d_s_cm_x2:   byte ", imm` materializes the folded constant (RFLAGS are dead after). It saves 1 instruction (", 0
d_s_cm_xact: byte "mov r, k1 + add/sub/or/xor r, k2", 0
d_s_cm_xcan: byte "mov r, combined_imm", 0
d_s_cm_xevs: byte "single entry through mov; all RFLAGS are proven dead after arithmetic", 0
d_s_cm_cs:   byte "local: shorter constant materialization", 0

// check_direct_match_dispatch(arg0=AdviseCtx*) — Both architectures proven
align 4
check_direct_match_dispatch:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, marms @ abi.s1, mlen @ abi.s2, idx @ abi.s3, mam @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bi: u64, bend: u64, icnt: u64, bidx: u64, bst: u64, bins: u64, tgt: u64, taddr: u64, orig_b: u64, base_a: u64, cand_b: u64, sbp: u64, cur_st: u64, ok: u64, fd: u8[64]), align 16
            ctx = a0
            addr.near @a0, d_r_dmd
            invoke advise.is_rule_hidden
            if r0 == 0 then
                marms = mem64[state + kyogre.ST_MARMS]
                if marms ~= 0 then
                    mlen = mem64[state + kyogre.ST_MARM_LEN]
                    idx = 0
                    while idx <s mlen do
                        mam = idx
                        mam <<= 6
                        mam += marms
                        a0 = mem64[mam + kyogre.MAM_FILE]
                        a1 = mem64[mam + kyogre.MAM_LINE]
                        addr.near @a2, d_r_dmd
                        invoke advise.is_suppressed_at
                        if r0 == 0 then
                            // Check [body_start, body_end) has NO labels/data and EXACTLY 1 direct jump
                            t0 = mem64[mam + kyogre.MAM_BODY_START]
                            t1 = mem64[mam + kyogre.MAM_BODY_END]
                            mem64[stack + frame.bi] = t0
                            mem64[stack + frame.bend] = t1
                            t0 = 0
                            mem64[stack + frame.icnt] = t0
                            mem64[stack + frame.bidx] = t0
                            t0 = 1
                            mem64[stack + frame.ok] = t0
                            t0 = mem64[stack + frame.bi]
                            t1 = mem64[stack + frame.bend]
                            while t0 <s t1 do
                                a0 = t0
                                invoke core.stmt_ptr
                                t0 = mem64[r0 + kyogre.SN_KIND]
                                if t0 == kyogre.STMT_INSN then
                                    t1 = mem64[stack + frame.icnt]
                                    t1 += 1
                                    mem64[stack + frame.icnt] = t1
                                    if t1 >u 1 then
                                        t0 = 0
                                        mem64[stack + frame.ok] = t0
                                        break
                                    end
                                    t1 = mem64[stack + frame.bi]
                                    mem64[stack + frame.bidx] = t1
                                else
                                    if t0 ~= kyogre.STMT_ANCHOR then
                                        t0 = 0
                                        mem64[stack + frame.ok] = t0
                                        break
                                    end
                                end
                                t0 = mem64[stack + frame.bi]
                                t0 += 1
                                mem64[stack + frame.bi] = t0
                                t1 = mem64[stack + frame.bend]
                            end
                            t0 = mem64[stack + frame.ok]
                            if t0 ~= 0 then
                                t0 = mem64[stack + frame.icnt]
                                if t0 ~= 1 then
                                    t0 = 0
                                    mem64[stack + frame.ok] = t0
                                end
                            end
                            t0 = mem64[stack + frame.ok]
                            if t0 ~= 0 then
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                a0 = mem64[stack + frame.bidx]
                                invoke core.stmt_ptr
                                mem64[stack + frame.bst] = r0
                                t0 = mem64[r0 + kyogre.SN_ARG1]
                                if t0 ~= 0 then
                                    mem64[stack + frame.bins] = t0
                                    t1 = mem64[state + kyogre.ST_ARCH]
                                    if t1 == kyogre.ARCH_AARCH64 then
                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                        addr.near @a1, advise.m_b
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = mem64[stack + frame.bins]
                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                            if t1 == 1 then
                                                t0 += a64_enc.AI_OPS
                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                if t1 == a64_enc.AOP_IMM then
                                                    t1 = mem64[t0 + a64_enc.AO_E]
                                                    mem64[stack + frame.tgt] = t1
                                                    t0 = 1
                                                    mem64[stack + frame.ok] = t0
                                                end
                                            end
                                        end
                                    else
                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                        addr.near @a1, advise.xm_jmp
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            t0 = mem64[stack + frame.bins]
                                            t1 = mem64[t0 + x86_enc.XI_NOPS]
                                            if t1 == 1 then
                                                t0 += x86_enc.XI_OPS
                                                t1 = mem64[t0 + x86_enc.XO_KIND]
                                                if t1 == x86_enc.XOP_IMM then
                                                    t1 = mem64[t0 + x86_enc.XO_BASE_CLS]
                                                    mem64[stack + frame.tgt] = t1
                                                    t0 = 1
                                                    mem64[stack + frame.ok] = t0
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                            t0 = mem64[stack + frame.ok]
                            if t0 ~= 0 then
                                t0 = mem64[stack + frame.tgt]
                                u0 = 0
                                if t0 ~= 0 then
                                    t1 = mem64[t0 + kyogre.EX_KIND]
                                    if t1 == kyogre.EXPR_SYM then
                                        u0 = 1
                                    else
                                        if t1 == kyogre.EXPR_LOCAL then
                                            u0 = 1
                                        else
                                            if t1 == kyogre.EXPR_QUAL then
                                                u0 = 1
                                            end
                                        end
                                    end
                                end
                            else
                                u0 = 0
                            end
                            if u0 ~= 0 then
                                a0 = mem64[stack + frame.bst]
                                a1 = mem64[stack + frame.tgt]
                                invoke advise.resolve_expr_to_label_sym
                                if r0 >=s 0 then
                                    a0 := r0
                                    invoke core.sym_ptr
                                    t0 = mem64[r0 + kyogre.SM_ADDR_DEF]
                                    if t0 ~= 0 then
                                        t0 = mem64[r0 + kyogre.SM_ADDR]
                                        mem64[stack + frame.taddr] = t0
                                        // Compute orig_bytes across [cmp_start, span_end]
                                        t0 = mem64[mam + kyogre.MAM_CMP_START]
                                        mem64[stack + frame.bi] = t0
                                        t0 = mem64[mam + kyogre.MAM_HAS_EXIT]
                                        if t0 ~= 0 then
                                            t1 = mem64[mam + kyogre.MAM_EXIT_IDX]
                                        else
                                            t1 = mem64[mam + kyogre.MAM_BODY_END]
                                            t1 -= 1
                                        end
                                        mem64[stack + frame.bend] = t1
                                        t0 = 0
                                        mem64[stack + frame.orig_b] = t0
                                        t0 = mem64[stack + frame.bi]
                                        while t0 <=s t1 do
                                            a0 = t0
                                            invoke core.stmt_ptr
                                            t0 = mem64[r0 + kyogre.SN_SIZE_B]
                                            t1 = mem64[stack + frame.orig_b]
                                            t1 += t0
                                            mem64[stack + frame.orig_b] = t1
                                            t0 = mem64[stack + frame.bi]
                                            t0 += 1
                                            mem64[stack + frame.bi] = t0
                                            t1 = mem64[stack + frame.bend]
                                        end

                                        t0 = mem64[state + kyogre.ST_ARCH]
                                        if t0 == kyogre.ARCH_AARCH64 then
                                            t0 = 1
                                            mem64[stack + frame.ok] = t0
                                            t0 = mem64[mam + kyogre.MAM_CMP_START]
                                            t1 = mem64[mam + kyogre.MAM_BODY_START]
                                            mem64[stack + frame.bi] = t0
                                            mem64[stack + frame.bend] = t1
                                            while t0 <s t1 do
                                                a0 = t0
                                                invoke core.stmt_ptr
                                                mem64[stack + frame.cur_st] = r0
                                                t0 = mem64[r0 + kyogre.SN_KIND]
                                                if t0 == kyogre.STMT_INSN then
                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                    if t0 ~= 0 then
                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                        addr.near @a1, advise.m_cbz
                                                        invoke sys.streq
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                            addr.near @a1, advise.m_cbnz
                                                            invoke sys.streq
                                                        end
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                            addr.near @a1, d_m_beq
                                                            invoke sys.streq
                                                        end
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                            addr.near @a1, d_m_bne
                                                            invoke sys.streq
                                                        end
                                                        if r0 ~= 0 then
                                                            t0 = mem64[state + kyogre.ST_ORG]
                                                            t1 = mem64[stack + frame.cur_st]
                                                            t1 = mem64[t1 + kyogre.SN_OFFSET]
                                                            t0 += t1
                                                            t1 = mem64[stack + frame.taddr]
                                                            t1 -= t0
                                                            a0 = t1
                                                            a0 &= 3
                                                            if a0 ~= 0 then
                                                                t0 = 0
                                                                mem64[stack + frame.ok] = t0
                                                                break
                                                            end
                                                            movi @a0, 1048576
                                                            a1 = a0
                                                            a1 = -a1
                                                            if t1 <s a1 then
                                                                t0 = 0
                                                                mem64[stack + frame.ok] = t0
                                                                break
                                                            end
                                                            a0 -= 4
                                                            if t1 >s a0 then
                                                                t0 = 0
                                                                mem64[stack + frame.ok] = t0
                                                                break
                                                            end
                                                        end
                                                    end
                                                end
                                                t0 = mem64[stack + frame.bi]
                                                t0 += 1
                                                mem64[stack + frame.bi] = t0
                                                t1 = mem64[stack + frame.bend]
                                            end
                                            u0 = mem64[stack + frame.ok]
                                            if u0 ~= 0 then
                                                t0 = mem64[mam + kyogre.MAM_HAS_EXIT]
                                                t0 += 1
                                                t0 <<= 2
                                                t1 = mem64[stack + frame.orig_b]
                                                if t1 <=s t0 then
                                                    u0 = 0
                                                end
                                            end
                                        else
                                            // x86-64: measure cand_bytes across [cmp_start, body_start)
                                            a0 = mem64[mam + kyogre.MAM_CMP_START]
                                            invoke core.stmt_ptr
                                            t0 = mem64[state + kyogre.ST_ORG]
                                            t1 = mem64[r0 + kyogre.SN_OFFSET]
                                            t0 += t1
                                            mem64[stack + frame.base_a] = t0
                                            t0 = 0
                                            mem64[stack + frame.cand_b] = t0
                                            t0 = mem64[mam + kyogre.MAM_CMP_START]
                                            t1 = mem64[mam + kyogre.MAM_BODY_START]
                                            mem64[stack + frame.bi] = t0
                                            mem64[stack + frame.bend] = t1
                                            while t0 <s t1 do
                                                a0 = t0
                                                invoke core.stmt_ptr
                                                mem64[stack + frame.cur_st] = r0
                                                t0 = mem64[r0 + kyogre.SN_KIND]
                                                if t0 == kyogre.STMT_INSN then
                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                    r0 = 0
                                                    if t0 ~= 0 then
                                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                        addr.near @a1, d_xm_jnz
                                                        invoke sys.streq
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                            addr.near @a1, d_xm_jz
                                                            invoke sys.streq
                                                        end
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                            addr.near @a1, d_xm_jne
                                                            invoke sys.streq
                                                        end
                                                        if r0 == 0 then
                                                            t0 = mem64[stack + frame.cur_st]
                                                            t0 = mem64[t0 + kyogre.SN_ARG1]
                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                            addr.near @a1, d_xm_je
                                                            invoke sys.streq
                                                        end
                                                    end
                                                    if r0 ~= 0 then
                                                        t0 = mem64[stack + frame.base_a]
                                                        t1 = mem64[stack + frame.cand_b]
                                                        t0 += t1
                                                        t0 += 2
                                                        t1 = mem64[stack + frame.taddr]
                                                        t1 -= t0
                                                        a0 = -128
                                                        if t1 <s a0 then
                                                            t0 = 6
                                                        else
                                                            if t1 >s 127 then
                                                                t0 = 6
                                                            else
                                                                t0 = 2
                                                            end
                                                        end
                                                    else
                                                        t1 = mem64[stack + frame.cur_st]
                                                        t0 = mem64[t1 + kyogre.SN_SIZE_B]
                                                    end
                                                    t1 = mem64[stack + frame.cand_b]
                                                    t1 += t0
                                                    mem64[stack + frame.cand_b] = t1
                                                end
                                                t0 = mem64[stack + frame.bi]
                                                t0 += 1
                                                mem64[stack + frame.bi] = t0
                                                t1 = mem64[stack + frame.bend]
                                            end
                                            t0 = mem64[stack + frame.cand_b]
                                            t1 = mem64[stack + frame.orig_b]
                                            if t0 <s t1 then
                                                u0 = 1
                                            else
                                                u0 = 0
                                            end
                                        end

                                        if u0 ~= 0 then
                                            invoke advise.sb_begin
                                            mem64[stack + frame.sbp] = r0
                                            addr.near @a0, d_s_dm_m1
                                            invoke advise.sb_cstr
                                            a0 = mem64[stack + frame.tgt]
                                            invoke advise.sb_target_expr
                                            addr.near @a0, d_s_dm_m2
                                            invoke advise.sb_cstr
                                            a0 = mem64[mam + kyogre.MAM_HAS_EXIT]
                                            a0 += 1
                                            invoke advise.sb_u64
                                            addr.near @a0, d_s_dm_m3
                                            invoke advise.sb_cstr
                                            a0 = mem64[stack + frame.sbp]
                                            invoke advise.sb_end
                                            addr_stack @a1, frame.fd
                                            addr.near @t0, d_r_dmd
                                            mem64[a1 + advise.FD_RULE] = t0
                                            t0 = mem64[mam + kyogre.MAM_FILE]
                                            mem64[a1 + advise.FD_FILE] = t0
                                            t0 = mem64[mam + kyogre.MAM_LINE]
                                            mem64[a1 + advise.FD_LINE] = t0
                                            mem64[a1 + advise.FD_MSG] = r0
                                            addr.near @t0, d_s_dm_act
                                            mem64[a1 + advise.FD_ACT] = t0
                                            addr.near @t0, d_s_dm_can
                                            mem64[a1 + advise.FD_CAN] = t0
                                            addr.near @t0, d_s_dm_evs
                                            mem64[a1 + advise.FD_EVS] = t0
                                            addr.near @t0, d_s_dm_cs
                                            mem64[a1 + advise.FD_CS] = t0
                                            a0 = ctx
                                            invoke advise.push_finding_rec
                                        end
                                    end
                                end
                            end
                        end
                        idx += 1
                    end
                end
            end
        end
        ret
    end
d_r_dmd:    byte "direct-match-dispatch", 0
d_xm_jz:    byte "jz", 0
d_xm_je:    byte "je", 0
d_s_dm_m1:  byte "`when ... goto ", 0
d_s_dm_m2:  byte "` branches directly without an intermediate jump. It saves ", 0
d_s_dm_m3:  byte " instruction(s).", 0
d_s_dm_act: byte "`when ... then` arm dispatching via `goto`", 0
d_s_dm_can: byte "`when ... goto <label>` direct dispatch", 0
d_s_dm_evs: byte "single-entry `when` arm body contains only a direct unconditional jump", 0
d_s_dm_cs:  byte "local: removes intermediate jump(s)", 0
