// Kyogre Advisor — Intent & Loop Optimization Rules (--intent, portable assembly)

AO_SIZE2 = 2 * a64_enc.AO_SIZE

// ============================================================================
// Portable Contracts (5 self-contained routines; check_paired_memory,
// a64_extract_base_bump, check_indexed_memory, check_leaf_frame, and
// check_vectorization call uncontracted advise.eval_pure_* and are proven
// standalone against contracted stubs on both ABIs)
// ============================================================================

contract a64_is_basic_mem_mnem
    inputs    abi.arg0
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 96
    stack_net 0
end

contract check_tail_call
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract is_simple_loop_region
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end

contract check_loop_backedge
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract check_accumulator_chain
    inputs    abi.arg0, state
    outputs   none
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

if_arch aarch64
    contract check_paired_memory
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract a64_extract_base_bump
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 256
        stack_net 0
    end
    contract check_indexed_memory
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract check_leaf_frame
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
    contract check_vectorization
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 576
        stack_net 0
    end
elseif_arch x86
    contract check_paired_memory
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract a64_extract_base_bump
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.arg1, abi.arg2
        clobbers  abi.arg0, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
        stack_max 256
        stack_net 0
    end
    contract check_indexed_memory
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract check_leaf_frame
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
    contract check_vectorization
        inputs    abi.arg0, state
        outputs   none
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 576
        stack_net 0
    end
end

// ============================================================================
// Batch 2 Intent Rules: paired-memory, indexed-memory, tail-call, leaf-frame
// ============================================================================

// check_paired_memory(arg0=AdviseCtx*) — AArch64 --intent
align 4
check_paired_memory:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1, u0 @ abi.arg3
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, ins2 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(is_ldr: u64, stmt1: u64, ins1: u64, r_cls: u64, r_1: u64, r_2: u64, base_r: u64, off1: u64, sbp: u64, ok: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                t0 &= kyogre.ADVF_INTENT
                if t0 ~= 0 then
                    addr.near @a0, d_r_pmem
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            stmt2 = r0
                            t0 = mem64[stmt2 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[stmt2 + kyogre.SN_SUGAR]
                                if t0 == 0 then
                                    ins2 = mem64[stmt2 + kyogre.SN_ARG1]
                                    if ins2 ~= 0 then
                                        t0 = mem64[ins2 + a64_enc.AI_NOPS]
                                        if t0 == 2 then
                                            t0 = 0
                                            mem64[stack + frame.ok] = t0
                                            a0 = mem64[ins2 + a64_enc.AI_MNEM]
                                            addr.near @a1, advise.m_ldr
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                t0 = 1
                                                mem64[stack + frame.is_ldr] = t0
                                                mem64[stack + frame.ok] = t0
                                            else
                                                a0 = mem64[ins2 + a64_enc.AI_MNEM]
                                                addr.near @a1, advise.m_str
                                                invoke sys.streq
                                                if r0 ~= 0 then
                                                    t0 = 0
                                                    mem64[stack + frame.is_ldr] = t0
                                                    t0 = 1
                                                    mem64[stack + frame.ok] = t0
                                                end
                                            end
                                            t0 = mem64[stack + frame.ok]
                                            if t0 ~= 0 then
                                                t0 = ins2
                                                t0 += a64_enc.AI_OPS
                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                if t1 == a64_enc.AOP_REG then
                                                    t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                    if t1 == a64_enc.AOP_MEM then
                                                        t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                        if t1 == 0 then
                                                            a0 = ctx
                                                            a1 = idx
                                                            invoke advise.find_single_entry_prev_insn
                                                            if r0 >=s 0 then
                                                                a0 := r0
                                                                invoke core.stmt_ptr
                                                                mem64[stack + frame.stmt1] = r0
                                                                t0 = mem64[r0 + kyogre.SN_SUGAR]
                                                                if t0 == 0 then
                                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                    if t0 ~= 0 then
                                                                        mem64[stack + frame.ins1] = t0
                                                                        t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                        if t1 == 2 then
                                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                            a1 = mem64[ins2 + a64_enc.AI_MNEM]
                                                                            invoke sys.streq
                                                                            if r0 ~= 0 then
                                                                                t0 = mem64[stack + frame.ins1]
                                                                                t0 += a64_enc.AI_OPS
                                                                                t1 = ins2
                                                                                t1 += a64_enc.AI_OPS
                                                                                u0 = 0
                                                                                a0 = mem64[t0 + a64_enc.AO_KIND]
                                                                                if a0 == a64_enc.AOP_REG then
                                                                                    a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                                    if a0 == a64_enc.AOP_MEM then
                                                                                        a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                                        if a0 == 0 then
                                                                                            a0 = mem64[t0 + a64_enc.AO_A]
                                                                                            a1 = mem64[t1 + a64_enc.AO_A]
                                                                                            if a0 == a1 then
                                                                                                if a0 == a64_enc.RCLS_X then
                                                                                                    u0 = 1
                                                                                                else
                                                                                                    if a0 == a64_enc.RCLS_W then
                                                                                                        u0 = 1
                                                                                                    end
                                                                                                end
                                                                                                if u0 ~= 0 then
                                                                                                    u0 = 0
                                                                                                    mem64[stack + frame.r_cls] = a0
                                                                                                    a0 = mem64[t0 + a64_enc.AO_B]
                                                                                                    a1 = mem64[t1 + a64_enc.AO_B]
                                                                                                    if a0 <=u 30 then
                                                                                                        if a1 <=u 30 then
                                                                                                            mem64[stack + frame.r_1] = a0
                                                                                                            mem64[stack + frame.r_2] = a1
                                                                                                            a2 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                                            t1 = mem64[t1 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                                            if a2 == t1 then
                                                                                                                mem64[stack + frame.base_r] = a2
                                                                                                                u0 = 1
                                                                                                                t1 = mem64[stack + frame.is_ldr]
                                                                                                                if t1 ~= 0 then
                                                                                                                    if a0 == a1 then
                                                                                                                        u0 = 0
                                                                                                                    else
                                                                                                                        if a2 ~= 31 then
                                                                                                                            if a0 == a2 then
                                                                                                                                u0 = 0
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
                                                                                if u0 ~= 0 then
                                                                                    // Evaluate off1, off2
                                                                                    a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
                                                                                    if a1 ~= 0 then
                                                                                        a0 = mem64[stack + frame.stmt1]
                                                                                        invoke advise.eval_pure_i64
                                                                                        mem64[stack + frame.ok] = r1
                                                                                        mem64[stack + frame.off1] = r0
                                                                                    else
                                                                                        t0 = 1
                                                                                        mem64[stack + frame.ok] = t0
                                                                                        t0 = 0
                                                                                        mem64[stack + frame.off1] = t0
                                                                                    end
                                                                                    t0 = mem64[stack + frame.ok]
                                                                                    if t0 ~= 0 then
                                                                                        t1 = ins2
                                                                                        t1 += a64_enc.AI_OPS
                                                                                        a1 = mem64[t1 + a64_enc.AO_SIZE + a64_enc.AO_E]
                                                                                        if a1 ~= 0 then
                                                                                            a0 = stmt2
                                                                                            invoke advise.eval_pure_i64
                                                                                            mem64[stack + frame.ok] = r1
                                                                                        else
                                                                                            r0 = 0
                                                                                            t0 = 1
                                                                                            mem64[stack + frame.ok] = t0
                                                                                        end
                                                                                        t0 = mem64[stack + frame.ok]
                                                                                        if t0 ~= 0 then
                                                                                            t1 = mem64[stack + frame.off1]
                                                                                            t0 = mem64[stack + frame.r_cls]
                                                                                            if t0 == a64_enc.RCLS_X then
                                                                                                a1 = 8
                                                                                            else
                                                                                                a1 = 4
                                                                                            end
                                                                                            a2 = t1
                                                                                            a2 += a1
                                                                                            if r0 == a2 then
                                                                                                a2 = a1
                                                                                                a2 -= 1
                                                                                                a2 &= t1
                                                                                                if a2 == 0 then
                                                                                                    if a1 == 8 then
                                                                                                        t1 >>>= 3
                                                                                                    else
                                                                                                        t1 >>>= 2
                                                                                                    end
                                                                                                    a0 = -64
                                                                                                    if t1 >=s a0 then
                                                                                                        if t1 <=s 63 then
                                                                                                            t0 = mem64[stack + frame.stmt1]
                                                                                                            a0 = mem64[t0 + kyogre.SN_FILE]
                                                                                                            a1 = mem64[t0 + kyogre.SN_LINE]
                                                                                                            addr.near @a2, d_r_pmem
                                                                                                            invoke advise.is_suppressed_at
                                                                                                            if r0 == 0 then
                                                                                                                invoke advise.sb_begin
                                                                                                                mem64[stack + frame.sbp] = r0
                                                                                                                addr.near @a0, d_s_pm_m1
                                                                                                                invoke advise.sb_cstr
                                                                                                                t0 = mem64[stack + frame.is_ldr]
                                                                                                                if t0 ~= 0 then
                                                                                                                    addr.near @a0, advise.m_ldp
                                                                                                                else
                                                                                                                    addr.near @a0, advise.m_stp
                                                                                                                end
                                                                                                                invoke advise.sb_cstr
                                                                                                                a0 = ' '
                                                                                                                invoke advise.sb_ch
                                                                                                                a0 = mem64[stack + frame.r_cls]
                                                                                                                a1 = mem64[stack + frame.r_1]
                                                                                                                invoke advise.sb_a64_reg
                                                                                                                addr.near @a0, advise.s_cma
                                                                                                                invoke advise.sb_cstr
                                                                                                                a0 = mem64[stack + frame.r_cls]
                                                                                                                a1 = mem64[stack + frame.r_2]
                                                                                                                invoke advise.sb_a64_reg
                                                                                                                addr.near @a0, d_s_pm_m2
                                                                                                                invoke advise.sb_cstr
                                                                                                                a0 = mem64[stack + frame.sbp]
                                                                                                                invoke advise.sb_end
                                                                                                                addr_stack @a1, frame.fd
                                                                                                                addr.near @t0, d_r_pmem
                                                                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                                                                t1 = mem64[stack + frame.stmt1]
                                                                                                                t0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                                                                t0 = mem64[t1 + kyogre.SN_LINE]
                                                                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                                                                addr.near @t0, d_s_pm_act
                                                                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                                                                addr.near @t0, d_s_pm_can
                                                                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                                                                addr.near @t0, d_s_pm_evs
                                                                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                                                                addr.near @t0, d_s_pm_cs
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
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_pmem:   byte "paired-memory", 0
d_s_pm_m1:  byte "Adjacent accesses can be written `", 0
d_s_pm_m2:  byte ", ...` to save 1 instruction (4 bytes here) if normal (non-MMIO) memory; performance is CPU-dependent.", 0
d_s_pm_act: byte "adjacent ldr/str pair (8 bytes)", 0
d_s_pm_can: byte "ldp/stp pair (4 bytes, code-size choice)", 0
d_s_pm_evs: byte "single-entry adjacent accesses on same base within imm7 range; merging changes fault granularity", 0
d_s_pm_cs:  byte "intent question: -1 instruction, -4 bytes (8 -> 4)", 0

// a64_is_basic_mem_mnem(arg0=mnem) -> ret0=1/0
align 4
a64_is_basic_mem_mnem:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0
        let s @ abi.s0, tbl @ abi.s1, found @ abi.s2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            s = a0
            found = 0
            if s ~= 0 then
                addr.near @tbl, d_bmem_tbl
                a1 = mem64[tbl]
                while a1 ~= 0 do
                    a0 = s
                    invoke sys.streq
                    if r0 ~= 0 then
                        found = 1
                        break
                    end
                    tbl += 8
                    a1 = mem64[tbl]
                end
            end
            r0 = found
        end
        ret
    end
align 8
d_bmem_tbl:
    qword advise.m_ldr, advise.m_str, advise.m_ldrb, advise.m_strb, advise.m_ldrh, advise.m_strh, 0

// a64_extract_base_bump(arg0=st, arg1=A64Insn*) -> (ret0=ok, arg1=base_num, arg2=delta)
align 4
a64_extract_base_bump:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let st @ abi.s0, ins @ abi.s1, is_sub @ abi.s2, bnum @ abi.s3, ok @ abi.s4
        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct a1, a2
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(delta: u64), align 16
            st = a0
            ins = a1
            ok = 0
            bnum = 0
            t0 = 0
            mem64[stack + frame.delta] = t0
            t0 = mem64[ins + a64_enc.AI_NOPS]
            if t0 == 3 then
                is_sub = -1
                a0 = mem64[ins + a64_enc.AI_MNEM]
                addr.near @a1, advise.m_add
                invoke sys.streq
                if r0 ~= 0 then
                    is_sub = 0
                else
                    a0 = mem64[ins + a64_enc.AI_MNEM]
                    addr.near @a1, advise.m_sub
                    invoke sys.streq
                    if r0 ~= 0 then
                        is_sub = 1
                    end
                end
                if is_sub >=s 0 then
                    t0 = ins
                    t0 += a64_enc.AI_OPS
                    t1 = mem64[t0 + a64_enc.AO_KIND]
                    if t1 == a64_enc.AOP_REG then
                        t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                        if t1 == a64_enc.AOP_REG then
                            t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                            if t1 == a64_enc.AOP_IMM then
                                a0 = mem64[t0 + a64_enc.AO_A]
                                a1 = mem64[t0 + a64_enc.AO_B]
                                t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                if a0 == t1 then
                                    t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                    if a1 == t1 then
                                        t1 = 0
                                        if a0 == a64_enc.RCLS_SP then
                                            bnum = 31
                                            t1 = 1
                                        else
                                            if a0 == a64_enc.RCLS_X then
                                                if a1 <=u 30 then
                                                    bnum = a1
                                                    t1 = 1
                                                end
                                            end
                                        end
                                        if t1 ~= 0 then
                                            a0 = st
                                            a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
                                            invoke advise.eval_pure_i64
                                            if r1 ~= 0 then
                                                if is_sub ~= 0 then
                                                    r0 = -r0
                                                end
                                                if r0 ~= 0 then
                                                    t0 = -256
                                                    if r0 >=s t0 then
                                                        if r0 <=s 255 then
                                                            mem64[stack + frame.delta] = r0
                                                            ok = 1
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
            if ok ~= 0 then
                r0 = 1
                a1 = bnum
                a2 = mem64[stack + frame.delta]
            else
                r0 = 0
                a1 = 0
                a2 = 0
            end
        end
        ret
    end

// check_indexed_memory(arg0=AdviseCtx*) — AArch64 --intent
align 4
check_indexed_memory:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, idx @ abi.s2, stmt2 @ abi.s3, stmt1 @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(ins1: u64, ins2: u64, bnum: u64, mem_st: u64, mem_ins: u64, ok: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                t0 = mem64[state + kyogre.ST_ADV_FLAGS]
                t0 &= kyogre.ADVF_INTENT
                if t0 ~= 0 then
                    addr.near @a0, d_r_imem
                    invoke advise.is_rule_hidden
                    if r0 == 0 then
                        stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                        idx = 0
                        while idx <s stmt_len do
                            a0 = idx
                            invoke core.stmt_ptr
                            stmt2 = r0
                            t0 = mem64[stmt2 + kyogre.SN_KIND]
                            if t0 == kyogre.STMT_INSN then
                                t0 = mem64[stmt2 + kyogre.SN_SUGAR]
                                if t0 == 0 then
                                    a0 = ctx
                                    a1 = idx
                                    invoke advise.find_single_entry_prev_insn
                                    if r0 >=s 0 then
                                        a0 := r0
                                        invoke core.stmt_ptr
                                        stmt1 = r0
                                        t0 = mem64[stmt1 + kyogre.SN_SUGAR]
                                        if t0 == 0 then
                                            t0 = mem64[stmt1 + kyogre.SN_ARG1]
                                            t1 = mem64[stmt2 + kyogre.SN_ARG1]
                                            if t0 ~= 0 then
                                                if t1 ~= 0 then
                                                    mem64[stack + frame.ins1] = t0
                                                    mem64[stack + frame.ins2] = t1
                                                    t0 = 0
                                                    mem64[stack + frame.ok] = t0

                                                    // Case 1 (post-index): ins1 = mem, ins2 = base bump
                                                    t0 = mem64[stack + frame.ins1]
                                                    a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                    invoke a64_is_basic_mem_mnem
                                                    if r0 ~= 0 then
                                                        t0 = mem64[stack + frame.ins1]
                                                        t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                        if t1 == 2 then
                                                            a0 = stmt2
                                                            a1 = mem64[stack + frame.ins2]
                                                            invoke a64_extract_base_bump
                                                            if r0 ~= 0 then
                                                                mem64[stack + frame.bnum] = a1
                                                                mem64[stack + frame.mem_st] = stmt1
                                                                t0 = mem64[stack + frame.ins1]
                                                                mem64[stack + frame.mem_ins] = t0
                                                                t0 = 1
                                                                mem64[stack + frame.ok] = t0
                                                            end
                                                        end
                                                    end

                                                    // Case 2 (pre-index): ins1 = base bump, ins2 = mem
                                                    t0 = mem64[stack + frame.ok]
                                                    if t0 == 0 then
                                                        t0 = mem64[stack + frame.ins2]
                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                        invoke a64_is_basic_mem_mnem
                                                        if r0 ~= 0 then
                                                            t0 = mem64[stack + frame.ins2]
                                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                            if t1 == 2 then
                                                                a0 = stmt1
                                                                a1 = mem64[stack + frame.ins1]
                                                                invoke a64_extract_base_bump
                                                                if r0 ~= 0 then
                                                                    mem64[stack + frame.bnum] = a1
                                                                    mem64[stack + frame.mem_st] = stmt2
                                                                    t0 = mem64[stack + frame.ins2]
                                                                    mem64[stack + frame.mem_ins] = t0
                                                                    t0 = 1
                                                                    mem64[stack + frame.ok] = t0
                                                                end
                                                            end
                                                        end
                                                    end

                                                    t0 = mem64[stack + frame.ok]
                                                    if t0 ~= 0 then
                                                        t0 = 0
                                                        mem64[stack + frame.ok] = t0
                                                        t0 = mem64[stack + frame.mem_ins]
                                                        t0 += a64_enc.AI_OPS
                                                        t1 = mem64[t0 + a64_enc.AO_KIND]
                                                        if t1 == a64_enc.AOP_REG then
                                                            t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                            if t1 == a64_enc.AOP_MEM then
                                                                t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                if t1 == 0 then
                                                                    t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                    a0 = mem64[stack + frame.bnum]
                                                                    if t1 == a0 then
                                                                        t1 = 1
                                                                        if a0 ~= 31 then
                                                                            a1 = mem64[t0 + a64_enc.AO_A]
                                                                            if a1 == a64_enc.RCLS_X then
                                                                                a2 = mem64[t0 + a64_enc.AO_B]
                                                                                if a2 == a0 then
                                                                                    t1 = 0
                                                                                end
                                                                            else
                                                                                if a1 == a64_enc.RCLS_W then
                                                                                    a2 = mem64[t0 + a64_enc.AO_B]
                                                                                    if a2 == a0 then
                                                                                        t1 = 0
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                        if t1 ~= 0 then
                                                                            a1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_E]
                                                                            if a1 == 0 then
                                                                                t0 = 1
                                                                                mem64[stack + frame.ok] = t0
                                                                            else
                                                                                a0 = mem64[stack + frame.mem_st]
                                                                                invoke advise.eval_pure_i64
                                                                                if r1 ~= 0 then
                                                                                    if r0 == 0 then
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

                                                    t0 = mem64[stack + frame.ok]
                                                    if t0 ~= 0 then
                                                        a0 = mem64[stmt1 + kyogre.SN_FILE]
                                                        a1 = mem64[stmt1 + kyogre.SN_LINE]
                                                        addr.near @a2, d_r_imem
                                                        invoke advise.is_suppressed_at
                                                        if r0 == 0 then
                                                            invoke advise.sb_begin
                                                            mem64[stack + frame.sbp] = r0
                                                            addr.near @a0, d_s_im_m1
                                                            invoke advise.sb_cstr
                                                            t0 = mem64[stack + frame.mem_ins]
                                                            a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                            invoke advise.sb_cstr
                                                            addr.near @a0, d_s_im_m2
                                                            invoke advise.sb_cstr
                                                            a0 = mem64[stack + frame.sbp]
                                                            invoke advise.sb_end
                                                            addr_stack @a1, frame.fd
                                                            addr.near @t0, d_r_imem
                                                            mem64[a1 + advise.FD_RULE] = t0
                                                            t0 = mem64[stmt1 + kyogre.SN_FILE]
                                                            mem64[a1 + advise.FD_FILE] = t0
                                                            t0 = mem64[stmt1 + kyogre.SN_LINE]
                                                            mem64[a1 + advise.FD_LINE] = t0
                                                            mem64[a1 + advise.FD_MSG] = r0
                                                            addr.near @t0, d_s_im_act
                                                            mem64[a1 + advise.FD_ACT] = t0
                                                            addr.near @t0, d_s_im_can
                                                            mem64[a1 + advise.FD_CAN] = t0
                                                            addr.near @t0, d_s_im_evs
                                                            mem64[a1 + advise.FD_EVS] = t0
                                                            addr.near @t0, d_s_pm_cs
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
                            idx += 1
                        end
                    end
                end
            end
        end
        ret
    end
d_r_imem:   byte "indexed-memory", 0
d_s_im_m1:  byte "Pointer update and `", 0
d_s_im_m2:  byte "` can be folded into pre/post-indexed addressing to save 1 instruction (4 bytes here) if fault-time base state is not relied on.", 0
d_s_im_act: byte "ldr/str + add/sub base (8 bytes)", 0
d_s_im_can: byte "pre/post-indexed ldr/str (4 bytes, code-size choice)", 0
d_s_im_evs: byte "single-entry base update + zero-offset access within imm9 [-256, 255]", 0

// check_tail_call(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_tail_call:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, pidx @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pst: u64, tgt: u64, found: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_INTENT
            if t0 ~= 0 then
                addr.near @a0, d_r_tcall
                invoke advise.is_rule_hidden
                if r0 == 0 then
                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    cfg = mem64[ctx + advise.AC_CFG]
                    idx = 1
                    while idx <s stmt_len do
                        a0 = idx
                        invoke core.stmt_ptr
                        t0 = mem64[r0 + kyogre.SN_KIND]
                        if t0 == kyogre.STMT_INSN then
                            t0 = mem64[r0 + kyogre.SN_SUGAR]
                            if t0 == 0 then
                                t0 = idx
                                t1 = advise.CF_SIZE
                                t0 *= t1
                                t0 += cfg
                                t1 = mem64[t0 + advise.CF_META]
                                t1 &= advise.CFM_RET
                                if t1 ~= 0 then
                                    t1 = mem64[t0 + advise.CF_INBR]
                                    if t1 == 0 then
                                        // Walk backward across anchors/private labels to find immediately preceding insn
                                        pidx = idx
                                        t0 = 0
                                        mem64[stack + frame.found] = t0
                                        while pidx ~= 0 do
                                            pidx -= 1
                                            a0 = pidx
                                            invoke core.stmt_ptr
                                            mem64[stack + frame.pst] = r0
                                            t0 = mem64[r0 + kyogre.SN_KIND]
                                            if t0 == kyogre.STMT_INSN then
                                                t0 = 1
                                                mem64[stack + frame.found] = t0
                                                break
                                            end
                                            if t0 ~= kyogre.STMT_ANCHOR then
                                                if t0 ~= 0 then
                                                    break
                                                end
                                                a0 = mem64[r0 + kyogre.SN_ARG1]
                                                if a0 <s 0 then
                                                    break
                                                end
                                                invoke core.sym_ptr
                                                t0 = mem64[r0 + kyogre.SM_KIND]
                                                if t0 ~= kyogre.SYM_PRIVATE_LABEL then
                                                    break
                                                end
                                                t0 = pidx
                                                t1 = advise.CF_SIZE
                                                t0 *= t1
                                                t0 += cfg
                                                t1 = mem64[t0 + advise.CF_INBR]
                                                if t1 ~= 0 then
                                                    break
                                                end
                                            end
                                        end
                                        t0 = mem64[stack + frame.found]
                                        if t0 ~= 0 then
                                            t0 = mem64[stack + frame.pst]
                                            t1 = mem64[t0 + kyogre.SN_SUGAR]
                                            if t1 == 0 then
                                                t0 = pidx
                                                t1 = advise.CF_SIZE
                                                t0 *= t1
                                                t0 += cfg
                                                t1 = mem64[t0 + advise.CF_META]
                                                t1 &= advise.CFM_CALL
                                                if t1 ~= 0 then
                                                    t1 = mem64[t0 + advise.CF_BRTGT]
                                                    if t1 ~= 0 then
                                                        mem64[stack + frame.tgt] = t1
                                                        t0 = mem64[stack + frame.pst]
                                                        a0 = mem64[t0 + kyogre.SN_FILE]
                                                        a1 = mem64[t0 + kyogre.SN_LINE]
                                                        addr.near @a2, d_r_tcall
                                                        invoke advise.is_suppressed_at
                                                        if r0 == 0 then
                                                            invoke advise.sb_begin
                                                            mem64[stack + frame.sbp] = r0
                                                            t0 = mem64[state + kyogre.ST_ARCH]
                                                            if t0 == kyogre.ARCH_X86 then
                                                                addr.near @a0, d_s_tc_x1
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[stack + frame.tgt]
                                                                invoke advise.sb_target_expr
                                                                addr.near @a0, d_s_tc_x2
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[stack + frame.tgt]
                                                                invoke advise.sb_target_expr
                                                                addr.near @a0, d_s_tc_x3
                                                                invoke advise.sb_cstr
                                                            else
                                                                addr.near @a0, d_s_tc_a1
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[stack + frame.tgt]
                                                                invoke advise.sb_target_expr
                                                                addr.near @a0, d_s_tc_a2
                                                                invoke advise.sb_cstr
                                                                a0 = mem64[stack + frame.tgt]
                                                                invoke advise.sb_target_expr
                                                                addr.near @a0, d_s_tc_a3
                                                                invoke advise.sb_cstr
                                                            end
                                                            a0 = mem64[stack + frame.sbp]
                                                            invoke advise.sb_end
                                                            addr_stack @a1, frame.fd
                                                            addr.near @t0, d_r_tcall
                                                            mem64[a1 + advise.FD_RULE] = t0
                                                            t1 = mem64[stack + frame.pst]
                                                            t0 = mem64[t1 + kyogre.SN_FILE]
                                                            mem64[a1 + advise.FD_FILE] = t0
                                                            t0 = mem64[t1 + kyogre.SN_LINE]
                                                            mem64[a1 + advise.FD_LINE] = t0
                                                            mem64[a1 + advise.FD_MSG] = r0
                                                            addr.near @t0, d_s_tc_act
                                                            mem64[a1 + advise.FD_ACT] = t0
                                                            addr.near @t0, d_s_tc_can
                                                            mem64[a1 + advise.FD_CAN] = t0
                                                            addr.near @t0, d_s_tc_evs
                                                            mem64[a1 + advise.FD_EVS] = t0
                                                            addr.near @t0, d_s_tc_cs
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
                        idx += 1
                    end
                end
            end
        end
        ret
    end
d_r_tcall:  byte "tail-call", 0
d_s_tc_a1:  byte "`bl ", 0
d_s_tc_a2:  byte "` is immediately followed by `ret`. If `x30` holds the caller return address and ABI matches, `b ", 0
d_s_tc_a3:  byte "` saves 1 instruction (4 bytes here).", 0
d_s_tc_x1:  byte "`call ", 0
d_s_tc_x2:  byte "` is immediately followed by `ret`. If ABI and stack alignment match, `jmp ", 0
d_s_tc_x3:  byte "` avoids the return hop and saves `ret`.", 0
d_s_tc_act: byte "direct call + ret", 0
d_s_tc_can: byte "direct tail jump (requires compatible ABI)", 0
d_s_tc_evs: byte "direct call immediately precedes `ret` with no intervening label", 0
d_s_tc_cs:  byte "intent question: removes `ret` and return hop if ABI permits", 0

// check_leaf_frame(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_leaf_frame:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, scan_i @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(fn_name: u64, f0_idx: u64, f0: u64, f0_ins: u64, fsz: u64, finsns: u64, slim: u64, sk: u64, sk_ins: u64, nx: u64, ok: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_INTENT
            if t0 ~= 0 then
                addr.near @a0, d_r_lfr
                invoke advise.is_rule_hidden
                if r0 == 0 then
                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    cfg = mem64[ctx + advise.AC_CFG]
                    idx = 0
                    while idx <s stmt_len do
                        a0 = idx
                        invoke core.stmt_ptr
                        t0 = mem64[r0 + kyogre.SN_KIND]
                        if t0 == 0 then
                            a0 = mem64[r0 + kyogre.SN_ARG1]
                            if a0 >=s 0 then
                                invoke core.sym_ptr
                                t0 = mem64[r0 + kyogre.SM_KIND]
                                if t0 == kyogre.SYM_LABEL then
                                    t0 = mem64[r0 + kyogre.SM_NAME]
                                    mem64[stack + frame.fn_name] = t0
                                    a0 = idx
                                    a0 += 1
                                    invoke advise_rules.next_insn_idx
                                    if r0 >=s 0 then
                                        mem64[stack + frame.f0_idx] = r0
                                        a0 := r0
                                        invoke core.stmt_ptr
                                        mem64[stack + frame.f0] = r0
                                        t0 = mem64[r0 + kyogre.SN_BITS]
                                        if t0 == 64 then
                                            t0 = mem64[r0 + kyogre.SN_SUGAR]
                                            if t0 == 0 then
                                                t0 = mem64[r0 + kyogre.SN_ARG1]
                                                if t0 ~= 0 then
                                                    mem64[stack + frame.f0_ins] = t0
                                                    t1 = mem64[state + kyogre.ST_ARCH]
                                                    if t1 == kyogre.ARCH_AARCH64 then
                                                        // ---- AArch64: stp x29, x30, [sp, #-N]! ... ldp x29, x30, [sp], #N; ret ----
                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                        addr.near @a1, advise.m_stp
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t0 = mem64[stack + frame.f0_ins]
                                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                            if t1 == 3 then
                                                                t0 += a64_enc.AI_OPS
                                                                t1 = 0
                                                                a0 = mem64[t0 + a64_enc.AO_KIND]
                                                                if a0 == a64_enc.AOP_REG then
                                                                    a0 = mem64[t0 + a64_enc.AO_A]
                                                                    if a0 == a64_enc.RCLS_X then
                                                                        a0 = mem64[t0 + a64_enc.AO_B]
                                                                        if a0 == 29 then
                                                                            a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                            if a0 == a64_enc.AOP_REG then
                                                                                a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                                if a0 == a64_enc.RCLS_X then
                                                                                    a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                    if a0 == 30 then
                                                                                        a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                                                        if a0 == a64_enc.AOP_MEM then
                                                                                            a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_A]
                                                                                            if a0 == a64_enc.AMEM_PRE then
                                                                                                a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
                                                                                                if a0 == 31 then
                                                                                                    t1 = 1
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                                if t1 ~= 0 then
                                                                    a0 = mem64[stack + frame.f0]
                                                                    a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
                                                                    invoke advise.eval_pure_i64
                                                                    if r1 ~= 0 then
                                                                        r0 = -r0
                                                                        if r0 >s 0 then
                                                                            mem64[stack + frame.fsz] = r0
                                                                            scan_i = mem64[stack + frame.f0_idx]
                                                                            scan_i += 1
                                                                            t0 = 2
                                                                            mem64[stack + frame.finsns] = t0
                                                                            // Optional `mov x29, sp`
                                                                            a0 = scan_i
                                                                            invoke advise_rules.next_insn_idx
                                                                            if r0 >=s 0 then
                                                                                mem64[stack + frame.nx] = r0
                                                                                a1 = r0
                                                                                a0 = ctx
                                                                                invoke advise.find_single_entry_prev_insn
                                                                                t0 = mem64[stack + frame.f0_idx]
                                                                                if r0 == t0 then
                                                                                    a0 = mem64[stack + frame.nx]
                                                                                    invoke core.stmt_ptr
                                                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                    if t0 ~= 0 then
                                                                                        mem64[stack + frame.sk_ins] = t0
                                                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                        addr.near @a1, advise.m_mov
                                                                                        invoke sys.streq
                                                                                        if r0 ~= 0 then
                                                                                            t0 = mem64[stack + frame.sk_ins]
                                                                                            t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                                            if t1 == 2 then
                                                                                                t0 += a64_enc.AI_OPS
                                                                                                t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                                                if t1 == a64_enc.AOP_REG then
                                                                                                    t1 = mem64[t0 + a64_enc.AO_A]
                                                                                                    if t1 == a64_enc.RCLS_X then
                                                                                                        t1 = mem64[t0 + a64_enc.AO_B]
                                                                                                        if t1 == 29 then
                                                                                                            t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                                                            if t1 == a64_enc.AOP_REG then
                                                                                                                t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                                                                if t1 == a64_enc.RCLS_SP then
                                                                                                                    scan_i = mem64[stack + frame.nx]
                                                                                                                    scan_i += 1
                                                                                                                    t0 = 3
                                                                                                                    mem64[stack + frame.finsns] = t0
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

                                                                            t0 = scan_i
                                                                            t0 += 48
                                                                            if t0 >u stmt_len then
                                                                                t0 = stmt_len
                                                                            end
                                                                            mem64[stack + frame.slim] = t0
                                                                            t0 = 0
                                                                            mem64[stack + frame.ok] = t0
                                                                            t1 = mem64[stack + frame.slim]
                                                                            while scan_i <s t1 do
                                                                                a0 = scan_i
                                                                                invoke core.stmt_ptr
                                                                                mem64[stack + frame.sk] = r0
                                                                                t0 = mem64[r0 + kyogre.SN_KIND]
                                                                                if t0 == kyogre.STMT_ANCHOR then
                                                                                    // skip
                                                                                else
                                                                                    if t0 == 0 then
                                                                                        a0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                        if a0 <s 0 then
                                                                                            break
                                                                                        end
                                                                                        invoke core.sym_ptr
                                                                                        t0 = mem64[r0 + kyogre.SM_KIND]
                                                                                        if t0 == 0 then
                                                                                            break
                                                                                        end
                                                                                    else
                                                                                        if t0 ~= kyogre.STMT_INSN then
                                                                                            break
                                                                                        end
                                                                                        t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                        if t0 == 0 then
                                                                                            break
                                                                                        end
                                                                                        mem64[stack + frame.sk_ins] = t0
                                                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                        addr.near @a1, advise.m_ldp
                                                                                        invoke sys.streq
                                                                                        t1 = 0
                                                                                        if r0 ~= 0 then
                                                                                            t0 = mem64[stack + frame.sk_ins]
                                                                                            a0 = mem64[t0 + a64_enc.AI_NOPS]
                                                                                            if a0 == 3 then
                                                                                                t0 += a64_enc.AI_OPS
                                                                                                a0 = mem64[t0 + a64_enc.AO_KIND]
                                                                                                if a0 == a64_enc.AOP_REG then
                                                                                                    a0 = mem64[t0 + a64_enc.AO_A]
                                                                                                    if a0 == a64_enc.RCLS_X then
                                                                                                        a0 = mem64[t0 + a64_enc.AO_B]
                                                                                                        if a0 == 29 then
                                                                                                            a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                                                            if a0 == a64_enc.AOP_REG then
                                                                                                                a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                                                                if a0 == a64_enc.RCLS_X then
                                                                                                                    a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                                                    if a0 == 30 then
                                                                                                                        a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                                                                                        if a0 == a64_enc.AOP_MEM then
                                                                                                                            a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_A]
                                                                                                                            if a0 == a64_enc.AMEM_POST then
                                                                                                                                a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_B]
                                                                                                                                if a0 == 31 then
                                                                                                                                    t1 = 1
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
                                                                                        if t1 ~= 0 then
                                                                                            a0 = mem64[stack + frame.sk]
                                                                                            a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
                                                                                            invoke advise.eval_pure_i64
                                                                                            if r1 ~= 0 then
                                                                                                t0 = mem64[stack + frame.fsz]
                                                                                                if r0 == t0 then
                                                                                                    a0 = scan_i
                                                                                                    a0 += 1
                                                                                                    invoke advise_rules.next_insn_idx
                                                                                                    if r0 >=s 0 then
                                                                                                        t0 = r0
                                                                                                        t1 = advise.CF_SIZE
                                                                                                        t0 *= t1
                                                                                                        t0 += cfg
                                                                                                        t1 = mem64[t0 + advise.CF_META]
                                                                                                        t1 &= advise.CFM_RET
                                                                                                        if t1 ~= 0 then
                                                                                                            a1 = r0
                                                                                                            a0 = ctx
                                                                                                            invoke advise.find_single_entry_prev_insn
                                                                                                            if r0 == scan_i then
                                                                                                                t0 = 1
                                                                                                                mem64[stack + frame.ok] = t0
                                                                                                            end
                                                                                                        end
                                                                                                    end
                                                                                                end
                                                                                            end
                                                                                            break
                                                                                        end
                                                                                        // body instruction check
                                                                                        t0 = scan_i
                                                                                        t1 = advise.CF_SIZE
                                                                                        t0 *= t1
                                                                                        t0 += cfg
                                                                                        t1 = mem64[t0 + advise.CF_META]
                                                                                        a0 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
                                                                                        t1 &= a0
                                                                                        if t1 ~= 0 then
                                                                                            break
                                                                                        end
                                                                                        t1 = mem64[t0 + advise.CF_RREGS]
                                                                                        a0 = mem64[t0 + advise.CF_WREGS]
                                                                                        t1 |= a0
                                                                                        movi @a0, (1 << 29) | (1 << 30) | (1 << 31)
                                                                                        t1 &= a0
                                                                                        if t1 ~= 0 then
                                                                                            break
                                                                                        end
                                                                                    end
                                                                                end
                                                                                scan_i += 1
                                                                                t1 = mem64[stack + frame.slim]
                                                                            end
                                                                            t0 = mem64[stack + frame.ok]
                                                                            if t0 ~= 0 then
                                                                                t1 = mem64[stack + frame.f0]
                                                                                a0 = mem64[t1 + kyogre.SN_FILE]
                                                                                a1 = mem64[t1 + kyogre.SN_LINE]
                                                                                addr.near @a2, d_r_lfr
                                                                                invoke advise.is_suppressed_at
                                                                                if r0 == 0 then
                                                                                    invoke advise.sb_begin
                                                                                    mem64[stack + frame.sbp] = r0
                                                                                    addr.near @a0, d_s_lf_m1
                                                                                    invoke advise.sb_cstr
                                                                                    a0 = mem64[stack + frame.fn_name]
                                                                                    invoke advise.sb_cstr
                                                                                    addr.near @a0, d_s_lf_a2
                                                                                    invoke advise.sb_cstr
                                                                                    a0 = mem64[stack + frame.finsns]
                                                                                    invoke advise.sb_u64
                                                                                    addr.near @a0, d_s_lf_a3
                                                                                    invoke advise.sb_cstr
                                                                                    a0 = mem64[stack + frame.sbp]
                                                                                    invoke advise.sb_end
                                                                                    addr_stack @a1, frame.fd
                                                                                    addr.near @t0, d_r_lfr
                                                                                    mem64[a1 + advise.FD_RULE] = t0
                                                                                    t1 = mem64[stack + frame.f0]
                                                                                    t0 = mem64[t1 + kyogre.SN_FILE]
                                                                                    mem64[a1 + advise.FD_FILE] = t0
                                                                                    t0 = mem64[t1 + kyogre.SN_LINE]
                                                                                    mem64[a1 + advise.FD_LINE] = t0
                                                                                    mem64[a1 + advise.FD_MSG] = r0
                                                                                    addr.near @t0, d_s_lf_act
                                                                                    mem64[a1 + advise.FD_ACT] = t0
                                                                                    addr.near @t0, d_s_lf_can
                                                                                    mem64[a1 + advise.FD_CAN] = t0
                                                                                    addr.near @t0, d_s_lf_evs
                                                                                    mem64[a1 + advise.FD_EVS] = t0
                                                                                    addr.near @t0, d_s_lf_cs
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
                                                    else
                                                        // ---- x86-64: push rbp; mov rbp, rsp ... pop rbp; ret ----
                                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                        addr.near @a1, advise.xm_push
                                                        invoke sys.streq
                                                        if r0 ~= 0 then
                                                            t0 = mem64[stack + frame.f0_ins]
                                                            t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                            if t1 == 1 then
                                                                t0 += x86_enc.XI_OPS
                                                                t1 = mem64[t0 + x86_enc.XO_KIND]
                                                                if t1 == x86_enc.XOP_REG then
                                                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                                    if t1 == x86_enc.XR_GP64 then
                                                                        t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                        if t1 == 5 then
                                                                            a0 = mem64[stack + frame.f0_idx]
                                                                            a0 += 1
                                                                            invoke advise_rules.next_insn_idx
                                                                            if r0 >=s 0 then
                                                                                scan_i = r0
                                                                                a1 = r0
                                                                                a0 = ctx
                                                                                invoke advise.find_single_entry_prev_insn
                                                                                t0 = mem64[stack + frame.f0_idx]
                                                                                if r0 == t0 then
                                                                                    a0 = scan_i
                                                                                    invoke core.stmt_ptr
                                                                                    t0 = mem64[r0 + kyogre.SN_SUGAR]
                                                                                    if t0 == 0 then
                                                                                        t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                        if t0 ~= 0 then
                                                                                            mem64[stack + frame.sk_ins] = t0
                                                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                                            addr.near @a1, advise.m_mov
                                                                                            invoke sys.streq
                                                                                            if r0 ~= 0 then
                                                                                                t0 = mem64[stack + frame.sk_ins]
                                                                                                t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                                                                if t1 == 2 then
                                                                                                    t0 += x86_enc.XI_OPS
                                                                                                    t1 = 0
                                                                                                    a0 = mem64[t0 + x86_enc.XO_KIND]
                                                                                                    if a0 == x86_enc.XOP_REG then
                                                                                                        a0 = mem64[t0 + x86_enc.XO_RCLS]
                                                                                                        if a0 == x86_enc.XR_GP64 then
                                                                                                            a0 = mem64[t0 + x86_enc.XO_RNUM]
                                                                                                            if a0 == 5 then
                                                                                                                a0 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                                                                                if a0 == x86_enc.XOP_REG then
                                                                                                                    a0 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RCLS]
                                                                                                                    if a0 == x86_enc.XR_GP64 then
                                                                                                                        a0 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_RNUM]
                                                                                                                        if a0 == 4 then
                                                                                                                            t1 = 1
                                                                                                                        end
                                                                                                                    end
                                                                                                                end
                                                                                                            end
                                                                                                        end
                                                                                                    end
                                                                                                    if t1 ~= 0 then
                                                                                                        scan_i += 1
                                                                                                        t0 = scan_i
                                                                                                        t0 += 48
                                                                                                        if t0 >u stmt_len then
                                                                                                            t0 = stmt_len
                                                                                                        end
                                                                                                        mem64[stack + frame.slim] = t0
                                                                                                        t0 = 0
                                                                                                        mem64[stack + frame.ok] = t0
                                                                                                        t1 = mem64[stack + frame.slim]
                                                                                                        while scan_i <s t1 do
                                                                                                            a0 = scan_i
                                                                                                            invoke core.stmt_ptr
                                                                                                            mem64[stack + frame.sk] = r0
                                                                                                            t0 = mem64[r0 + kyogre.SN_KIND]
                                                                                                            if t0 == kyogre.STMT_ANCHOR then
                                                                                                                // skip
                                                                                                            else
                                                                                                                if t0 == 0 then
                                                                                                                    a0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                                                    if a0 <s 0 then
                                                                                                                        break
                                                                                                                    end
                                                                                                                    invoke core.sym_ptr
                                                                                                                    t0 = mem64[r0 + kyogre.SM_KIND]
                                                                                                                    if t0 == 0 then
                                                                                                                        break
                                                                                                                    end
                                                                                                                else
                                                                                                                    if t0 ~= kyogre.STMT_INSN then
                                                                                                                        break
                                                                                                                    end
                                                                                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                                                                                    if t0 == 0 then
                                                                                                                        break
                                                                                                                    end
                                                                                                                    mem64[stack + frame.sk_ins] = t0
                                                                                                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                                                                    addr.near @a1, advise.xm_pop
                                                                                                                    invoke sys.streq
                                                                                                                    t1 = 0
                                                                                                                    if r0 ~= 0 then
                                                                                                                        t0 = mem64[stack + frame.sk_ins]
                                                                                                                        a0 = mem64[t0 + x86_enc.XI_NOPS]
                                                                                                                        if a0 == 1 then
                                                                                                                            t0 += x86_enc.XI_OPS
                                                                                                                            a0 = mem64[t0 + x86_enc.XO_KIND]
                                                                                                                            if a0 == x86_enc.XOP_REG then
                                                                                                                                a0 = mem64[t0 + x86_enc.XO_RCLS]
                                                                                                                                if a0 == x86_enc.XR_GP64 then
                                                                                                                                    a0 = mem64[t0 + x86_enc.XO_RNUM]
                                                                                                                                    if a0 == 5 then
                                                                                                                                        t1 = 1
                                                                                                                                    end
                                                                                                                                end
                                                                                                                            end
                                                                                                                        end
                                                                                                                    end
                                                                                                                    if t1 ~= 0 then
                                                                                                                        a0 = scan_i
                                                                                                                        a0 += 1
                                                                                                                        invoke advise_rules.next_insn_idx
                                                                                                                        if r0 >=s 0 then
                                                                                                                            t0 = r0
                                                                                                                            t1 = advise.CF_SIZE
                                                                                                                            t0 *= t1
                                                                                                                            t0 += cfg
                                                                                                                            t1 = mem64[t0 + advise.CF_META]
                                                                                                                            t1 &= advise.CFM_RET
                                                                                                                            if t1 ~= 0 then
                                                                                                                                a1 = r0
                                                                                                                                a0 = ctx
                                                                                                                                invoke advise.find_single_entry_prev_insn
                                                                                                                                if r0 == scan_i then
                                                                                                                                    t0 = 1
                                                                                                                                    mem64[stack + frame.ok] = t0
                                                                                                                                end
                                                                                                                            end
                                                                                                                        end
                                                                                                                        break
                                                                                                                    end
                                                                                                                    t0 = scan_i
                                                                                                                    t1 = advise.CF_SIZE
                                                                                                                    t0 *= t1
                                                                                                                    t0 += cfg
                                                                                                                    t1 = mem64[t0 + advise.CF_META]
                                                                                                                    a0 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
                                                                                                                    t1 &= a0
                                                                                                                    if t1 ~= 0 then
                                                                                                                        break
                                                                                                                    end
                                                                                                                    t1 = mem64[t0 + advise.CF_RREGS]
                                                                                                                    a0 = mem64[t0 + advise.CF_WREGS]
                                                                                                                    t1 |= a0
                                                                                                                    t1 &= (1 << 4) | (1 << 5)
                                                                                                                    if t1 ~= 0 then
                                                                                                                        break
                                                                                                                    end
                                                                                                                end
                                                                                                            end
                                                                                                            scan_i += 1
                                                                                                            t1 = mem64[stack + frame.slim]
                                                                                                        end
                                                                                                        t0 = mem64[stack + frame.ok]
                                                                                                        if t0 ~= 0 then
                                                                                                            t1 = mem64[stack + frame.f0]
                                                                                                            a0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                            a1 = mem64[t1 + kyogre.SN_LINE]
                                                                                                            addr.near @a2, d_r_lfr
                                                                                                            invoke advise.is_suppressed_at
                                                                                                            if r0 == 0 then
                                                                                                                invoke advise.sb_begin
                                                                                                                mem64[stack + frame.sbp] = r0
                                                                                                                addr.near @a0, d_s_lf_m1
                                                                                                                invoke advise.sb_cstr
                                                                                                                a0 = mem64[stack + frame.fn_name]
                                                                                                                invoke advise.sb_cstr
                                                                                                                addr.near @a0, d_s_lf_x2
                                                                                                                invoke advise.sb_cstr
                                                                                                                a0 = mem64[stack + frame.sbp]
                                                                                                                invoke advise.sb_end
                                                                                                                addr_stack @a1, frame.fd
                                                                                                                addr.near @t0, d_r_lfr
                                                                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                                                                t1 = mem64[stack + frame.f0]
                                                                                                                t0 = mem64[t1 + kyogre.SN_FILE]
                                                                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                                                                t0 = mem64[t1 + kyogre.SN_LINE]
                                                                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                                                                mem64[a1 + advise.FD_MSG] = r0
                                                                                                                addr.near @t0, d_s_lf_act
                                                                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                                                                addr.near @t0, d_s_lf_can
                                                                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                                                                addr.near @t0, d_s_lf_evs
                                                                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                                                                addr.near @t0, d_s_lf_cs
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
                        idx += 1
                    end
                end
            end
        end
        ret
    end
d_r_lfr:    byte "leaf-frame", 0
d_s_lf_m1:  byte "Leaf function `", 0
d_s_lf_a2:  byte "` saves `x29`/`x30` without making calls or using the stack frame. Omitting it saves ", 0
d_s_lf_a3:  byte " instructions if unwinding is not required.", 0
d_s_lf_x2:  byte "` sets up `rbp` without making calls or touching the stack frame. Omitting prologue/epilogue saves 3 instructions if unwinding is not required.", 0
d_s_lf_act: byte "leaf function frame prologue/epilogue", 0
d_s_lf_can: byte "omit leaf frame setup/teardown if ABI/unwinding allows", 0
d_s_lf_evs: byte "bounded scan found no calls, syscalls, or frame/stack register uses", 0
d_s_lf_cs:  byte "intent question: removes leaf frame instructions if unwinding allows", 0

// ============================================================================
// Batch 3 Intent Loop Rules: loop-backedge, accumulator-chain, vectorization
// ============================================================================

// is_simple_loop_region(arg0=AdviseCtx*, arg1=head, arg2=backedge, arg3=max_insns, arg4=allow_internal_br) -> ret0=1/0
align 4
is_simple_loop_region:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let cfg @ abi.s0, k @ abi.s1, backedge @ abi.s2, max_ins @ abi.s3, icnt @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(allow_br: u64, ok: u64), align 16
            t0 = 0
            mem64[stack + frame.ok] = t0
            if a1 <u a2 then
                cfg = mem64[a0 + advise.AC_CFG]
                k = a1
                backedge = a2
                max_ins = a3
                mem64[stack + frame.allow_br] = a4
                icnt = 0
                t0 = 1
                mem64[stack + frame.ok] = t0
                while k <=u backedge do
                    a0 = k
                    invoke core.stmt_ptr
                    t0 = mem64[r0 + kyogre.SN_KIND]
                    if t0 ~= 0 then
                        if t0 ~= kyogre.STMT_ANCHOR then
                            if t0 ~= kyogre.STMT_INSN then
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                break
                            end
                            icnt += 1
                            if icnt >s max_ins then
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                break
                            end
                            t0 = k
                            t1 = advise.CF_SIZE
                            t0 *= t1
                            t0 += cfg
                            t0 = mem64[t0 + advise.CF_META]
                            t1 = advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
                            t1 &= t0
                            if t1 ~= 0 then
                                t0 = 0
                                mem64[stack + frame.ok] = t0
                                break
                            end
                            if k <u backedge then
                                t1 = mem64[stack + frame.allow_br]
                                if t1 == 0 then
                                    t1 = t0
                                    t1 &= advise.CFM_UNCOND | advise.CFM_COND
                                    if t1 ~= 0 then
                                        t0 = 0
                                        mem64[stack + frame.ok] = t0
                                        break
                                    end
                                end
                            end
                        end
                    end
                    k += 1
                end
                t0 = mem64[stack + frame.ok]
                if t0 ~= 0 then
                    if icnt <s 2 then
                        t0 = 0
                        mem64[stack + frame.ok] = t0
                    end
                end
            end
            r0 = mem64[stack + frame.ok]
        end
        ret
    end

// check_loop_backedge(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_loop_backedge:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, st @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(h0: u64, br: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_INTENT
            if t0 ~= 0 then
                addr.near @a0, d_r_lbe
                invoke advise.is_rule_hidden
                if r0 == 0 then
                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    cfg = mem64[ctx + advise.AC_CFG]
                    idx = 0
                    while idx <s stmt_len do
                        a0 = idx
                        invoke core.stmt_ptr
                        st = r0
                        t0 = mem64[st + kyogre.SN_KIND]
                        if t0 == kyogre.STMT_INSN then
                            t0 = idx
                            t1 = advise.CF_SIZE
                            t0 *= t1
                            t0 += cfg
                            t1 = mem64[t0 + advise.CF_META]
                            t1 &= advise.CFM_UNCOND
                            if t1 ~= 0 then
                                a0 = mem64[t0 + advise.CF_SUCC0]
                                if a0 >=s 0 then
                                    if a0 <s idx then
                                        invoke advise_rules.next_insn_idx
                                        if r0 >=s 0 then
                                            if r0 <s idx then
                                                mem64[stack + frame.h0] = r0
                                                mem64[stack + frame.br] = r0
                                                t0 = r0
                                                t1 = advise.CF_SIZE
                                                t0 *= t1
                                                t0 += cfg
                                                t1 = mem64[t0 + advise.CF_META]
                                                t1 &= advise.CFM_COND
                                                if t1 == 0 then
                                                    a0 := r0
                                                    a0 += 1
                                                    invoke advise_rules.next_insn_idx
                                                    t1 = 0
                                                    if r0 >=s 0 then
                                                        if r0 <s idx then
                                                            mem64[stack + frame.br] = r0
                                                            t0 = r0
                                                            t1 = advise.CF_SIZE
                                                            t0 *= t1
                                                            t0 += cfg
                                                            t1 = mem64[t0 + advise.CF_META]
                                                            t1 &= advise.CFM_COND
                                                        end
                                                    end
                                                end
                                                if t1 ~= 0 then
                                                    t0 = mem64[stack + frame.br]
                                                    t1 = advise.CF_SIZE
                                                    t0 *= t1
                                                    t0 += cfg
                                                    t0 = mem64[t0 + advise.CF_SUCC1]
                                                    if t0 >s idx then
                                                        a0 = mem64[st + kyogre.SN_FILE]
                                                        a1 = mem64[st + kyogre.SN_LINE]
                                                        addr.near @a2, d_r_lbe
                                                        invoke advise.is_suppressed_at
                                                        if r0 == 0 then
                                                            a0 = mem64[stack + frame.h0]
                                                            invoke core.stmt_ptr
                                                            t0 = mem64[r0 + kyogre.SN_LINE]
                                                            mem64[stack + frame.br] = t0
                                                            invoke advise.sb_begin
                                                            mem64[stack + frame.sbp] = r0
                                                            addr.near @a0, d_s_lb_m1
                                                            invoke advise.sb_cstr
                                                            a0 = mem64[stack + frame.br]
                                                            invoke advise.sb_u64
                                                            addr.near @a0, d_s_lb_m2
                                                            invoke advise.sb_cstr
                                                            a0 = mem64[stack + frame.sbp]
                                                            invoke advise.sb_end
                                                            addr_stack @a1, frame.fd
                                                            addr.near @t0, d_r_lbe
                                                            mem64[a1 + advise.FD_RULE] = t0
                                                            t0 = mem64[st + kyogre.SN_FILE]
                                                            mem64[a1 + advise.FD_FILE] = t0
                                                            t0 = mem64[st + kyogre.SN_LINE]
                                                            mem64[a1 + advise.FD_LINE] = t0
                                                            mem64[a1 + advise.FD_MSG] = r0
                                                            addr.near @t0, d_s_lb_act
                                                            mem64[a1 + advise.FD_ACT] = t0
                                                            addr.near @t0, d_s_lb_can
                                                            mem64[a1 + advise.FD_CAN] = t0
                                                            addr.near @t0, d_s_lb_evs
                                                            mem64[a1 + advise.FD_EVS] = t0
                                                            addr.near @t0, d_s_lb_cs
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
                        idx += 1
                    end
                end
            end
        end
        ret
    end
d_r_lbe:    byte "loop-backedge", 0
d_s_lb_m1:  byte "Loop backedge jumps unconditionally back to the header test at line ", 0
d_s_lb_m2:  byte " (2 branches per iteration). Guarding entry and using a bottom-tested `repeat ... until` executes 1 branch per iteration.", 0
d_s_lb_act: byte "top-tested loop: header exit branch + unconditional backedge", 0
d_s_lb_can: byte "guarded bottom-tested loop (`if ... then repeat ... until ... end`)", 0
d_s_lb_evs: byte "unconditional backward branch targets a loop header whose exit test branches past this jump", 0
d_s_lb_cs:  byte "intent question: trades duplicated entry guard for 1 fewer branch per iteration", 0

// check_accumulator_chain(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_accumulator_chain:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, r0 @ abi.ret0
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, k @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(cnt_b: u64, op_b: u64, fst_b: u64, clob_m: u64, head: u64, ins: u64, mnem: u64, reg: u64, ok: u64, fs: u64, rcnt: u64, max_r: u64, sbp: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_INTENT
            if t0 ~= 0 then
                addr.near @a0, d_r_acc
                invoke advise.is_rule_hidden
                if r0 == 0 then
                    a0 = 768
                    invoke sys.alloc
                    mem64[stack + frame.cnt_b] = r0
                    t0 = r0
                    t0 += 256
                    mem64[stack + frame.op_b] = t0
                    t0 += 256
                    mem64[stack + frame.fst_b] = t0

                    stmt_len = mem64[state + kyogre.ST_STMT_LEN]
                    cfg = mem64[ctx + advise.AC_CFG]
                    idx = 0
                    while idx <s stmt_len do
                        a0 = idx
                        invoke core.stmt_ptr
                        t0 = mem64[r0 + kyogre.SN_KIND]
                        if t0 == kyogre.STMT_INSN then
                            t0 = idx
                            t1 = advise.CF_SIZE
                            t0 *= t1
                            t0 += cfg
                            a0 = mem64[t0 + advise.CF_META]
                            t1 = -1
                            a1 = a0
                            a1 &= advise.CFM_COND
                            if a1 ~= 0 then
                                a1 = mem64[t0 + advise.CF_SUCC1]
                                if a1 >=s 0 then
                                    if a1 <s idx then
                                        t1 = a1
                                    end
                                end
                            end
                            if t1 <s 0 then
                                a1 = a0
                                a1 &= advise.CFM_UNCOND
                                if a1 ~= 0 then
                                    a1 = mem64[t0 + advise.CF_SUCC0]
                                    if a1 >=s 0 then
                                        if a1 <s idx then
                                            t1 = a1
                                        end
                                    end
                                end
                            end
                            if t1 >=s 0 then
                                mem64[stack + frame.head] = t1
                                a0 = ctx
                                a1 = t1
                                a2 = idx
                                a3 = 32
                                a4 = 1
                                invoke is_simple_loop_region
                                if r0 ~= 0 then
                                    // Zero per-loop tracking arrays (96 qwords)
                                    t0 = mem64[stack + frame.cnt_b]
                                    t1 = 0
                                    a0 = 0
                                    while t1 <s 96 do
                                        mem64[t0 + t1 * 8] = a0
                                        t1 += 1
                                    end
                                    mem64[stack + frame.clob_m] = a0

                                    k = mem64[stack + frame.head]
                                    while k <s idx do
                                        a0 = k
                                        invoke core.stmt_ptr
                                        t0 = mem64[r0 + kyogre.SN_KIND]
                                        if t0 == kyogre.STMT_INSN then
                                            t0 = mem64[r0 + kyogre.SN_ARG1]
                                            if t0 ~= 0 then
                                                mem64[stack + frame.ins] = t0
                                                t1 = 0
                                                mem64[stack + frame.ok] = t1
                                                t1 = mem64[state + kyogre.ST_ARCH]
                                                if t1 == kyogre.ARCH_X86 then
                                                    a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                    mem64[stack + frame.mnem] = a0
                                                    addr.near @a1, advise.m_add
                                                    invoke sys.streq
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.d_xm_xor
                                                        invoke sys.streq
                                                    end
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.d_xm_or
                                                        invoke sys.streq
                                                    end
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.m_and
                                                        invoke sys.streq
                                                    end
                                                    if r0 ~= 0 then
                                                        t0 = mem64[stack + frame.ins]
                                                        t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                        if t1 == 2 then
                                                            t1 = mem64[t0 + x86_enc.XI_LOCK]
                                                            a0 = mem64[t0 + x86_enc.XI_REP]
                                                            t1 |= a0
                                                            a0 = mem64[t0 + x86_enc.XI_OSZ]
                                                            t1 |= a0
                                                            a0 = mem64[t0 + x86_enc.XI_ASZ]
                                                            t1 |= a0
                                                            if t1 == 0 then
                                                                t0 += x86_enc.XI_OPS
                                                                t1 = mem64[t0 + x86_enc.XO_KIND]
                                                                if t1 == x86_enc.XOP_REG then
                                                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                                    if t1 == x86_enc.XR_GP64 then
                                                                        t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                        if t1 ~= 4 then
                                                                            a0 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                                            if a0 == x86_enc.XOP_REG then
                                                                                mem64[stack + frame.reg] = t1
                                                                                t0 = 1
                                                                                mem64[stack + frame.ok] = t0
                                                                            else
                                                                                if a0 == x86_enc.XOP_MEM then
                                                                                    mem64[stack + frame.reg] = t1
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
                                                else
                                                    // AArch64: add/eor/orr/and xR, xR, xSrc (3 ops)
                                                    a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                    mem64[stack + frame.mnem] = a0
                                                    addr.near @a1, advise.m_add
                                                    invoke sys.streq
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.d_m_eor
                                                        invoke sys.streq
                                                    end
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.d_m_orr
                                                        invoke sys.streq
                                                    end
                                                    if r0 == 0 then
                                                        a0 = mem64[stack + frame.mnem]
                                                        addr.near @a1, advise.m_and
                                                        invoke sys.streq
                                                    end
                                                    if r0 ~= 0 then
                                                        t0 = mem64[stack + frame.ins]
                                                        t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                        if t1 == 3 then
                                                            t0 += a64_enc.AI_OPS
                                                            t1 = mem64[t0 + a64_enc.AO_KIND]
                                                            if t1 == a64_enc.AOP_REG then
                                                                t1 = mem64[t0 + a64_enc.AO_A]
                                                                if t1 == a64_enc.RCLS_X then
                                                                    t1 = mem64[t0 + a64_enc.AO_B]
                                                                    if t1 <=u 30 then
                                                                        a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                        if a0 == a64_enc.AOP_REG then
                                                                            a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_A]
                                                                            if a0 == a64_enc.RCLS_X then
                                                                                a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                if a0 == t1 then
                                                                                    a0 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                                                    if a0 == a64_enc.AOP_REG then
                                                                                        mem64[stack + frame.reg] = t1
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

                                                t0 = mem64[stack + frame.ok]
                                                if t0 ~= 0 then
                                                    // Record associative op mnem on reg
                                                    t0 = mem64[stack + frame.reg]
                                                    t1 = mem64[stack + frame.op_b]
                                                    a0 = mem64[t1 + t0 * 8]
                                                    if a0 == 0 then
                                                        a1 = mem64[stack + frame.mnem]
                                                        mem64[t1 + t0 * 8] = a1
                                                        t1 = mem64[stack + frame.fst_b]
                                                        mem64[t1 + t0 * 8] = k
                                                        t1 = mem64[stack + frame.cnt_b]
                                                        a0 = mem64[t1 + t0 * 8]
                                                        a0 += 1
                                                        mem64[t1 + t0 * 8] = a0
                                                    else
                                                        a1 = mem64[stack + frame.mnem]
                                                        invoke sys.streq
                                                        t0 = mem64[stack + frame.reg]
                                                        if r0 ~= 0 then
                                                            t1 = mem64[stack + frame.cnt_b]
                                                            a0 = mem64[t1 + t0 * 8]
                                                            a0 += 1
                                                            mem64[t1 + t0 * 8] = a0
                                                        else
                                                            addr.near @t1, advise.d_bit32_tbl
                                                            a0 = mem32[t1 + t0 * 4]
                                                            t1 = mem64[stack + frame.clob_m]
                                                            t1 |= a0
                                                            mem64[stack + frame.clob_m] = t1
                                                        end
                                                    end
                                                else
                                                    // Clobber check
                                                    t0 = k
                                                    t1 = advise.CF_SIZE
                                                    t0 *= t1
                                                    t0 += cfg
                                                    t0 = mem64[t0 + advise.CF_WREGS]
                                                    t1 = mem64[stack + frame.clob_m]
                                                    t1 |= t0
                                                    mem64[stack + frame.clob_m] = t1
                                                    t0 = mem64[state + kyogre.ST_ARCH]
                                                    if t0 == 0 then
                                                        t0 = mem64[stack + frame.ins]
                                                        t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                        if t1 ~= 0 then
                                                            t0 += x86_enc.XI_OPS
                                                            t1 = mem64[t0 + x86_enc.XO_KIND]
                                                            if t1 == x86_enc.XOP_REG then
                                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                                a0 = 0
                                                                if t1 == x86_enc.XR_GP64 then
                                                                    a0 = 1
                                                                else
                                                                    if t1 == x86_enc.XR_GP32 then
                                                                        a0 = 1
                                                                    else
                                                                        if t1 == x86_enc.XR_GP16 then
                                                                            a0 = 1
                                                                        else
                                                                            if t1 == x86_enc.XR_GP8 then
                                                                                a0 = 1
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                                if a0 ~= 0 then
                                                                    a0 = mem64[stack + frame.mnem]
                                                                    addr.near @a1, advise.m_cmp
                                                                    invoke sys.streq
                                                                    if r0 == 0 then
                                                                        a0 = mem64[stack + frame.mnem]
                                                                        addr.near @a1, advise.xm_test
                                                                        invoke sys.streq
                                                                    end
                                                                    if r0 == 0 then
                                                                        a0 = mem64[stack + frame.mnem]
                                                                        addr.near @a1, advise.xm_push
                                                                        invoke sys.streq
                                                                    end
                                                                    if r0 == 0 then
                                                                        t0 = mem64[stack + frame.ins]
                                                                        t0 += x86_enc.XI_OPS
                                                                        t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                        if t1 <u 16 then
                                                                            addr.near @a0, advise.d_bit32_tbl
                                                                            t0 = mem32[a0 + t1 * 4]
                                                                            t1 = mem64[stack + frame.clob_m]
                                                                            t1 |= t0
                                                                            mem64[stack + frame.clob_m] = t1
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    else
                                                        t0 = mem64[stack + frame.ins]
                                                        t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                        if t1 ~= 0 then
                                                            t0 += a64_enc.AI_OPS
                                                            t1 = mem64[t0 + a64_enc.AO_KIND]
                                                            if t1 == a64_enc.AOP_REG then
                                                                t1 = mem64[t0 + a64_enc.AO_A]
                                                                a0 = 0
                                                                if t1 == a64_enc.RCLS_X then
                                                                    a0 = 1
                                                                else
                                                                    if t1 == a64_enc.RCLS_W then
                                                                        a0 = 1
                                                                    end
                                                                end
                                                                if a0 ~= 0 then
                                                                    a0 = mem64[stack + frame.mnem]
                                                                    addr.near @a1, advise.d_m_movk
                                                                    invoke sys.streq
                                                                    if r0 ~= 0 then
                                                                        t0 = mem64[stack + frame.ins]
                                                                        t0 += a64_enc.AI_OPS
                                                                        t1 = mem64[t0 + a64_enc.AO_B]
                                                                        if t1 <u 31 then
                                                                            addr.near @a0, advise.d_bit32_tbl
                                                                            t0 = mem32[a0 + t1 * 4]
                                                                            t1 = mem64[stack + frame.clob_m]
                                                                            t1 |= t0
                                                                            mem64[stack + frame.clob_m] = t1
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                        k += 1
                                    end

                                    // Scan registers for primary accumulator chain
                                    t0 = mem64[state + kyogre.ST_ARCH]
                                    if t0 == kyogre.ARCH_X86 then
                                        t0 = 16
                                    else
                                        t0 = 31
                                    end
                                    mem64[stack + frame.max_r] = t0
                                    k = 0
                                    while k <s t0 do
                                        t1 = mem64[stack + frame.cnt_b]
                                        a0 = mem64[t1 + k * 8]
                                        if a0 >=s 2 then
                                            mem64[stack + frame.rcnt] = a0
                                            addr.near @t1, advise.d_bit32_tbl
                                            a0 = mem32[t1 + k * 4]
                                            t1 = mem64[stack + frame.clob_m]
                                            t1 &= a0
                                            if t1 == 0 then
                                                t1 = mem64[stack + frame.fst_b]
                                                a0 = mem64[t1 + k * 8]
                                                invoke core.stmt_ptr
                                                mem64[stack + frame.fs] = r0
                                                a0 = mem64[r0 + kyogre.SN_FILE]
                                                a1 = mem64[r0 + kyogre.SN_LINE]
                                                addr.near @a2, d_r_acc
                                                invoke advise.is_suppressed_at
                                                if r0 == 0 then
                                                    invoke advise.sb_begin
                                                    mem64[stack + frame.sbp] = r0
                                                    addr.near @a0, d_s_ac_m1
                                                    invoke advise.sb_cstr
                                                    t0 = mem64[state + kyogre.ST_ARCH]
                                                    if t0 == kyogre.ARCH_X86 then
                                                        a0 = k
                                                        invoke advise.x64_reg64_name
                                                        a0 := r0
                                                        invoke advise.sb_cstr
                                                    else
                                                        a0 = 'x'
                                                        invoke advise.sb_ch
                                                        a0 = k
                                                        invoke advise.sb_u64
                                                    end
                                                    addr.near @a0, d_s_ac_m2
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.rcnt]
                                                    invoke advise.sb_u64
                                                    addr.near @a0, d_s_ac_m3
                                                    invoke advise.sb_cstr
                                                    t1 = mem64[stack + frame.op_b]
                                                    a0 = mem64[t1 + k * 8]
                                                    invoke advise.sb_cstr
                                                    addr.near @a0, d_s_ac_m4
                                                    invoke advise.sb_cstr
                                                    a0 = mem64[stack + frame.sbp]
                                                    invoke advise.sb_end
                                                    addr_stack @a1, frame.fd
                                                    addr.near @t0, d_r_acc
                                                    mem64[a1 + advise.FD_RULE] = t0
                                                    t1 = mem64[stack + frame.fs]
                                                    t0 = mem64[t1 + kyogre.SN_FILE]
                                                    mem64[a1 + advise.FD_FILE] = t0
                                                    t0 = mem64[t1 + kyogre.SN_LINE]
                                                    mem64[a1 + advise.FD_LINE] = t0
                                                    mem64[a1 + advise.FD_MSG] = r0
                                                    addr.near @t0, d_s_ac_act
                                                    mem64[a1 + advise.FD_ACT] = t0
                                                    addr.near @t0, d_s_ac_can
                                                    mem64[a1 + advise.FD_CAN] = t0
                                                    addr.near @t0, d_s_ac_evs
                                                    mem64[a1 + advise.FD_EVS] = t0
                                                    addr.near @t0, d_s_ac_cs
                                                    mem64[a1 + advise.FD_CS] = t0
                                                    a0 = ctx
                                                    invoke advise.push_finding_rec
                                                    break
                                                end
                                            end
                                        end
                                        k += 1
                                        t0 = mem64[stack + frame.max_r]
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
d_r_acc:    byte "accumulator-chain", 0
d_s_ac_m1:  byte "Register `", 0
d_s_ac_m2:  byte "` carries a ", 0
d_s_ac_m3:  byte "-step serial `", 0
d_s_ac_m4:  byte "` dependency chain in this loop. Splitting across independent accumulators can expose ILP if spare registers are available.", 0
d_s_ac_act: byte "serial associative accumulator chain per iteration", 0
d_s_ac_can: byte "accumulate into 2+ independent registers and combine after the loop", 0
d_s_ac_evs: byte "call-free backward loop carries 2+ associative updates on one register without resetting it", 0
d_s_ac_cs:  byte "intent question: microarchitectural ILP vs. register pressure and code size", 0

// check_vectorization(arg0=AdviseCtx*) — Both architectures --intent
align 4
check_vectorization:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let ctx @ abi.s0, stmt_len @ abi.s1, cfg @ abi.s2, idx @ abi.s3, k @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(head: u64, has_mem: u64, has_pb: u64, has_cd: u64, mbases: u64, sk: u64, ins: u64, rnum: u64, immv: u64, fd: u8[64]), align 16
            ctx = a0
            t0 = mem64[state + kyogre.ST_ADV_FLAGS]
            t0 &= kyogre.ADVF_INTENT
            if t0 ~= 0 then
                addr.near @a0, d_r_vec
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
                            t0 = idx
                            t1 = advise.CF_SIZE
                            t0 *= t1
                            t0 += cfg
                            t1 = mem64[t0 + advise.CF_META]
                            t1 &= advise.CFM_COND
                            if t1 ~= 0 then
                                a1 = mem64[t0 + advise.CF_SUCC1]
                                if a1 >=s 0 then
                                    if a1 <s idx then
                                        mem64[stack + frame.head] = a1
                                        a0 = ctx
                                        a2 = idx
                                        a3 = 24
                                        a4 = 0
                                        invoke is_simple_loop_region
                                        if r0 ~= 0 then
                                            t0 = 0
                                            mem64[stack + frame.has_mem] = t0
                                            mem64[stack + frame.has_pb] = t0
                                            mem64[stack + frame.has_cd] = t0
                                            mem64[stack + frame.mbases] = t0

                                            // Pass 1: collect memory base regs & detect mem ops
                                            k = mem64[stack + frame.head]
                                            while k <s idx do
                                                a0 = k
                                                invoke core.stmt_ptr
                                                t0 = mem64[r0 + kyogre.SN_KIND]
                                                if t0 == kyogre.STMT_INSN then
                                                    t0 = mem64[r0 + kyogre.SN_ARG1]
                                                    if t0 ~= 0 then
                                                        t1 = mem64[state + kyogre.ST_ARCH]
                                                        if t1 == 0 then
                                                            a0 = mem64[t0 + x86_enc.XI_NOPS]
                                                            a1 = t0
                                                            a1 += x86_enc.XI_OPS
                                                            a2 = 0
                                                            while a2 <s a0 do
                                                                t1 = mem64[a1 + x86_enc.XO_KIND]
                                                                if t1 == x86_enc.XOP_MEM then
                                                                    t1 = 1
                                                                    mem64[stack + frame.has_mem] = t1
                                                                    t1 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                                                    if t1 ~= 0 then
                                                                        t1 = mem64[a1 + x86_enc.XO_BASE_NUM]
                                                                        if t1 <u 16 then
                                                                            addr.near @a3, advise.d_bit32_tbl
                                                                            t1 = mem32[a3 + t1 * 4]
                                                                            a4 = mem64[stack + frame.mbases]
                                                                            a4 |= t1
                                                                            mem64[stack + frame.mbases] = a4
                                                                        end
                                                                    end
                                                                end
                                                                a1 += x86_enc.XO_SIZE
                                                                a2 += 1
                                                            end
                                                        else
                                                            a0 = mem64[t0 + a64_enc.AI_NOPS]
                                                            a1 = t0
                                                            a1 += a64_enc.AI_OPS
                                                            a2 = 0
                                                            while a2 <s a0 do
                                                                t1 = mem64[a1 + a64_enc.AO_KIND]
                                                                if t1 == a64_enc.AOP_MEM then
                                                                    t1 = 1
                                                                    mem64[stack + frame.has_mem] = t1
                                                                    t1 = mem64[a1 + a64_enc.AO_B]
                                                                    if t1 <u 31 then
                                                                        addr.near @a3, advise.d_bit32_tbl
                                                                        t1 = mem32[a3 + t1 * 4]
                                                                        a4 = mem64[stack + frame.mbases]
                                                                        a4 |= t1
                                                                        mem64[stack + frame.mbases] = a4
                                                                        t1 = mem64[a1 + a64_enc.AO_A]
                                                                        if t1 ~= 0 then
                                                                            t1 = 1
                                                                            mem64[stack + frame.has_pb] = t1
                                                                        end
                                                                    end
                                                                end
                                                                a1 += a64_enc.AO_SIZE
                                                                a2 += 1
                                                            end
                                                        end
                                                    end
                                                end
                                                k += 1
                                            end

                                            // Pass 2: detect pointer bump (add base, 1..16) and counter decrement
                                            t0 = mem64[stack + frame.has_mem]
                                            if t0 ~= 0 then
                                                k = mem64[stack + frame.head]
                                                while k <s idx do
                                                    a0 = k
                                                    invoke core.stmt_ptr
                                                    mem64[stack + frame.sk] = r0
                                                    t0 = mem64[r0 + kyogre.SN_KIND]
                                                    if t0 == kyogre.STMT_INSN then
                                                        t0 = mem64[r0 + kyogre.SN_ARG1]
                                                        if t0 ~= 0 then
                                                            mem64[stack + frame.ins] = t0
                                                            t1 = mem64[state + kyogre.ST_ARCH]
                                                            if t1 == kyogre.ARCH_X86 then
                                                                a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                addr.near @a1, advise.d_xm_dec
                                                                invoke sys.streq
                                                                if r0 ~= 0 then
                                                                    t0 = mem64[stack + frame.ins]
                                                                    t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                                    if t1 == 1 then
                                                                        t0 += x86_enc.XI_OPS
                                                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                                                        if t1 == x86_enc.XOP_REG then
                                                                            t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                            if t1 <u 16 then
                                                                                addr.near @a0, advise.d_bit32_tbl
                                                                                t1 = mem32[a0 + t1 * 4]
                                                                                a0 = mem64[stack + frame.mbases]
                                                                                a0 &= t1
                                                                                if a0 == 0 then
                                                                                    t0 = 1
                                                                                    mem64[stack + frame.has_cd] = t0
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                else
                                                                    t0 = mem64[stack + frame.ins]
                                                                    t1 = mem64[t0 + x86_enc.XI_NOPS]
                                                                    if t1 == 2 then
                                                                        t0 += x86_enc.XI_OPS
                                                                        t1 = mem64[t0 + x86_enc.XO_KIND]
                                                                        if t1 == x86_enc.XOP_REG then
                                                                            t1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_KIND]
                                                                            if t1 == x86_enc.XOP_IMM then
                                                                                t1 = mem64[t0 + x86_enc.XO_RNUM]
                                                                                mem64[stack + frame.rnum] = t1
                                                                                a0 = mem64[stack + frame.sk]
                                                                                a1 = mem64[t0 + x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
                                                                                invoke advise.eval_pure_u32
                                                                                if r1 ~= 0 then
                                                                                    mem64[stack + frame.immv] = r0
                                                                                    t1 = mem64[stack + frame.rnum]
                                                                                    if t1 <u 16 then
                                                                                        addr.near @a0, advise.d_bit32_tbl
                                                                                        t1 = mem32[a0 + t1 * 4]
                                                                                    else
                                                                                        t1 = 0
                                                                                    end
                                                                                    a0 = mem64[stack + frame.mbases]
                                                                                    a0 &= t1
                                                                                    if a0 ~= 0 then
                                                                                        t0 = mem64[stack + frame.ins]
                                                                                        a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                                        addr.near @a1, advise.m_add
                                                                                        invoke sys.streq
                                                                                        if r0 ~= 0 then
                                                                                            t0 = mem64[stack + frame.immv]
                                                                                            if t0 >=u 1 then
                                                                                                if t0 <=u 16 then
                                                                                                    t0 = 1
                                                                                                    mem64[stack + frame.has_pb] = t0
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    else
                                                                                        t0 = mem64[stack + frame.immv]
                                                                                        if t0 == 1 then
                                                                                            t0 = mem64[stack + frame.ins]
                                                                                            a0 = mem64[t0 + x86_enc.XI_MNEM]
                                                                                            addr.near @a1, advise.m_sub
                                                                                            invoke sys.streq
                                                                                            if r0 ~= 0 then
                                                                                                t0 = 1
                                                                                                mem64[stack + frame.has_cd] = t0
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            else
                                                                // AArch64: add/sub/subs r, r, imm
                                                                t1 = mem64[t0 + a64_enc.AI_NOPS]
                                                                if t1 == 3 then
                                                                    t0 += a64_enc.AI_OPS
                                                                    t1 = mem64[t0 + a64_enc.AO_KIND]
                                                                    if t1 == a64_enc.AOP_REG then
                                                                        t1 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_KIND]
                                                                        if t1 == a64_enc.AOP_REG then
                                                                            t1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_KIND]
                                                                            if t1 == a64_enc.AOP_IMM then
                                                                                t1 = mem64[t0 + a64_enc.AO_B]
                                                                                a0 = mem64[t0 + a64_enc.AO_SIZE + a64_enc.AO_B]
                                                                                if t1 == a0 then
                                                                                    if t1 <u 31 then
                                                                                        mem64[stack + frame.rnum] = t1
                                                                                        a0 = mem64[stack + frame.sk]
                                                                                        a1 = mem64[t0 + AO_SIZE2 + a64_enc.AO_E]
                                                                                        invoke advise.eval_pure_u32
                                                                                        if r1 ~= 0 then
                                                                                            mem64[stack + frame.immv] = r0
                                                                                            t1 = mem64[stack + frame.rnum]
                                                                                            addr.near @a0, advise.d_bit32_tbl
                                                                                            t1 = mem32[a0 + t1 * 4]
                                                                                            a0 = mem64[stack + frame.mbases]
                                                                                            a0 &= t1
                                                                                            if a0 ~= 0 then
                                                                                                t0 = mem64[stack + frame.ins]
                                                                                                a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                                addr.near @a1, advise.m_add
                                                                                                invoke sys.streq
                                                                                                if r0 ~= 0 then
                                                                                                    t0 = mem64[stack + frame.immv]
                                                                                                    if t0 >=u 1 then
                                                                                                        if t0 <=u 16 then
                                                                                                            t0 = 1
                                                                                                            mem64[stack + frame.has_pb] = t0
                                                                                                        end
                                                                                                    end
                                                                                                end
                                                                                            else
                                                                                                t0 = mem64[stack + frame.immv]
                                                                                                if t0 == 1 then
                                                                                                    t0 = mem64[stack + frame.ins]
                                                                                                    a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                                    addr.near @a1, advise.m_sub
                                                                                                    invoke sys.streq
                                                                                                    if r0 == 0 then
                                                                                                        t0 = mem64[stack + frame.ins]
                                                                                                        a0 = mem64[t0 + a64_enc.AI_MNEM]
                                                                                                        addr.near @a1, advise.m_subs
                                                                                                        invoke sys.streq
                                                                                                    end
                                                                                                    if r0 ~= 0 then
                                                                                                        t0 = 1
                                                                                                        mem64[stack + frame.has_cd] = t0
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
                                                    k += 1
                                                end

                                                t0 = mem64[stack + frame.has_pb]
                                                if t0 ~= 0 then
                                                    t0 = mem64[stack + frame.has_cd]
                                                    if t0 ~= 0 then
                                                        a0 = mem64[stack + frame.head]
                                                        invoke advise_rules.next_insn_idx
                                                        if r0 >=s 0 then
                                                            a0 := r0
                                                            invoke core.stmt_ptr
                                                            mem64[stack + frame.sk] = r0
                                                            a0 = mem64[r0 + kyogre.SN_FILE]
                                                            a1 = mem64[r0 + kyogre.SN_LINE]
                                                            addr.near @a2, d_r_vec
                                                            invoke advise.is_suppressed_at
                                                            if r0 == 0 then
                                                                addr_stack @a1, frame.fd
                                                                addr.near @t0, d_r_vec
                                                                mem64[a1 + advise.FD_RULE] = t0
                                                                t1 = mem64[stack + frame.sk]
                                                                t0 = mem64[t1 + kyogre.SN_FILE]
                                                                mem64[a1 + advise.FD_FILE] = t0
                                                                t0 = mem64[t1 + kyogre.SN_LINE]
                                                                mem64[a1 + advise.FD_LINE] = t0
                                                                addr.near @t0, d_s_vc_msg
                                                                mem64[a1 + advise.FD_MSG] = t0
                                                                addr.near @t0, d_s_vc_act
                                                                mem64[a1 + advise.FD_ACT] = t0
                                                                addr.near @t0, d_s_vc_can
                                                                mem64[a1 + advise.FD_CAN] = t0
                                                                addr.near @t0, d_s_vc_evs
                                                                mem64[a1 + advise.FD_EVS] = t0
                                                                addr.near @t0, d_s_vc_cs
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
                        idx += 1
                    end
                end
            end
        end
        ret
    end
d_r_vec:    byte "vectorization", 0
d_s_vc_msg: byte "Straight-line unit-stride scalar memory loop may benefit from SIMD vectorization (NEON/SSE/AVX) if inputs do not alias and trip counts are large.", 0
d_s_vc_act: byte "scalar unit-stride memory loop", 0
d_s_vc_can: byte "vectorized SIMD loop + scalar tail (requires non-aliasing buffers and sufficient trip count)", 0
d_s_vc_evs: byte "call-free straight-line bottom-tested loop with unit-stride pointer increment and countdown", 0
d_s_vc_cs:  byte "intent question: SIMD throughput vs. tail-loop overhead and aliasing contract", 0
