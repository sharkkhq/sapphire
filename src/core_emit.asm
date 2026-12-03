// Kyogre Assembler Core — Layout, Branch Relaxation, Emission, --map, --list & --expand

// ============================================================================
// Parameter Records (>6-arg routines)
// ============================================================================

// record_match_case(args: RmcArgs*) — matches MatchCase prefix layout
RMC_MID     = kyogre.MC_MID
RMC_MOD     = kyogre.MC_MOD
RMC_SCOPE   = kyogre.MC_SCOPE
RMC_IS_ZERO = kyogre.MC_IS_ZERO
RMC_EXPR    = kyogre.MC_EXPR
RMC_LINE    = kyogre.MC_LINE
RMC_FILE    = kyogre.MC_FILE
RMC_SIZE    = 56

// ============================================================================
// Contracts (16/16 in src/core_emit.asm)
// ============================================================================

if_arch aarch64
    contract apply_exports
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x8, x11, x12, x13, x14, x15, flags
        stack_max 512
        stack_net 0
    end
    contract validate_match_cases
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract apply_exports
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
    contract validate_match_cases
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

contract next_match_id
    inputs    state
    outputs   abi.ret0
    clobbers  abi.ret0, flags
    stack_max 0
    stack_net 0
end

contract record_match_case
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract out_cpu_features
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract write_map_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x8, x11, x12, x13, x14, x15, flags
        stack_max 1024
        stack_net 0
    end
elseif_arch x86
    contract write_map_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
end

contract out_dep_escaped
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract write_depfile
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_max 512
        stack_net 0
    end
elseif_arch x86
    contract write_depfile
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_max 512
        stack_net 0
    end
end

contract out_origin
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

contract out_src_line
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 512
    stack_net 0
end

contract out_pad_to
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
    stack_max 256
    stack_net 0
end

if_arch aarch64
    contract assemble_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, x11, x12, x13, x14, x15, flags
        stack_net 0
    end
    contract layout_and_emit_obj
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x6, x7, x8, x11, x12, x13, x14, x15, flags
        stack_net 0
    end
    contract we_emit_one_stmt
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract write_expand_to
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract write_expand_stdout
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
    contract write_list_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, x8, flags
        stack_net 0
    end
elseif_arch x86
    contract assemble_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract layout_and_emit_obj
        inputs    state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract we_emit_one_stmt
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract write_expand_to
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract write_expand_stdout
        inputs    state
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
    contract write_list_file
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.ret1, abi.t0, abi.t1, flags
        stack_net 0
    end
end

align 4
// ---- Multi-pass Layout, Branch Relaxation, and Final Emission ----
// assemble_file(arg0=root_path) -> ret0=ok(1/0)
assemble_file:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let p0 @ abi.s0
        let p1 @ abi.s1
        let p2 @ abi.s2
        let p3 @ abi.s3
        let p4 @ abi.s4

        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct r0, a3
        assert_distinct a1, a2
        assert_distinct a1, a3
        assert_distinct a2, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pass: u64, any_chg: u64, any_wid: u64, seen_nb: u64, off_bef: u64, d_width: u64, d_items: u64, d_cnt: u64, d_lo: u64, d_hi: u64), align 16
            p0 = a0                     // root_path

            // Allocate core tables
            a0 = core.MOD_MAX * kyogre.MOD_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_MODS] = r0
            movi @a0, core.SYM_MAX * kyogre.SM_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_SYMS] = r0
            movi @a0, core.STMT_MAX * kyogre.SN_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_STMTS] = r0
            movi @a0, core.REG_MAX * kyogre.RG_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_REGIONS] = r0
            a0 = shdr.SHADER_INIT * shdr.SD_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_SHADERS] = r0
            t0 = 0
            mem64[state + kyogre.ST_SHADER_LEN] = t0
            t0 = shdr.SHADER_INIT
            mem64[state + kyogre.ST_SHADER_CAP] = t0
            movi @a0, 4096 * kyogre.ED_SIZE
            invoke sys.alloc
            mem64[state + kyogre.ST_EXPORTS] = r0
            movi @a0, core.SYM_HT_CAP * 4
            invoke sys.alloc
            mem64[state + kyogre.ST_SYM_HT] = r0
            movi @a0, core.SYM_HT_CAP * 4
            invoke sys.alloc
            mem64[state + kyogre.ST_LOC_HT] = r0
            t0 = -1
            mem64[state + kyogre.ST_ACT_REG] = t0
            mem64[state + kyogre.ST_EMIT_REG] = t0
            mem64[state + kyogre.ST_EV_RSYM] = t0
            mem64[state + kyogre.ST_EV_RREG] = t0

            // Parse root file (default bits = 64)
            a0 = p0
            a1 = p0
            a2 = 0
            a3 = 64
            a4 = 1
            invoke core.parse_include
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .fail
            end
            invoke ext.validate_port_checks
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .fail
            end

            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 == kyogre.FMT_ELF64_OBJ then
                invoke layout_and_emit_obj
                goto .ret
            end

            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                invoke core_gc.run_gc
            end

            // ---- Layout & Relaxation Passes ----
            t0 = 0
            mem64[stack + frame.pass] = t0
        .pass_loop:
            t0 = mem64[stack + frame.pass]
            if t0 >=s 64 then
                goto .err_conv
            end
            invoke core.reset_const_caches
            t0 = mem64[stack + frame.pass]
            t1 = 0
            if t0 == 0 then
                t1 = 1
            end
            mem64[state + kyogre.ST_ALLOW_UNRES] = t1

            p0 = 0                      // cur_off
            t0 = 0
            mem64[stack + frame.any_chg] = t0
            p1 = 0                      // i = 0
            p2 = mem64[state + kyogre.ST_STMT_LEN]
        .lay_stmt:
            if p1 >=s p2 then
                goto .lay_after
            end
            a0 = p1
            invoke core.stmt_ptr
            p3 = r0                     // Stmt*
            t0 = mem64[p3 + kyogre.SN_SRC_REG]
            mem64[state + kyogre.ST_EVAL_REGION] = t0
            t0 = mem64[p3 + kyogre.SN_KIND]
            if t0 == 0 then
                a0 = p1
                a0 += 1
                if a0 <s p2 then
                    invoke core.stmt_ptr
                    t0 = mem64[r0 + kyogre.SN_KIND]
                    if t0 == kyogre.STMT_RESERVE then
                        t0 = mem64[r0 + kyogre.SN_ARG2]
                        t1 = mem64[state + kyogre.ST_ORG]
                        t1 += p0
                        a1 = t0
                        a1 -= 1
                        a1 &= t1
                        if a1 ~= 0 then
                            t0 -= a1
                            p0 += t0
                        end
                    end
                end
            end

            t0 = mem64[p3 + kyogre.SN_OFFSET]
            if t0 ~= p0 then
                mem64[p3 + kyogre.SN_OFFSET] = p0
                t0 = 1
                mem64[stack + frame.any_chg] = t0
            end

            t0 = mem64[p3 + kyogre.SN_KIND]
            p4 = 0                      // sz
            if t0 == kyogre.STMT_LABEL then
                goto .l_label
            end
            if t0 == kyogre.STMT_ANCHOR then
                goto .l_sz_done
            end
            if t0 == kyogre.STMT_DATA then
                goto .l_data
            end
            if t0 == kyogre.STMT_FILL then
                goto .l_fill
            end
            if t0 == kyogre.STMT_ALIGN then
                goto .l_align
            end
            if t0 == kyogre.STMT_PADTO then
                goto .l_padto
            end
            if t0 == kyogre.STMT_RESERVE then
                goto .l_reserve
            end
            // STMT_INSN
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                p4 = 4
                goto .l_sz_done
            end
            t0 = mem64[p3 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            a0 = p3
            a1 = 0                      // emit_mode = 0 (size only)
            invoke x86_enc.encode_stmt
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            if a1 == 0 then
                goto .fail
            end
            p4 = r0
            goto .l_sz_done

        .l_label:
            a0 = mem64[p3 + kyogre.SN_ARG1]
            invoke core.sym_ptr
            t0 = mem64[state + kyogre.ST_ORG]
            t0 += p0
            t1 = mem64[r0 + kyogre.SM_ADDR_DEF]
            if t1 ~= 0 then
                a1 = mem64[r0 + kyogre.SM_ADDR]
                if a1 == t0 then
                    goto .l_sz_done
                end
            end
            mem64[r0 + kyogre.SM_ADDR] = t0
            t1 = 1
            mem64[r0 + kyogre.SM_ADDR_DEF] = t1
            mem64[stack + frame.any_chg] = t1
            goto .l_sz_done

        .l_data:
            a1 = mem64[p3 + kyogre.SN_ARG1] // width
            a2 = mem64[p3 + kyogre.SN_ARG2] // items
            a3 = mem64[p3 + kyogre.SN_ARG3] // count
            a4 = 0
        .ld_loop:
            if a4 >=s a3 then
                goto .l_sz_done
            end
            t0 = kyogre.DI_SIZE
            t1 = a4
            t1 *= t0
            t1 += a2
            t0 = mem64[t1 + kyogre.DI_KIND]
            if t0 == 0 then
                p4 += a1
            else
                t0 = mem64[t1 + kyogre.DI_LEN]
                p4 += t0
            end
            a4 += 1
            goto .ld_loop

        .l_fill:
            p4 = mem64[p3 + kyogre.SN_ARG1]
            goto .l_sz_done

        .l_align:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            t1 = mem64[state + kyogre.ST_ORG]
            t1 += p0
            a1 = t0
            a1 -= 1
            a1 &= t1
            if a1 ~= 0 then
                p4 = t0
                p4 -= a1
            end
            goto .l_sz_done

        .l_padto:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            if p0 <=u t0 then
                p4 = t0
                p4 -= p0
            end
            goto .l_sz_done

        .l_reserve:
            t0 = mem64[p3 + kyogre.SN_ARG2]
            t1 = mem64[state + kyogre.ST_ORG]
            t1 += p0
            a1 = t0
            a1 -= 1
            a1 &= t1
            if a1 ~= 0 then
                t0 -= a1
                a1 = t0
            end
            p4 = mem64[p3 + kyogre.SN_ARG1]
            p4 += a1

        .l_sz_done:
            t0 = mem64[p3 + kyogre.SN_SIZE_B]
            if t0 ~= p4 then
                mem64[p3 + kyogre.SN_SIZE_B] = p4
                t0 = 1
                mem64[stack + frame.any_chg] = t0
            end
            p0 += p4
            p1 += 1
            goto .lay_stmt

        .lay_after:
            invoke core.layout_address_regions
            if r0 == 0 then
                goto .fail
            end
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .fail
            end

            // For AArch64, all sizes are fixed so pass 0 already placed every label!
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                goto .emit_pass
            end

            // For x86: check ALL automatic short branches against THIS SAME layout and widen overflowing ones
            invoke core.reset_const_caches
            t0 = 0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            mem64[stack + frame.any_wid] = t0
            p1 = 0
        .widen_loop:
            if p1 >=s p2 then
                goto .widen_done
            end
            a0 = p1
            invoke core.stmt_ptr
            p3 = r0
            t0 = mem64[p3 + kyogre.SN_KIND]
            if t0 ~= kyogre.STMT_INSN then
                goto .w_nx
            end
            t0 = mem64[p3 + kyogre.SN_ARG2] // relaxed_wide
            if t0 ~= 0 then
                goto .w_nx
            end
            t0 = mem64[p3 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            a0 = p3
            a1 = 0                      // emit_mode = 0
            invoke x86_enc.encode_stmt
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            // returns r0=size, a1=ok, a2=needs_widen
            if a1 == 0 then
                goto .fail
            end
            if a2 ~= 0 then
                t0 = 1
                mem64[p3 + kyogre.SN_ARG2] = t0
                mem64[stack + frame.any_wid] = t0
            end
        .w_nx:
            p1 += 1
            goto .widen_loop

        .widen_done:
            t0 = mem64[stack + frame.pass]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.any_chg]
                a1 = mem64[stack + frame.any_wid]
                t1 |= a1
                if t1 == 0 then
                    goto .emit_pass
                end
            end
            t0 += 1
            mem64[stack + frame.pass] = t0
            goto .pass_loop

        .err_conv:
            a0 = 0
            a1 = 0
            addr.near @a2, .m_conv
            invoke sys.diag_err
            goto .fail

        // ---- Final Emission Pass ----
        .emit_pass:
            invoke core.reset_const_caches
            t0 = 0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            mem64[state + kyogre.ST_OUT_LEN] = t0
            mem64[stack + frame.seen_nb] = t0
            p1 = 0
            p2 = mem64[state + kyogre.ST_STMT_LEN]
        .em_loop:
            if p1 >=s p2 then
                goto .em_check_consts
            end
            a0 = p1
            invoke core.stmt_ptr
            p3 = r0
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.off_bef] = t0
            t0 = mem64[p3 + kyogre.SN_SRC_REG]
            mem64[state + kyogre.ST_EVAL_REGION] = t0
            t1 = mem64[p3 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t1
            if t0 >=s 0 then
                a0 = t0
                invoke core.reg_ptr
                t0 = mem64[r0 + kyogre.RG_ATTRS]
                t0 &= 8
                if t0 ~= 0 then
                    t1 = mem64[p3 + kyogre.SN_SIZE_B]
                    if t1 ~= 0 then
                        t0 = 1
                        mem64[stack + frame.seen_nb] = t0
                    end
                    goto .em_nx
                end
            end
            t0 = mem64[stack + frame.seen_nb]
            if t0 ~= 0 then
                t1 = mem64[p3 + kyogre.SN_SIZE_B]
                if t1 ~= 0 then
                    a0 = mem64[p3 + kyogre.SN_FILE]
                    a1 = mem64[p3 + kyogre.SN_LINE]
                    addr.near @a2, .m_after_nobits
                    invoke sys.diag_err
                    goto .em_nx
                end
            end

            t0 = mem64[p3 + kyogre.SN_KIND]
            if t0 == 0 then
                goto .em_nx
            end
            if t0 == kyogre.STMT_ANCHOR then
                goto .em_nx
            end
            if t0 == kyogre.STMT_DATA then
                goto .em_data
            end
            if t0 == kyogre.STMT_FILL then
                goto .em_fill
            end
            if t0 == kyogre.STMT_ALIGN then
                goto .em_align
            end
            if t0 == kyogre.STMT_PADTO then
                goto .em_padto
            end
            if t0 == kyogre.STMT_RESERVE then
                goto .em_nx
            end
            // STMT_INSN
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                a0 = p3
                invoke a64_enc.encode_stmt
                goto .em_nx
            end
            a0 = p3
            a1 = 1                      // emit_mode = 1
            invoke x86_enc.encode_stmt
            goto .em_nx

        .em_data:
            t0 = mem64[p3 + kyogre.SN_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[p3 + kyogre.SN_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = mem64[state + kyogre.ST_ORG]
            t1 = mem64[state + kyogre.ST_OUT_LEN]
            t0 += t1
            mem64[state + kyogre.ST_CUR_DOLLAR] = t0

            t0 = mem64[p3 + kyogre.SN_ARG1]
            mem64[stack + frame.d_width] = t0
            t0 = mem64[p3 + kyogre.SN_ARG2]
            mem64[stack + frame.d_items] = t0
            t0 = mem64[p3 + kyogre.SN_ARG3]
            mem64[stack + frame.d_cnt] = t0
            p0 = 0
        .emd_loop:
            t0 = mem64[stack + frame.d_cnt]
            if p0 >=s t0 then
                goto .em_nx
            end
            t0 = kyogre.DI_SIZE
            p4 = p0
            p4 *= t0
            t1 = mem64[stack + frame.d_items]
            p4 += t1                    // DataItem*
            t0 = mem64[p4 + kyogre.DI_KIND]
            if t0 ~= 0 then
                a0 = mem64[p4 + kyogre.DI_PTR]
                a1 = mem64[p4 + kyogre.DI_LEN]
                invoke sys.out_bytes
                goto .emd_nx
            end
            a0 = mem64[p4 + kyogre.DI_PTR]
            invoke expr.eval
            if a3 == 0 then
                goto .emd_nx
            end
            mem64[stack + frame.d_lo] = r0
            mem64[stack + frame.d_hi] = a1
            a0 := r0
            a2 = mem64[stack + frame.d_width]
            a2 <<= 3                    // wbits = width * 8
            invoke sys.i128_fits_data_width
            if r0 == 0 then
                a0 = mem64[p3 + kyogre.SN_FILE]
                a1 = mem64[p4 + kyogre.DI_LINE]
                addr.near @a2, .m_data_ovf
                invoke sys.diag_err
                goto .emd_nx
            end
            a0 = mem64[stack + frame.d_lo]
            t0 = mem64[stack + frame.d_width]
            if t0 == 1 then
                invoke sys.out_push_byte
            else
                if t0 == 2 then
                    invoke sys.out_push_u16
                else
                    if t0 == 4 then
                        invoke sys.out_push_u32
                    else
                        invoke sys.out_push_u64
                    end
                end
            end
        .emd_nx:
            p0 += 1
            goto .emd_loop

        .em_fill:
            a0 = mem64[p3 + kyogre.SN_ARG2]
            a1 = mem64[p3 + kyogre.SN_ARG1]
            invoke sys.out_fill
            goto .em_nx

        .em_align:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            t1 = mem64[state + kyogre.ST_ORG]
            a1 = mem64[state + kyogre.ST_OUT_LEN]
            t1 += a1
            a1 = t0
            a1 -= 1
            a1 &= t1
            if a1 ~= 0 then
                t0 -= a1
                a1 = t0
                a0 = mem64[p3 + kyogre.SN_ARG2]
                invoke sys.out_fill
            end
            goto .em_nx

        .em_padto:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            t1 = mem64[state + kyogre.ST_OUT_LEN]
            if t1 >u t0 then
                a0 = mem64[p3 + kyogre.SN_FILE]
                a1 = mem64[p3 + kyogre.SN_LINE]
                addr.near @a2, .m_pad_ov
                invoke sys.diag_err
                goto .em_nx
            end
            t0 -= t1
            a1 = t0
            a0 = mem64[p3 + kyogre.SN_ARG2]
            invoke sys.out_fill

        .em_nx:
            a0 = p3
            a1 = mem64[stack + frame.off_bef]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke debug_info.record_raw_stmt
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            p1 += 1
            goto .em_loop

        .em_check_consts:
            // Validate unused constants for cycles/unresolved refs
            p1 = 0
            p2 = mem64[state + kyogre.ST_SYM_LEN]
        .cc_loop:
            if p1 >=s p2 then
                goto .em_done
            end
            a0 = p1
            invoke core.sym_ptr
            p3 = r0
            t0 = mem64[p3 + kyogre.SM_KIND]
            if t0 ~= kyogre.SYM_CONST then
                goto .cc_nx
            end
            t0 = mem64[p3 + kyogre.SM_EVAL_ST]
            t1 = mem64[state + kyogre.ST_EVAL_GEN]
            t0 -= t1
            t0 -= 1
            if t0 <u 2 then
                goto .cc_nx
            end
            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                t0 = mem64[p3 + kyogre.SM_MOD]
                if t0 ~= 0 then
                    t0 = mem64[p3 + kyogre.SM_OBJ_META]
                    t0 &= 1
                    if t0 == 0 then
                        goto .cc_nx
                    end
                end
            end
            a0 = mem64[p3 + kyogre.SM_REG_IDX]
            if a0 >=s 0 then
                invoke core.reg_ptr
                t0 = mem64[r0 + kyogre.RG_EMITTED]
                if t0 == 0 then
                    goto .cc_nx
                end
            end
            t0 = mem64[state + kyogre.ST_EVAL_GEN]
            t0 |= 1
            mem64[p3 + kyogre.SM_EVAL_ST] = t0
            t0 = mem64[p3 + kyogre.SM_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[p3 + kyogre.SM_PARENT]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            a0 = mem64[p3 + kyogre.SM_ADDR_DEF]
            if a0 >=s 0 then
                t0 = 0
                mem64[state + kyogre.ST_DOLLAR_INV] = t0
                invoke core.stmt_ptr
                t0 = mem64[r0 + kyogre.SN_OFFSET]
                t1 = mem64[state + kyogre.ST_ORG]
                t0 += t1
                mem64[state + kyogre.ST_CUR_DOLLAR] = t0
            else
                t0 = 1
                mem64[state + kyogre.ST_DOLLAR_INV] = t0
            end
            a0 = mem64[p3 + kyogre.SM_ADDR]
            invoke expr.eval
            t0 = 0
            mem64[state + kyogre.ST_DOLLAR_INV] = t0
            if a3 == 0 then
                mem64[p3 + kyogre.SM_EVAL_ST] = t0
            else
                mem64[p3 + kyogre.SM_CACHE_LO] = r0
                mem64[p3 + kyogre.SM_CACHE_HI] = a1
                mem64[p3 + kyogre.SM_CACHE_FLG] = a2
                t0 = mem64[state + kyogre.ST_EVAL_GEN]
                t0 |= 2
                mem64[p3 + kyogre.SM_EVAL_ST] = t0
            end
        .cc_nx:
            p1 += 1
            goto .cc_loop

        .em_done:
            invoke validate_match_cases
            invoke core_decl.validate_asserts
            r0 = 0
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 == 0 then
                r0 = 1
            end
            goto .ret

        .fail:
            r0 = 0
        .ret:
        end
        ret
    end

.m_conv:         byte "layout did not converge", 0
.m_data_ovf:     byte "data value out of range for directive width", 0
.m_pad_ov:       byte "'padto' overrun: current file offset exceeds target offset", 0
.m_after_nobits: byte "cannot emit bytes after a 'nobits' region in flat-binary output", 0

align 4
// ---- Relocatable ELF64 Object Layout & Emission (--format elf64-obj) ----
apply_exports:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let idx @ abi.s0
        let exp_len @ abi.s1
        let ed @ abi.s2
        let sym @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            idx = 0
            exp_len = mem64[state + kyogre.ST_EXPORT_LEN]
        .ae_lp:
            if idx >=s exp_len then
                goto .ae_done
            end
            t0 = kyogre.ED_SIZE
            ed = idx
            ed *= t0
            t1 = mem64[state + kyogre.ST_EXPORTS]
            ed += t1
            a0 = mem64[ed + kyogre.ED_MOD]
            a1 = mem64[ed + kyogre.ED_NAME]
            invoke core.find_ordinary_sym
            if r0 <s 0 then
                a0 = mem64[ed + kyogre.ED_FILE]
                a1 = mem64[ed + kyogre.ED_LINE]
                addr.near @a2, .m_exp_undef
                invoke sys.diag_err
                goto .ae_nx
            end
            a0 := r0
            invoke core.sym_ptr
            sym = r0
            t0 = mem64[sym + kyogre.SM_KIND]
            if t0 == kyogre.SYM_EXTERN then
                a0 = mem64[ed + kyogre.ED_FILE]
                a1 = mem64[ed + kyogre.ED_LINE]
                addr.near @a2, .m_exp_ext
                invoke sys.diag_err
                goto .ae_nx
            end
            t0 = mem64[sym + kyogre.SM_OBJ_META]
            t1 = mem64[ed + kyogre.ED_META]
            a0 = t0
            a0 &= 1
            if a0 ~= 0 then
                // Repeated export: check bind(1..2), vis(3), explicit type(4..5 if both bit6)
                a1 = t0
                a1 &= 0x0e
                a2 = t1
                a2 &= 0x0e
                if a1 ~= a2 then
                    goto .ae_conf
                end
                a1 = t0
                a1 &= 0x40
                if a1 ~= 0 then
                    a2 = t1
                    a2 &= 0x40
                    if a2 ~= 0 then
                        a1 = t0
                        a1 &= 0x30
                        a2 = t1
                        a2 &= 0x30
                        if a1 ~= a2 then
                            goto .ae_conf
                        end
                    end
                end
            end
            // Preserve existing explicit type if new decl has none
            a3 = t1
            a3 |= 1                     // exported = 1
            a1 = t1
            a1 &= 0x40
            if a1 == 0 then
                a2 = t0
                a2 &= 0x40
                if a2 ~= 0 then
                    a2 = t0
                    a2 &= 0x70
                    a3 |= a2
                end
            end
            mem64[sym + kyogre.SM_OBJ_META] = a3
            goto .ae_nx
        .ae_conf:
            a0 = mem64[ed + kyogre.ED_FILE]
            a1 = mem64[ed + kyogre.ED_LINE]
            addr.near @a2, .m_exp_conf
            invoke sys.diag_err
        .ae_nx:
            idx += 1
            goto .ae_lp
        .ae_done:
            r0 = 0
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 == 0 then
                r0 = 1
            end
        end
        ret
    end
.m_exp_undef: byte "exported symbol is not defined", 0
.m_exp_ext:   byte "cannot 'export' symbol declared as 'extern'", 0
.m_exp_conf:  byte "conflicting attributes in repeated 'export' declaration", 0

align 4
layout_and_emit_obj:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let p0 @ abi.s0
        let p1 @ abi.s1
        let p2 @ abi.s2
        let p3 @ abi.s3
        let p4 @ abi.s4

        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct r0, a3
        assert_distinct a1, a2
        assert_distinct a1, a3
        assert_distinct a2, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(pass: u64, any_chg: u64, any_wid: u64, cur_off: u64, reg_len: u64, stmt_len: u64, d_width: u64, d_items: u64, d_cnt: u64, d_idx: u64, d_item: u64, d_lo: u64, d_hi: u64, pad_n: u64, ss_j: u64, ss_next: u64, ss_st: u64, ss_sym: u64, ss_off: u64), align 16
            invoke apply_exports
            if r0 == 0 then
                goto .lo_fail
            end

            // Mark all non-imported regions as emitted ELF sections
            p0 = 0
            p1 = mem64[state + kyogre.ST_REG_LEN]
        .lo_mrk:
            if p0 >=s p1 then
                goto .lo_chk_syms
            end
            a0 = p0
            invoke core.reg_ptr
            t0 = mem64[r0 + kyogre.RG_FROM_IMP]
            if t0 == 0 then
                t1 = 1
                mem64[r0 + kyogre.RG_EMITTED] = t1
            end
            p0 += 1
            goto .lo_mrk

        .lo_chk_syms:
            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                invoke core_gc.run_gc
            end
            // Validate exported labels live in emitted regions
            p0 = 0
            p1 = mem64[state + kyogre.ST_SYM_LEN]
        .lo_cs:
            if p0 >=s p1 then
                goto .lo_chk_bits
            end
            a0 = p0
            invoke core.sym_ptr
            p2 = r0
            t0 = mem64[p2 + kyogre.SM_OBJ_META]
            t0 &= 1
            if t0 == 0 then
                goto .lo_cs_nx
            end
            t0 = mem64[p2 + kyogre.SM_KIND]
            if t0 == kyogre.SYM_ALIAS then
                a0 = p0
                invoke core.resolve_alias_sym
                if r0 <s 0 then
                    goto .lo_cs_err
                end
                a0 := r0
                invoke core.sym_ptr
                p2 = r0
                t0 = mem64[p2 + kyogre.SM_KIND]
            end
            if t0 ~= 0 then
                goto .lo_cs_nx          // SYM_LABEL == 0
            end
            a0 = mem64[p2 + kyogre.SM_REG_IDX]
            if a0 <s 0 then
                goto .lo_cs_err
            end
            invoke core.reg_ptr
            t0 = mem64[r0 + kyogre.RG_EMITTED]
            if t0 ~= 0 then
                goto .lo_cs_nx
            end
        .lo_cs_err:
            a0 = mem64[p2 + kyogre.SM_FILE]
            a1 = mem64[p2 + kyogre.SM_LINE]
            addr.near @a2, .m_exp_unem
            invoke sys.diag_err
        .lo_cs_nx:
            p0 += 1
            goto .lo_cs

        .lo_chk_bits:
            p0 = 0
            t0 = mem64[state + kyogre.ST_REG_LEN]
            mem64[stack + frame.reg_len] = t0
        .lo_cb_r:
            t0 = mem64[stack + frame.reg_len]
            if p0 >=s t0 then
                goto .lo_chk_err
            end
            a0 = p0
            invoke core.reg_ptr
            t0 = mem64[r0 + kyogre.RG_EMITTED]
            if t0 == 0 then
                goto .lo_cb_rnx
            end
            p1 = mem64[r0 + kyogre.RG_STMTS]
            p2 = mem64[r0 + kyogre.RG_STMT_LEN]
            p3 = 0
        .lo_cb_s:
            if p3 >=s p2 then
                goto .lo_cb_rnx
            end
            t0 = kyogre.SN_SIZE
            p4 = p3
            p4 *= t0
            p4 += p1
            t0 = mem64[p4 + kyogre.SN_KIND]
            if t0 == kyogre.STMT_INSN then
                t1 = mem64[p4 + kyogre.SN_BITS]
                if t1 ~= 64 then
                    a0 = mem64[p4 + kyogre.SN_FILE]
                    a1 = mem64[p4 + kyogre.SN_LINE]
                    addr.near @a2, .m_obj_64
                    invoke sys.diag_err
                end
            end
            p3 += 1
            goto .lo_cb_s
        .lo_cb_rnx:
            p0 += 1
            goto .lo_cb_r

        .lo_chk_err:
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .lo_fail
            end

            // ---- Multi-pass layout across emitted regions ----
            t0 = 0
            mem64[stack + frame.pass] = t0
        .lo_pass:
            t0 = mem64[stack + frame.pass]
            if t0 >=s 64 then
                goto .lo_err_conv
            end
            invoke core.reset_const_caches
            t0 = mem64[stack + frame.pass]
            t1 = 0
            if t0 == 0 then
                t1 = 1
            end
            mem64[state + kyogre.ST_ALLOW_UNRES] = t1
            t0 = 0
            mem64[stack + frame.any_chg] = t0

            p0 = 0                      // ri
            t0 = mem64[state + kyogre.ST_REG_LEN]
            mem64[stack + frame.reg_len] = t0
        .lo_rlp:
            t0 = mem64[stack + frame.reg_len]
            if p0 >=s t0 then
                goto .lo_after_lay
            end
            a0 = p0
            invoke core.reg_ptr
            p1 = r0                     // RegRec*
            t0 = mem64[p1 + kyogre.RG_EMITTED]
            if t0 == 0 then
                goto .lo_rnx
            end
            mem64[state + kyogre.ST_EMIT_REG] = p0
            t0 = 0
            mem64[stack + frame.cur_off] = t0
            p2 = 0                      // i
            t0 = mem64[p1 + kyogre.RG_STMT_LEN]
            mem64[stack + frame.stmt_len] = t0
        .lo_slp:
            t0 = mem64[stack + frame.stmt_len]
            if p2 >=s t0 then
                goto .lo_rnx
            end
            t1 = kyogre.SN_SIZE
            p3 = p2
            p3 *= t1
            a1 = mem64[p1 + kyogre.RG_STMTS]
            p3 += a1                    // Stmt*
            t1 = mem64[p3 + kyogre.SN_SRC_REG]
            mem64[state + kyogre.ST_EVAL_REGION] = t1
            t1 = mem64[p3 + kyogre.SN_KIND]
            if t1 == 0 then
                a2 = p2
                a2 += 1
                if a2 <s t0 then
                    t1 = kyogre.SN_SIZE
                    a2 *= t1
                    a2 += a1
                    t1 = mem64[a2 + kyogre.SN_KIND]
                    if t1 == kyogre.STMT_RESERVE then
                        t1 = mem64[a2 + kyogre.SN_ARG2]
                        a3 = t1
                        a3 -= 1
                        a4 = mem64[stack + frame.cur_off]
                        a3 &= a4
                        if a3 ~= 0 then
                            a4 -= a3
                            a4 += t1
                            mem64[stack + frame.cur_off] = a4
                        end
                    end
                end
            end

            t0 = mem64[stack + frame.cur_off]
            t1 = mem64[p3 + kyogre.SN_OFFSET]
            if t1 ~= t0 then
                mem64[p3 + kyogre.SN_OFFSET] = t0
                t1 = 1
                mem64[stack + frame.any_chg] = t1
            end

            t1 = mem64[p3 + kyogre.SN_KIND]
            p4 = 0                      // sz
            if t1 == 0 then
                goto .lo_slbl
            end
            if t1 == kyogre.STMT_ANCHOR then
                goto .lo_sanc
            end
            if t1 == kyogre.STMT_DATA then
                goto .lo_sdat
            end
            if t1 == kyogre.STMT_FILL then
                goto .lo_sfil
            end
            if t1 == kyogre.STMT_ALIGN then
                goto .lo_saln
            end
            if t1 == kyogre.STMT_PADTO then
                goto .lo_spad
            end
            if t1 == kyogre.STMT_RESERVE then
                goto .lo_sreserve
            end
            // STMT_INSN
            t1 = mem64[state + kyogre.ST_ARCH]
            if t1 == kyogre.ARCH_AARCH64 then
                p4 = 4
                goto .lo_szd
            end
            t1 = mem64[p3 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t1
            a0 = p3
            a1 = 0
            invoke x86_enc.encode_stmt
            t1 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t1
            if a1 == 0 then
                goto .lo_fail_clr
            end
            p4 = r0
            goto .lo_szd

        .lo_slbl:
            a1 = p2
            a1 += 1
            t0 = mem64[stack + frame.stmt_len]
            if a1 <s t0 then
                t1 = kyogre.SN_SIZE
                a1 *= t1
                a2 = mem64[p1 + kyogre.RG_STMTS]
                a1 += a2
                t1 = mem64[a1 + kyogre.SN_KIND]
                if t1 == kyogre.STMT_RESERVE then
                    t1 = mem64[a1 + kyogre.SN_ARG2]
                    a2 = t1
                    a2 -= 1
                    a3 = mem64[stack + frame.cur_off]
                    a2 &= a3
                    if a2 ~= 0 then
                        a3 -= a2
                        a3 += t1
                        mem64[stack + frame.cur_off] = a3
                        mem64[p3 + kyogre.SN_OFFSET] = a3
                    end
                end
            end
            a0 = mem64[p3 + kyogre.SN_ARG1]
            invoke core.sym_ptr
            mem64[r0 + kyogre.SM_REG_IDX] = p0
            t0 = mem64[stack + frame.cur_off]
            t1 = mem64[r0 + kyogre.SM_ADDR_DEF]
            if t1 ~= 0 then
                a1 = mem64[r0 + kyogre.SM_ADDR]
                if a1 == t0 then
                    goto .lo_szd
                end
            end
            mem64[r0 + kyogre.SM_ADDR] = t0
            t1 = 1
            mem64[r0 + kyogre.SM_ADDR_DEF] = t1
            mem64[stack + frame.any_chg] = t1
            goto .lo_szd

        .lo_sanc:
            a0 = mem64[p3 + kyogre.SN_ARG1]
            if a0 >=s 0 then
                invoke core.sym_ptr
                mem64[r0 + kyogre.SM_REG_IDX] = p0
            end
            goto .lo_szd

        .lo_sdat:
            a1 = mem64[p3 + kyogre.SN_ARG1]
            a2 = mem64[p3 + kyogre.SN_ARG2]
            a3 = mem64[p3 + kyogre.SN_ARG3]
            a4 = 0
        .lo_sdl:
            if a4 >=s a3 then
                goto .lo_szd
            end
            t0 = kyogre.DI_SIZE
            t1 = a4
            t1 *= t0
            t1 += a2
            t0 = mem64[t1 + kyogre.DI_KIND]
            if t0 == 0 then
                p4 += a1
            else
                t0 = mem64[t1 + kyogre.DI_LEN]
                p4 += t0
            end
            a4 += 1
            goto .lo_sdl

        .lo_sfil:
            p4 = mem64[p3 + kyogre.SN_ARG1]
            goto .lo_szd

        .lo_saln:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            t1 = mem64[p1 + kyogre.RG_ALIGN]
            if t0 >u t1 then
                mem64[p1 + kyogre.RG_ALIGN] = t0
            end
            a1 = t0
            a1 -= 1
            a2 = mem64[stack + frame.cur_off]
            a1 &= a2
            if a1 ~= 0 then
                p4 = t0
                p4 -= a1
            end
            goto .lo_szd

        .lo_sreserve:
            t0 = mem64[p3 + kyogre.SN_ARG2]
            a1 = t0
            a1 -= 1
            a2 = mem64[stack + frame.cur_off]
            a1 &= a2
            if a1 ~= 0 then
                t0 -= a1
                a1 = t0
            end
            p4 = mem64[p3 + kyogre.SN_ARG1]
            p4 += a1
            goto .lo_szd

        .lo_spad:
            t0 = mem64[p3 + kyogre.SN_ARG1]
            t1 = mem64[stack + frame.cur_off]
            if t1 <=u t0 then
                p4 = t0
                p4 -= t1
            end

        .lo_szd:
            t0 = mem64[p3 + kyogre.SN_SIZE_B]
            if t0 ~= p4 then
                mem64[p3 + kyogre.SN_SIZE_B] = p4
                t0 = 1
                mem64[stack + frame.any_chg] = t0
            end
            t0 = mem64[stack + frame.cur_off]
            t0 += p4
            mem64[stack + frame.cur_off] = t0
            p2 += 1
            goto .lo_slp

        .lo_rnx:
            p0 += 1
            goto .lo_rlp

        .lo_after_lay:
            invoke core.layout_address_regions
            if r0 == 0 then
                goto .lo_fail
            end
            t0 = -1
            mem64[state + kyogre.ST_EMIT_REG] = t0
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .lo_fail
            end

            // AArch64 converges on pass 0
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                goto .lo_emit
            end

            // x86 branch relaxation across emitted regions
            invoke core.reset_const_caches
            t0 = 0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            mem64[stack + frame.any_wid] = t0
            p0 = 0
            t0 = mem64[state + kyogre.ST_REG_LEN]
            mem64[stack + frame.reg_len] = t0
        .lo_wr:
            t0 = mem64[stack + frame.reg_len]
            if p0 >=s t0 then
                goto .lo_wdone
            end
            a0 = p0
            invoke core.reg_ptr
            p1 = r0
            t0 = mem64[p1 + kyogre.RG_EMITTED]
            if t0 == 0 then
                goto .lo_wr_nx
            end
            mem64[state + kyogre.ST_EMIT_REG] = p0
            p2 = 0
            p4 = mem64[p1 + kyogre.RG_STMT_LEN]
        .lo_ws:
            if p2 >=s p4 then
                goto .lo_wr_nx
            end
            t0 = kyogre.SN_SIZE
            p3 = p2
            p3 *= t0
            t1 = mem64[p1 + kyogre.RG_STMTS]
            p3 += t1
            t0 = mem64[p3 + kyogre.SN_KIND]
            if t0 ~= kyogre.STMT_INSN then
                goto .lo_ws_nx
            end
            t0 = mem64[p3 + kyogre.SN_ARG2]
            if t0 ~= 0 then
                goto .lo_ws_nx
            end
            t0 = mem64[p3 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            a0 = p3
            a1 = 0
            invoke x86_enc.encode_stmt
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            if a1 == 0 then
                goto .lo_fail_clr
            end
            if a2 ~= 0 then
                t0 = 1
                mem64[p3 + kyogre.SN_ARG2] = t0
                mem64[stack + frame.any_wid] = t0
            end
        .lo_ws_nx:
            p2 += 1
            goto .lo_ws
        .lo_wr_nx:
            p0 += 1
            goto .lo_wr

        .lo_wdone:
            t0 = -1
            mem64[state + kyogre.ST_EMIT_REG] = t0
            t0 = mem64[stack + frame.pass]
            if t0 ~= 0 then
                t1 = mem64[stack + frame.any_chg]
                a1 = mem64[stack + frame.any_wid]
                t1 |= a1
                if t1 == 0 then
                    goto .lo_emit
                end
            end
            t0 += 1
            mem64[stack + frame.pass] = t0
            goto .lo_pass

        .lo_err_conv:
            a0 = 0
            a1 = 0
            addr.near @a2, .m_lo_conv
            invoke sys.diag_err
            goto .lo_fail

        // ---- Final Emission Pass per Emitted Region ----
        .lo_emit:
            invoke core.reset_const_caches
            t0 = 0
            mem64[state + kyogre.ST_ALLOW_UNRES] = t0
            p0 = 0                      // ri
            t0 = mem64[state + kyogre.ST_REG_LEN]
            mem64[stack + frame.reg_len] = t0
        .lo_er:
            t0 = mem64[stack + frame.reg_len]
            if p0 >=s t0 then
                goto .lo_after_emit
            end
            a0 = p0
            invoke core.reg_ptr
            p1 = r0                     // RegRec*
            t0 = mem64[p1 + kyogre.RG_EMITTED]
            if t0 == 0 then
                goto .lo_er_nx
            end
            mem64[state + kyogre.ST_EMIT_REG] = p0
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0
            mem64[p1 + kyogre.RG_RELOC_LEN] = t0
            mem64[p1 + kyogre.RG_DATA_LEN] = t0
            mem64[p1 + kyogre.RG_DATA_BUF] = t0
            p2 = 0                      // cur_off
            p3 = 0                      // i
            t0 = mem64[p1 + kyogre.RG_STMT_LEN]
            mem64[stack + frame.stmt_len] = t0
        .lo_es:
            t0 = mem64[stack + frame.stmt_len]
            if p3 >=s t0 then
                goto .lo_er_fin
            end
            t0 = kyogre.SN_SIZE
            p4 = p3
            p4 *= t0
            t1 = mem64[p1 + kyogre.RG_STMTS]
            p4 += t1                    // Stmt*
            t0 = mem64[p4 + kyogre.SN_SRC_REG]
            mem64[state + kyogre.ST_EVAL_REGION] = t0
            mem64[state + kyogre.ST_CUR_STMT_OFF] = p2
            t0 = mem64[p4 + kyogre.SN_FRAME_ID]
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            t0 = mem64[p4 + kyogre.SN_KIND]
            if t0 == 0 then
                goto .lo_es_nx          // STMT_LABEL == 0
            end
            if t0 == kyogre.STMT_ANCHOR then
                goto .lo_es_nx
            end
            if t0 == kyogre.STMT_DATA then
                goto .lo_edat
            end
            if t0 == kyogre.STMT_FILL then
                goto .lo_efil
            end
            if t0 == kyogre.STMT_ALIGN then
                goto .lo_ealn
            end
            if t0 == kyogre.STMT_PADTO then
                goto .lo_epad
            end
            if t0 == kyogre.STMT_RESERVE then
                goto .lo_eres
            end
            // STMT_INSN
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                a0 = p4
                invoke a64_enc.encode_stmt
                p2 += 4
                goto .lo_es_nx
            end
            a0 = p4
            a1 = 1
            invoke x86_enc.encode_stmt
            p2 += r0
            goto .lo_es_nx

        .lo_edat:
            t0 = mem64[p4 + kyogre.SN_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[p4 + kyogre.SN_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            mem64[state + kyogre.ST_CUR_DOLLAR] = p2
            t0 = mem64[p4 + kyogre.SN_ARG1]
            mem64[stack + frame.d_width] = t0
            t0 = mem64[p4 + kyogre.SN_ARG2]
            mem64[stack + frame.d_items] = t0
            t0 = mem64[p4 + kyogre.SN_ARG3]
            mem64[stack + frame.d_cnt] = t0
            t0 = 0
            mem64[stack + frame.d_idx] = t0
        .lo_edl:
            t0 = mem64[stack + frame.d_idx]
            t1 = mem64[stack + frame.d_cnt]
            if t0 >=s t1 then
                goto .lo_es_nx
            end
            a1 = kyogre.DI_SIZE
            t0 *= a1
            t1 = mem64[stack + frame.d_items]
            t0 += t1                    // DataItem*
            mem64[stack + frame.d_item] = t0
            t1 = mem64[t0 + kyogre.DI_KIND]
            if t1 ~= 0 then
                a0 = mem64[t0 + kyogre.DI_PTR]
                a1 = mem64[t0 + kyogre.DI_LEN]
                p2 += a1
                invoke sys.out_bytes
                goto .lo_ed_nx
            end
            a0 = mem64[t0 + kyogre.DI_PTR]
            invoke expr.eval
            if a3 == 0 then
                goto .lo_ed_nx
            end
            t0 = mem64[state + kyogre.ST_EV_ROP]
            if t0 ~= 0 then
                a0 = mem64[p4 + kyogre.SN_FILE]
                t1 = mem64[stack + frame.d_item]
                a1 = mem64[t1 + kyogre.DI_LINE]
                addr.near @a2, .m_dat_rop
                invoke sys.diag_err
                goto .lo_ed_nx
            end
            t0 = mem64[state + kyogre.ST_EV_RSYM]
            if t0 <s 0 then
                goto .lo_ed_lit
            end
            // Data relocation: require width 4 or 8
            t1 = mem64[stack + frame.d_width]
            if t1 == 4 then
                a0 = mem64[state + kyogre.ST_ARCH]
                if a0 == kyogre.ARCH_AARCH64 then
                    a1 = elf64_obj.R_AARCH64_ABS32
                else
                    a1 = elf64_obj.R_X86_64_32
                end
                a0 = p2
                a2 = t0
                a3 = mem64[state + kyogre.ST_EV_RADD]
                invoke core.emit_obj_reloc
                a0 = 0
                invoke sys.out_push_u32
                p2 += 4
                goto .lo_ed_nx
            end
            if t1 ~= 8 then
                a0 = mem64[p4 + kyogre.SN_FILE]
                t1 = mem64[stack + frame.d_item]
                a1 = mem64[t1 + kyogre.DI_LINE]
                addr.near @a2, .m_dat_rw
                invoke sys.diag_err
                goto .lo_ed_nx
            end
            a0 = mem64[state + kyogre.ST_ARCH]
            if a0 == kyogre.ARCH_AARCH64 then
                a1 = elf64_obj.R_AARCH64_ABS64
            else
                a1 = elf64_obj.R_X86_64_64
            end
            a0 = p2
            a2 = t0
            a3 = mem64[state + kyogre.ST_EV_RADD]
            invoke core.emit_obj_reloc
            a0 = 0
            invoke sys.out_push_u64
            p2 += 8
            goto .lo_ed_nx

        .lo_ed_lit:
            mem64[stack + frame.d_lo] = r0
            mem64[stack + frame.d_hi] = a1
            a0 := r0
            a2 = mem64[stack + frame.d_width]
            a2 <<= 3
            invoke sys.i128_fits_data_width
            if r0 == 0 then
                a0 = mem64[p4 + kyogre.SN_FILE]
                t1 = mem64[stack + frame.d_item]
                a1 = mem64[t1 + kyogre.DI_LINE]
                addr.near @a2, .m_lo_ovf
                invoke sys.diag_err
                goto .lo_ed_nx
            end
            a0 = mem64[stack + frame.d_lo]
            t0 = mem64[stack + frame.d_width]
            if t0 == 1 then
                invoke sys.out_push_byte
            else
                if t0 == 2 then
                    invoke sys.out_push_u16
                else
                    if t0 == 4 then
                        invoke sys.out_push_u32
                    else
                        invoke sys.out_push_u64
                    end
                end
            end
            t0 = mem64[stack + frame.d_width]
            p2 += t0
        .lo_ed_nx:
            t0 = mem64[stack + frame.d_idx]
            t0 += 1
            mem64[stack + frame.d_idx] = t0
            goto .lo_edl

        .lo_efil:
            t0 = mem64[p4 + kyogre.SN_ARG1]
            mem64[stack + frame.pad_n] = t0
            t1 = mem64[p1 + kyogre.RG_ATTRS]
            t1 &= 8
            if t1 == 0 then
                a0 = mem64[p4 + kyogre.SN_ARG2]
                a1 = t0
                invoke sys.out_fill
            end
            t0 = mem64[stack + frame.pad_n]
            p2 += t0
            goto .lo_es_nx

        .lo_ealn:
            t0 = mem64[p4 + kyogre.SN_ARG1]
            t1 = t0
            t1 -= 1
            t1 &= p2
            if t1 ~= 0 then
                t0 -= t1
                mem64[stack + frame.pad_n] = t0
                t1 = mem64[p1 + kyogre.RG_ATTRS]
                t1 &= 8
                if t1 == 0 then
                    a0 = mem64[p4 + kyogre.SN_ARG2]
                    a1 = t0
                    invoke sys.out_fill
                end
                t0 = mem64[stack + frame.pad_n]
                p2 += t0
            end
            goto .lo_es_nx

        .lo_epad:
            t0 = mem64[p4 + kyogre.SN_ARG1]
            if p2 >u t0 then
                a0 = mem64[p4 + kyogre.SN_FILE]
                a1 = mem64[p4 + kyogre.SN_LINE]
                addr.near @a2, .m_lo_pad
                invoke sys.diag_err
                goto .lo_es_nx
            end
            t0 -= p2
            mem64[stack + frame.pad_n] = t0
            t1 = mem64[p1 + kyogre.RG_ATTRS]
            t1 &= 8
            if t1 == 0 then
                a0 = mem64[p4 + kyogre.SN_ARG2]
                a1 = t0
                invoke sys.out_fill
            end
            t0 = mem64[stack + frame.pad_n]
            p2 += t0
            goto .lo_es_nx

        .lo_eres:
            t0 = mem64[p4 + kyogre.SN_OFFSET]
            if p2 <s t0 then
                p2 = t0
            end
            t0 = mem64[p4 + kyogre.SN_ARG1]
            p2 += t0

        .lo_es_nx:
            a0 = p0                     // reg_idx
            a1 = p4                     // Stmt*
            a2 = mem64[state + kyogre.ST_CUR_STMT_OFF]
            a3 = p2                     // off_after
            invoke debug_info.record_obj_stmt
            t0 = 0
            mem64[state + kyogre.ST_EVAL_FRAME] = t0
            p3 += 1
            goto .lo_es

        .lo_er_fin:
            // Save region payload (copy ST_OUT_BUF[0..len) into arena if non-nobits, else store cur_off)
            t0 = mem64[p1 + kyogre.RG_ATTRS]
            t0 &= 8
            if t0 ~= 0 then
                mem64[p1 + kyogre.RG_DATA_LEN] = p2
            else
                t1 = mem64[state + kyogre.ST_OUT_LEN]
                mem64[p1 + kyogre.RG_DATA_LEN] = t1
                if t1 ~= 0 then
                    a0 = t1
                    invoke sys.alloc
                    mem64[p1 + kyogre.RG_DATA_BUF] = r0
                    a1 = mem64[state + kyogre.ST_OUT_BUF]
                    a2 = mem64[p1 + kyogre.RG_DATA_LEN]
                    a3 = 0
                .lo_cp:
                    if a3 >=s a2 then
                        goto .lo_sym_sz
                    end
                    t0:32 = mem8[a1 + a3]
                    mem8[r0 + a3] = t0:32
                    a3 += 1
                    goto .lo_cp
                end
            end

        .lo_sym_sz:
            // Compute per-symbol byte size within this region
            p3 = 0
        .lo_ss_i:
            t0 = mem64[stack + frame.stmt_len]
            if p3 >=s t0 then
                goto .lo_er_nx
            end
            t0 = kyogre.SN_SIZE
            p4 = p3
            p4 *= t0
            t1 = mem64[p1 + kyogre.RG_STMTS]
            p4 += t1
            t0 = mem64[p4 + kyogre.SN_KIND]
            if t0 ~= kyogre.STMT_LABEL then
                goto .lo_ss_inx
            end
            a0 = mem64[p4 + kyogre.SN_ARG1]
            invoke core.sym_ptr
            mem64[stack + frame.ss_sym] = r0
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= 0 then
                goto .lo_ss_inx         // SYM_LABEL == 0
            end
            t0 = mem64[p4 + kyogre.SN_OFFSET]
            mem64[stack + frame.ss_off] = t0
            mem64[stack + frame.ss_next] = p2
            t0 = p3
            t0 += 1
            mem64[stack + frame.ss_j] = t0
        .lo_ss_j:
            t0 = mem64[stack + frame.ss_j]
            t1 = mem64[stack + frame.stmt_len]
            if t0 >=s t1 then
                goto .lo_ss_set
            end
            a1 = kyogre.SN_SIZE
            t0 *= a1
            t1 = mem64[p1 + kyogre.RG_STMTS]
            t0 += t1
            t1 = mem64[t0 + kyogre.SN_KIND]
            if t1 ~= kyogre.STMT_LABEL then
                goto .lo_ss_jnx
            end
            mem64[stack + frame.ss_st] = t0
            a0 = mem64[t0 + kyogre.SN_ARG1]
            invoke core.sym_ptr
            t0 = mem64[r0 + kyogre.SM_KIND]
            if t0 ~= 0 then
                goto .lo_ss_jnx
            end
            t0 = mem64[stack + frame.ss_st]
            t0 = mem64[t0 + kyogre.SN_OFFSET]
            t1 = mem64[stack + frame.ss_off]
            if t0 <=u t1 then
                goto .lo_ss_jnx
            end
            mem64[stack + frame.ss_next] = t0
            goto .lo_ss_set
        .lo_ss_jnx:
            t0 = mem64[stack + frame.ss_j]
            t0 += 1
            mem64[stack + frame.ss_j] = t0
            goto .lo_ss_j
        .lo_ss_set:
            t0 = mem64[stack + frame.ss_next]
            t1 = mem64[stack + frame.ss_off]
            t0 -= t1
            a1 = mem64[stack + frame.ss_sym]
            mem64[a1 + kyogre.SM_SYM_SIZE] = t0
        .lo_ss_inx:
            p3 += 1
            goto .lo_ss_i

        .lo_er_nx:
            p0 += 1
            goto .lo_er

        .lo_after_emit:
            t0 = -1
            mem64[state + kyogre.ST_EMIT_REG] = t0

            // Evaluate remaining SYM_CONST (including exported constants)
            p0 = 0
            p1 = mem64[state + kyogre.ST_SYM_LEN]
        .lo_cc:
            if p0 >=s p1 then
                goto .lo_asrt
            end
            a0 = p0
            invoke core.sym_ptr
            p2 = r0
            t0 = mem64[p2 + kyogre.SM_KIND]
            if t0 ~= kyogre.SYM_CONST then
                goto .lo_cc_nx
            end
            t0 = mem64[p2 + kyogre.SM_EVAL_ST]
            t1 = mem64[state + kyogre.ST_EVAL_GEN]
            t0 -= t1
            t0 -= 1
            if t0 <u 2 then
                goto .lo_cc_nx
            end
            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                t0 = mem64[p2 + kyogre.SM_MOD]
                if t0 ~= 0 then
                    t0 = mem64[p2 + kyogre.SM_OBJ_META]
                    t0 &= 1
                    if t0 == 0 then
                        goto .lo_cc_nx
                    end
                end
            end
            a0 = mem64[p2 + kyogre.SM_REG_IDX]
            if a0 >=s 0 then
                invoke core.reg_ptr
                t0 = mem64[r0 + kyogre.RG_EMITTED]
                if t0 == 0 then
                    goto .lo_cc_nx
                end
            end
            t0 = mem64[state + kyogre.ST_EVAL_GEN]
            t0 |= 1
            mem64[p2 + kyogre.SM_EVAL_ST] = t0
            t0 = mem64[p2 + kyogre.SM_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[p2 + kyogre.SM_PARENT]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = 1
            mem64[state + kyogre.ST_DOLLAR_INV] = t0
            a0 = mem64[p2 + kyogre.SM_ADDR]
            invoke expr.eval
            t0 = 0
            mem64[state + kyogre.ST_DOLLAR_INV] = t0
            if a3 == 0 then
                mem64[p2 + kyogre.SM_EVAL_ST] = t0
            else
                mem64[p2 + kyogre.SM_CACHE_LO] = r0
                mem64[p2 + kyogre.SM_CACHE_HI] = a1
                mem64[p2 + kyogre.SM_CACHE_FLG] = a2
                t0 = mem64[state + kyogre.ST_EVAL_GEN]
                t0 |= 2
                mem64[p2 + kyogre.SM_EVAL_ST] = t0
            end
        .lo_cc_nx:
            p0 += 1
            goto .lo_cc

        .lo_asrt:
            invoke core_decl.validate_asserts
            t0 = mem64[state + kyogre.ST_ERR_COUNT]
            if t0 ~= 0 then
                goto .lo_fail
            end
            invoke elf64_obj.write_object
            goto .lo_ret

        .lo_fail_clr:
            t0 = -1
            mem64[state + kyogre.ST_EMIT_REG] = t0
        .lo_fail:
            r0 = 0
        .lo_ret:
        end
        ret
    end
.m_exp_unem: byte "exported symbol belongs to an unemitted region", 0
.m_obj_64:   byte "'--format elf64-obj' only supports 64-bit instructions", 0
.m_dat_rop:  byte "relocation operator is not supported inside a data directive", 0
.m_dat_rw:   byte "relocatable symbol in data directive requires 'dword' or 'qword'", 0
.m_lo_conv:  byte "object layout did not converge", 0
.m_lo_ovf:   byte "data value out of range for directive width", 0
.m_lo_pad:   byte "'padto' overrun in region", 0

align 4
// next_match_id() -> ret0=unique match_id (1, 2, ...)
next_match_id:
    do portable
        let r0 @ abi.ret0
        r0 = mem64[state + kyogre.ST_NEXT_MID]
        r0 += 1
        mem64[state + kyogre.ST_NEXT_MID] = r0
        ret
    end

align 4
// record_match_case(arg0=RmcArgs*)
record_match_case:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let args @ abi.s0
        let reg @ abi.s1
        let new_cap @ abi.s2

        frame save abi.lr, abi.s0, abi.s1, abi.s2, align 16
            args = a0

            // Determine target: Region* if ST_ACT_REG >= 0, else State*
            a0 = mem64[state + kyogre.ST_ACT_REG]
            if a0 <s 0 then
                goto .mc_main_sink
            end
            invoke core.reg_ptr
            reg = r0
            t0 = mem64[reg + kyogre.RG_MCASE_LEN]
            t1 = mem64[reg + kyogre.RG_MCASE_CAP]
            if t0 >=s t1 then
                if t1 == 0 then
                    new_cap = 32
                else
                    new_cap = t1
                    new_cap <<= 1
                end
                a0 = new_cap
                a0 <<= 6
                invoke sys.alloc
                a1 = mem64[reg + kyogre.RG_MCASES]
                a2 = mem64[reg + kyogre.RG_MCASE_LEN]
                a2 <<= 6
                a3 = r0
                while a2 ~= 0 do
                    t0 = mem64[a1]
                    mem64[a3] = t0
                    a1 += 8
                    a3 += 8
                    a2 -= 8
                end
                mem64[reg + kyogre.RG_MCASES] = r0
                mem64[reg + kyogre.RG_MCASE_CAP] = new_cap
            end
            t0 = mem64[reg + kyogre.RG_MCASE_LEN]
            a1 = t0
            a1 <<= 6
            t1 = mem64[reg + kyogre.RG_MCASES]
            a1 += t1
            t1 = mem64[reg + kyogre.RG_STMT_LEN]
            mem64[a1 + kyogre.MC_STMT_IDX] = t1
            t0 += 1
            mem64[reg + kyogre.RG_MCASE_LEN] = t0
            goto .mc_copy_fields

        .mc_main_sink:
            t0 = mem64[state + kyogre.ST_MCASE_LEN]
            t1 = mem64[state + kyogre.ST_MCASE_CAP]
            if t0 >=s t1 then
                if t1 == 0 then
                    new_cap = 32
                else
                    new_cap = t1
                    new_cap <<= 1
                end
                a0 = new_cap
                a0 <<= 6
                invoke sys.alloc
                a1 = mem64[state + kyogre.ST_MCASES]
                a2 = mem64[state + kyogre.ST_MCASE_LEN]
                a2 <<= 6
                a3 = r0
                while a2 ~= 0 do
                    t0 = mem64[a1]
                    mem64[a3] = t0
                    a1 += 8
                    a3 += 8
                    a2 -= 8
                end
                mem64[state + kyogre.ST_MCASES] = r0
                mem64[state + kyogre.ST_MCASE_CAP] = new_cap
            end
            t0 = mem64[state + kyogre.ST_MCASE_LEN]
            a1 = t0
            a1 <<= 6
            t1 = mem64[state + kyogre.ST_MCASES]
            a1 += t1
            t1 = mem64[state + kyogre.ST_STMT_LEN]
            mem64[a1 + kyogre.MC_STMT_IDX] = t1
            t0 += 1
            mem64[state + kyogre.ST_MCASE_LEN] = t0

        .mc_copy_fields:
            t0 = mem64[args + RMC_MID]
            mem64[a1 + kyogre.MC_MID] = t0
            t0 = mem64[args + RMC_MOD]
            mem64[a1 + kyogre.MC_MOD] = t0
            t0 = mem64[args + RMC_SCOPE]
            mem64[a1 + kyogre.MC_SCOPE] = t0
            t0 = mem64[args + RMC_IS_ZERO]
            mem64[a1 + kyogre.MC_IS_ZERO] = t0
            t0 = mem64[args + RMC_EXPR]
            mem64[a1 + kyogre.MC_EXPR] = t0
            t0 = mem64[args + RMC_LINE]
            mem64[a1 + kyogre.MC_LINE] = t0
            t0 = mem64[args + RMC_FILE]
            mem64[a1 + kyogre.MC_FILE] = t0
        end
        ret
    end

align 4
// validate_match_cases(): reject relocatable/label-dependent and duplicate case constants
validate_match_cases:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let a4 @ abi.arg4
        let a5 @ abi.arg5
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let len @ abi.s0
        let mcases @ abi.s1
        let vals_arr @ abi.s2
        let idx @ abi.s3
        let mc @ abi.s4

        assert_distinct r0, a1
        assert_distinct r0, a2
        assert_distinct r0, a3
        assert_distinct a1, a2
        assert_distinct a1, a3
        assert_distinct a2, a3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(val_lo: u64, val_hi: u64, cur_mid: u64), align 16
            len = mem64[state + kyogre.ST_MCASE_LEN]
            if len == 0 then
                goto .vmc_ret
            end
            mcases = mem64[state + kyogre.ST_MCASES]
            a0 = len
            a0 <<= 5                    // len * 32 bytes ({lo(0), hi(8), valid(16)})
            invoke sys.alloc
            vals_arr = r0

            idx = 0
        .vmc_loop:
            if idx >=s len then
                goto .vmc_ret
            end
            mc = idx
            mc <<= 6
            mc += mcases
            t0 = mem64[mc + kyogre.MC_IS_ZERO]
            if t0 ~= 0 then
                t1 = 0
                mem64[stack + frame.val_lo] = t1
                mem64[stack + frame.val_hi] = t1
                goto .vmc_chk_dup
            end

            t0 = mem64[mc + kyogre.MC_MOD]
            mem64[state + kyogre.ST_CUR_MOD] = t0
            t0 = mem64[mc + kyogre.MC_SCOPE]
            mem64[state + kyogre.ST_CUR_SCOPE] = t0
            t0 = mem64[mc + kyogre.MC_FILE]
            mem64[state + kyogre.ST_CUR_FILE] = t0
            a0 = mem64[mc + kyogre.MC_STMT_IDX]
            t0 = mem64[state + kyogre.ST_STMT_LEN]
            if a0 <s t0 then
                invoke core.stmt_ptr
                t0 = mem64[r0 + kyogre.SN_OFFSET]
                t1 = mem64[state + kyogre.ST_ORG]
                t1 += t0
            else
                t1 = mem64[state + kyogre.ST_ORG]
            end
            mem64[state + kyogre.ST_CUR_DOLLAR] = t1
            a0 = mem64[mc + kyogre.MC_EXPR]
            invoke expr.eval
            if a3 == 0 then
                goto .vmc_nx
            end
            t0 = a2
            t0 &= kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
            if t0 ~= 0 then
                a0 = mem64[mc + kyogre.MC_FILE]
                a1 = mem64[mc + kyogre.MC_LINE]
                addr.near @a2, .m_mc_reloc
                invoke sys.diag_err
                goto .vmc_nx
            end
            mem64[stack + frame.val_lo] = r0
            mem64[stack + frame.val_hi] = a1

        .vmc_chk_dup:
            t0 = mem64[mc + kyogre.MC_MID]
            mem64[stack + frame.cur_mid] = t0
            a0 = 0                      // j = 0
        .vmc_dup_loop:
            if a0 >=s idx then
                goto .vmc_store
            end
            t0 = a0
            t0 <<= 5
            t0 += vals_arr
            t1 = mem64[t0 + 16]         // valid[j]
            if t1 == 0 then
                goto .vmc_dup_nx
            end
            a1 = a0
            a1 <<= 6
            a1 += mcases
            t1 = mem64[a1 + kyogre.MC_MID]
            a2 = mem64[stack + frame.cur_mid]
            if t1 ~= a2 then
                goto .vmc_dup_nx
            end
            t1 = mem64[t0]              // vals[j].lo
            a2 = mem64[stack + frame.val_lo]
            if t1 ~= a2 then
                goto .vmc_dup_nx
            end
            t1 = mem64[t0 + 8]          // vals[j].hi
            a2 = mem64[stack + frame.val_hi]
            if t1 ~= a2 then
                goto .vmc_dup_nx
            end
            a0 = mem64[mc + kyogre.MC_FILE]
            a1 = mem64[mc + kyogre.MC_LINE]
            addr.near @a2, .m_mc_dup
            invoke sys.diag_err
            goto .vmc_nx
        .vmc_dup_nx:
            a0 += 1
            goto .vmc_dup_loop

        .vmc_store:
            t0 = idx
            t0 <<= 5
            t0 += vals_arr
            t1 = mem64[stack + frame.val_lo]
            mem64[t0] = t1
            t1 = mem64[stack + frame.val_hi]
            mem64[t0 + 8] = t1
            t1 = 1
            mem64[t0 + 16] = t1
        .vmc_nx:
            idx += 1
            goto .vmc_loop

        .vmc_ret:
        end
        ret
    end

.m_mc_reloc: byte "relocatable or label-dependent expression is not allowed as a 'match' case constant", 0
.m_mc_dup:   byte "duplicate case constant in 'match' block", 0

align 4
// out_cpu_features(arg0=mask) — append "asimd" / "sse2+avx2+fma3" / "none" to ST_OUT_BUF
out_cpu_features:
    do portable
        let a0 @ abi.arg0
        let t0 @ abi.t0
        let mask @ abi.s0
        let emitted @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            mask = a0
            emitted = 0
            if mask == 0 then
                addr.near @a0, .s_none
                invoke sys.out_cstr
                goto .ocf_ret
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_ASIMD
            if t0 ~= 0 then
                addr.near @a0, core_decl.kf_asimd
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_SSE2
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_sse2
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_SSE41
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_sse41
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_AVX
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_avx
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_AVX2
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_avx2
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_FMA3
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_fma3
                invoke sys.out_cstr
                emitted = 1
            end

            t0 = mask
            t0 &= kyogre.CPU_FEAT_SHANI
            if t0 ~= 0 then
                if emitted ~= 0 then
                    a0:32 = '+'
                    invoke sys.out_push_byte
                end
                addr.near @a0, core_decl.kf_shani
                invoke sys.out_cstr
            end
        .ocf_ret:
        end
        ret
    end
.s_none: byte "none", 0

align 4
// write_map_file(arg0=map_path) -> ret0=0 on success, -1 on error
write_map_file:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let p0 @ abi.s0
        let p1 @ abi.s1
        let p2 @ abi.s2
        let p3 @ abi.s3
        let p4 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(map_path: u64, bin_len: u64, c_code: u64, c_data: u64, c_fill: u64, c_align: u64, c_padto: u64, any_pin: u64, pin_rec: u64, pin_reg: u64, mod_idx: u64, mod_len: u64, reg_idx: u64, reg_len: u64, mbytes: u64), align 16
            mem64[stack + frame.map_path] = a0
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.bin_len] = t0
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0   // reuse ST_OUT_BUF for map text

            // Accumulate breakdown: c_code, c_data, c_fill, c_align, c_padto
            mem64[stack + frame.c_code] = t0
            mem64[stack + frame.c_data] = t0
            mem64[stack + frame.c_fill] = t0
            mem64[stack + frame.c_align] = t0
            mem64[stack + frame.c_padto] = t0
            p0 = 0
            p1 = mem64[state + kyogre.ST_STMT_LEN]
        .wm_cnt:
            if p0 >=s p1 then
                goto .wm_hdr
            end
            a0 = p0
            invoke core.stmt_ptr
            t0 = mem64[r0 + kyogre.SN_KIND]
            t1 = mem64[r0 + kyogre.SN_SIZE_B]
            if t0 == kyogre.STMT_INSN then
                a1 = mem64[stack + frame.c_code]
                a1 += t1
                mem64[stack + frame.c_code] = a1
            else
                if t0 == kyogre.STMT_DATA then
                    a1 = mem64[stack + frame.c_data]
                    a1 += t1
                    mem64[stack + frame.c_data] = a1
                else
                    if t0 == kyogre.STMT_FILL then
                        a1 = mem64[stack + frame.c_fill]
                        a1 += t1
                        mem64[stack + frame.c_fill] = a1
                    else
                        if t0 == kyogre.STMT_ALIGN then
                            a1 = mem64[stack + frame.c_align]
                            a1 += t1
                            mem64[stack + frame.c_align] = a1
                        else
                            if t0 == kyogre.STMT_PADTO then
                                a1 = mem64[stack + frame.c_padto]
                                a1 += t1
                                mem64[stack + frame.c_padto] = a1
                            end
                        end
                    end
                end
            end
            p0 += 1
            goto .wm_cnt

        .wm_hdr:
            addr.near @a0, .wm_s_hdr
            invoke sys.out_cstr
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                addr.near @a0, .wm_s_a64
            else
                addr.near @a0, .wm_s_x86
            end
            invoke sys.out_cstr
            t0 = mem64[state + kyogre.ST_ABI]
            if t0 ~= 0 then
                addr.near @a0, .wm_s_abi
                invoke sys.out_cstr
                a0 = mem64[state + kyogre.ST_ABI_NAME]
                invoke sys.out_cstr
                a0:32 = '\n'
                invoke sys.out_push_byte
                // Emit active pins line if any pin is bound for ST_ABI
                p0 = mem64[state + kyogre.ST_PIN_LEN]
                if p0 ~= 0 then
                    t0 = 0
                    mem64[stack + frame.any_pin] = t0
                    p1 = 0
                .wm_pin_lp:
                    if p1 >=s p0 then
                        goto .wm_pin_end
                    end
                    a0 = p1
                    a0 <<= 6
                    t0 = mem64[state + kyogre.ST_PINS]
                    a0 += t0
                    mem64[stack + frame.pin_rec] = a0
                    invoke core_abi.pin_active_reg
                    if r0 >=s 0 then
                        mem64[stack + frame.pin_reg] = r0
                        t0 = mem64[stack + frame.any_pin]
                        if t0 == 0 then
                            addr.near @a0, .wm_s_pins
                        else
                            addr.near @a0, .wm_s_cmsp
                        end
                        invoke sys.out_cstr
                        t0 = mem64[stack + frame.pin_rec]
                        a0 = mem64[t0 + core_abi.PIN_NAME]
                        invoke sys.out_cstr
                        a0:32 = '='
                        invoke sys.out_push_byte
                        a0 = mem64[state + kyogre.ST_ABI]
                        a1 = mem64[stack + frame.pin_reg]
                        invoke core_abi.abi_phys_reg_name
                        a0 := r0
                        invoke sys.out_cstr
                        t0 = 1
                        mem64[stack + frame.any_pin] = t0
                    end
                    p1 += 1
                    goto .wm_pin_lp
                .wm_pin_end:
                    t0 = mem64[stack + frame.any_pin]
                    if t0 ~= 0 then
                        a0:32 = '\n'
                        invoke sys.out_push_byte
                    end
                end
            end
            t0 = mem64[state + kyogre.ST_GPU]
            if t0 ~= 0 then
                addr.near @a0, .wm_s_gpu
                invoke sys.out_cstr
                a0 = mem64[state + kyogre.ST_GPU_NAME]
                invoke sys.out_cstr
                a0:32 = '\n'
                invoke sys.out_push_byte
            end
            addr.near @a0, .wm_s_org
            invoke sys.out_cstr
            a0 = mem64[state + kyogre.ST_ORG]
            a1 = 16
            invoke sys.out_hex_pad
            addr.near @a0, .wm_s_req
            invoke sys.out_cstr

            // Aggregate requires across all emitted regions
            p0 = 0
            p1 = 0                      // emitted_feats
            p2 = mem64[state + kyogre.ST_REG_LEN]
        .wm_rf_lp:
            if p0 >=s p2 then
                goto .wm_rf_done
            end
            a0 = p0
            invoke core.reg_ptr
            t0 = mem64[r0 + kyogre.RG_EMITTED]
            if t0 ~= 0 then
                t1 = mem64[r0 + kyogre.RG_REQS]
                p1 |= t1
            end
            p0 += 1
            goto .wm_rf_lp
        .wm_rf_done:
            a0 = p1
            invoke out_cpu_features

            addr.near @a0, .wm_s_tot
            invoke sys.out_cstr
            a0 = mem64[stack + frame.bin_len]
            invoke sys.out_dec
            addr.near @a0, .wm_s_acc
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_code]
            t0 = mem64[stack + frame.c_data]
            a0 += t0
            t0 = mem64[stack + frame.c_fill]
            a0 += t0
            t0 = mem64[stack + frame.c_align]
            a0 += t0
            t0 = mem64[stack + frame.c_padto]
            a0 += t0
            invoke sys.out_dec
            addr.near @a0, .wm_s_bk1
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_code]
            invoke sys.out_dec
            addr.near @a0, .wm_s_bk2
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_data]
            invoke sys.out_dec
            addr.near @a0, .wm_s_bk3
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_fill]
            invoke sys.out_dec
            addr.near @a0, .wm_s_bk4
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_align]
            invoke sys.out_dec
            addr.near @a0, .wm_s_bk5
            invoke sys.out_cstr
            a0 = mem64[stack + frame.c_padto]
            invoke sys.out_dec

            t0 = mem64[state + kyogre.ST_GC_ENABLED]
            if t0 ~= 0 then
                addr.near @a0, .wm_s_gc1
                invoke sys.out_cstr
                a0 = mem64[state + kyogre.ST_GC_KEPT]
                invoke sys.out_dec
                a0:32 = '/'
                invoke sys.out_push_byte
                a0 = mem64[state + kyogre.ST_GC_KEPT]
                t0 = mem64[state + kyogre.ST_GC_PRUNED]
                a0 += t0
                invoke sys.out_dec
                addr.near @a0, .wm_s_gc2
                invoke sys.out_cstr
                a0 = mem64[state + kyogre.ST_GC_PRUNED]
                invoke sys.out_dec
                addr.near @a0, .wm_s_gc3
                invoke sys.out_cstr
                a0 = mem64[state + kyogre.ST_GC_STMTS_RM]
                invoke sys.out_dec
                addr.near @a0, .wm_s_gc4
                invoke sys.out_cstr
            end

            // ## Modules & Regions
            addr.near @a0, .wm_s_mods
            invoke sys.out_cstr
            t0 = 0
            mem64[stack + frame.mod_idx] = t0
            t0 = mem64[state + kyogre.ST_MOD_LEN]
            mem64[stack + frame.mod_len] = t0
        .wm_mod_lp:
            p0 = mem64[stack + frame.mod_idx]
            t0 = mem64[stack + frame.mod_len]
            if p0 >=s t0 then
                goto .wm_syms
            end
            // Sum bytes for mod p0
            p1 = 0                      // mbytes
            p2 = 0
            p3 = mem64[state + kyogre.ST_STMT_LEN]
        .wm_mb_lp:
            if p2 >=s p3 then
                goto .wm_mb_done
            end
            a0 = p2
            invoke core.stmt_ptr
            t0 = mem64[r0 + kyogre.SN_MOD]
            if t0 == p0 then
                t1 = mem64[r0 + kyogre.SN_SIZE_B]
                p1 += t1
            end
            p2 += 1
            goto .wm_mb_lp
        .wm_mb_done:
            mem64[stack + frame.mbytes] = p1
            addr.near @a0, .wm_s_mod
            invoke sys.out_cstr
            a0 = p0
            invoke core.mod_ptr
            p4 = r0
            a0 = mem64[p4 + kyogre.MOD_NAME]
            invoke sys.out_cstr
            addr.near @a0, .wm_s_sp2
            invoke sys.out_cstr
            a0 = mem64[stack + frame.mbytes]
            invoke sys.out_dec
            addr.near @a0, .wm_s_bop
            invoke sys.out_cstr
            a0 = mem64[p4 + kyogre.MOD_PATH]
            invoke debug_info.map_path
            a0 := r0
            invoke sys.out_cstr
            addr.near @a0, .wm_s_cln
            invoke sys.out_cstr

            // Regions belonging to mod p0
            t0 = 0
            mem64[stack + frame.reg_idx] = t0
            t0 = mem64[state + kyogre.ST_REG_LEN]
            mem64[stack + frame.reg_len] = t0
        .wm_reg_lp:
            p1 = mem64[stack + frame.reg_idx]
            t0 = mem64[stack + frame.reg_len]
            if p1 >=s t0 then
                goto .wm_mod_nx
            end
            a0 = p1
            invoke core.reg_ptr
            p4 = r0
            t0 = mem64[p4 + kyogre.RG_MOD]
            if t0 ~= p0 then
                goto .wm_reg_nx
            end
            // Sum bytes for region p1 (address-only regions use their reservation cursor).
            t0 = mem64[p4 + kyogre.RG_ATTRS]
            t0 &= kyogre.REG_ATTR_ADDRESS
            if t0 ~= 0 then
                p2 = mem64[p4 + kyogre.RG_DATA_LEN]
            else
                p2 = 0
                p3 = 0
            .wm_rb_lp:
                t0 = mem64[state + kyogre.ST_STMT_LEN]
                if p3 >=s t0 then
                    goto .wm_rb_done
                end
                a0 = p3
                invoke core.stmt_ptr
                t0 = mem64[r0 + kyogre.SN_SRC_REG]
                if t0 == p1 then
                    t1 = mem64[r0 + kyogre.SN_SIZE_B]
                    p2 += t1
                end
                p3 += 1
                goto .wm_rb_lp
            end
        .wm_rb_done:
            mem64[stack + frame.mbytes] = p2
            addr.near @a0, .wm_s_reg
            invoke sys.out_cstr
            a0 = mem64[p4 + kyogre.RG_NAME]
            invoke sys.out_cstr
            addr.near @a0, .wm_s_sp2
            invoke sys.out_cstr
            a0 = mem64[stack + frame.mbytes]
            invoke sys.out_dec
            t0 = mem64[p4 + kyogre.RG_ATTRS]
            t0 &= kyogre.REG_ATTR_ADDRESS
            if t0 ~= 0 then
                addr.near @a0, .wm_s_address
            else
                t1 = mem64[p4 + kyogre.RG_EMITTED]
                if t1 ~= 0 then
                    addr.near @a0, .wm_s_em
                else
                    addr.near @a0, .wm_s_unem
                end
            end
            invoke sys.out_cstr
            p3 = mem64[p4 + kyogre.RG_REQS]
            if p3 ~= 0 then
                addr.near @a0, .wm_s_rreq
                invoke sys.out_cstr
                a0 = p3
                invoke out_cpu_features
            end
            a0:32 = '\n'
            invoke sys.out_push_byte
        .wm_reg_nx:
            p1 += 1
            mem64[stack + frame.reg_idx] = p1
            goto .wm_reg_lp
        .wm_mod_nx:
            p0 += 1
            mem64[stack + frame.mod_idx] = p0
            goto .wm_mod_lp

        .wm_syms:
            addr.near @a0, .wm_s_syms
            invoke sys.out_cstr
            p0 = 0
            p1 = mem64[state + kyogre.ST_SYM_LEN]
        .wm_sym_lp:
            if p0 >=s p1 then
                goto .wm_write
            end
            a0 = p0
            invoke core.sym_ptr
            p2 = r0
            t0 = mem64[p2 + kyogre.SM_KIND]
            if t0 == kyogre.SYM_ALIAS then
                a0 = p0
                invoke core.resolve_alias_sym
                if r0 <s 0 then
                    goto .wm_sym_nx
                end
                a0 := r0
                invoke core.sym_ptr
                p3 = r0
                t0 = mem64[p3 + kyogre.SM_KIND]
                if t0 ~= kyogre.SYM_LABEL then
                    goto .wm_sym_nx
                end
            else
                if t0 ~= kyogre.SYM_LABEL then
                    goto .wm_sym_nx
                end
                p3 = p2
            end
            t0 = mem64[p3 + kyogre.SM_ADDR_DEF]
            if t0 == 0 then
                goto .wm_sym_nx
            end
            addr.near @a0, .wm_s_0x
            invoke sys.out_cstr
            a0 = mem64[p3 + kyogre.SM_ADDR]
            a1 = 16
            invoke sys.out_hex_pad
            addr.near @a0, .wm_s_sp2
            invoke sys.out_cstr
            a0 = mem64[p2 + kyogre.SM_MOD]
            invoke core.mod_ptr
            a0 = mem64[r0 + kyogre.MOD_NAME]
            invoke sys.out_cstr
            a0:32 = '.'
            invoke sys.out_push_byte
            a0 = mem64[p2 + kyogre.SM_NAME]
            invoke sys.out_cstr
            a0:32 = '\n'
            invoke sys.out_push_byte
        .wm_sym_nx:
            p0 += 1
            goto .wm_sym_lp

        .wm_write:
            a0 = mem64[stack + frame.map_path]
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_file
        end
        ret
    end

.wm_s_hdr:     byte "# Kyogre Binary Map\narch:       ", 0
.wm_s_a64:     byte "aarch64\n", 0
.wm_s_x86:     byte "x86\n", 0
.wm_s_abi:     byte "abi:        ", 0
.wm_s_pins:    byte "pins:       ", 0
.wm_s_cmsp:    byte ", ", 0
.wm_s_gpu:     byte "gpu:        ", 0
.wm_s_org:     byte "org:        0x", 0
.wm_s_req:     byte "\nrequires:   ", 0
.wm_s_tot:     byte "\ntotal:      ", 0
.wm_s_acc:     byte " bytes (accounted: ", 0
.wm_s_bk1:     byte " bytes)\nbreakdown:  code=", 0
.wm_s_bk2:     byte "  data=", 0
.wm_s_bk3:     byte "  fill=", 0
.wm_s_bk4:     byte "  align-pad=", 0
.wm_s_bk5:     byte "  padto-pad=", 0
.wm_s_gc1:     byte "\ngc:         kept ", 0
.wm_s_gc2:     byte " imported routines, pruned ", 0
.wm_s_gc3:     byte " (", 0
.wm_s_gc4:     byte " stmts)", 0
.wm_s_mods:    byte "\n\n## Modules & Regions\n", 0
.wm_s_mod:     byte "module ", 0
.wm_s_sp2:     byte "  ", 0
.wm_s_bop:     byte " bytes  (", 0
.wm_s_cln:     byte ")\n", 0
.wm_s_reg:     byte "  region ", 0
.wm_s_em:      byte " bytes  [emitted]", 0
.wm_s_unem:    byte " bytes  [unemitted]", 0
.wm_s_address: byte " bytes  [address-only]", 0
.wm_s_rreq:    byte "  requires=", 0
.wm_s_syms:    byte "\n## Symbols\n", 0
.wm_s_0x:      byte "0x", 0

align 4
// ---- Makefile Dependency File (`--depfile <file>`) ----
// out_dep_escaped(arg0=cstr) — emits path with Make-special characters escaped
out_dep_escaped:
    do portable
        let a0 @ abi.arg0
        let ptr @ abi.s0
        let cur_c @ abi.s1

        frame save abi.lr, abi.s0, abi.s1, align 16
            ptr = a0
        .ode_lp:
            cur_c:32 = mem8[ptr]
            if cur_c:32 == 0 then
                goto .ode_ret
            end
            ptr += 1
            if cur_c:32 == ' ' then
                a0:32 = '\\'
                invoke sys.out_push_byte
                a0:32 = cur_c:32
                invoke sys.out_push_byte
                goto .ode_lp
            end
            if cur_c:32 == '#' then
                a0:32 = '\\'
                invoke sys.out_push_byte
                a0:32 = cur_c:32
                invoke sys.out_push_byte
                goto .ode_lp
            end
            if cur_c:32 == '$' then
                a0:32 = '$'
                invoke sys.out_push_byte
                a0:32 = '$'
                invoke sys.out_push_byte
                goto .ode_lp
            end
            a0:32 = cur_c:32
            invoke sys.out_push_byte
            goto .ode_lp
        .ode_ret:
        end
        ret
    end

align 4
// write_depfile(arg0=dep_path, arg1=out_path) -> ret0=0 on success, -1 on error
write_depfile:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let t0 @ abi.t0
        let dep_path @ abi.s0
        let dep_list @ abi.s1
        let dep_len @ abi.s2
        let idx @ abi.s3

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, align 16
            dep_path = a0
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0   // reuse ST_OUT_BUF for depfile text

            // Emit "<out_path>:"
            a0 = a1
            invoke out_dep_escaped
            a0:32 = ':'
            invoke sys.out_push_byte

            // Emit " <dep>" for each recorded input file
            dep_list = mem64[state + kyogre.ST_DEP_LIST]
            dep_len = mem64[state + kyogre.ST_DEP_LEN]
            idx = 0
        .wd_lp1:
            if idx >=s dep_len then
                goto .wd_nl1
            end
            a0:32 = ' '
            invoke sys.out_push_byte
            a0 = mem64[dep_list + idx * 8]
            invoke out_dep_escaped
            idx += 1
            goto .wd_lp1
        .wd_nl1:
            a0:32 = '\n'
            invoke sys.out_push_byte

            // Emit empty phony rules "<dep>:\n" (like gcc -MP) so deleted/renamed deps don't break make
            idx = 0
        .wd_lp2:
            if idx >=s dep_len then
                goto .wd_write
            end
            a0 = mem64[dep_list + idx * 8]
            invoke out_dep_escaped
            a0:32 = ':'
            invoke sys.out_push_byte
            a0:32 = '\n'
            invoke sys.out_push_byte
            idx += 1
            goto .wd_lp2

        .wd_write:
            a0 = dep_path
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_file
        end
        ret
    end

align 4
// ---- Expanded Assembly Listing (`--list <file>`) ----
// out_origin(arg0=mod_idx, arg1=reg_idx) — emits "<mod>" or "<mod>.<reg>"
out_origin:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let r0 @ abi.ret0
        let reg_idx @ abi.s0

        frame save abi.lr, abi.s0, align 16
            reg_idx = a1
            invoke core.mod_ptr
            a0 = mem64[r0 + kyogre.MOD_NAME]
            invoke sys.out_cstr
            if reg_idx >=s 0 then
                a0:32 = '.'
                invoke sys.out_push_byte
                a0 = reg_idx
                invoke core.reg_ptr
                a0 = mem64[r0 + kyogre.RG_NAME]
                invoke sys.out_cstr
            end
        end
        ret
    end

align 4
// out_src_line(arg0=mod_idx, arg1=line_num, arg2=file_path, arg3=cache_ptr_or_null)
// Emits "; <file>:<line> | <src>\n" if found.
// Optional 24-byte cache {src_base, line_num, byte_ptr} avoids O(lines^2) rescans.
out_src_line:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let line_num @ abi.s0
        let file_path @ abi.s1
        let src_ptr @ abi.s2
        let line_len @ abi.s3
        let cache_ptr @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            line_num = a1
            file_path = a2
            cache_ptr = a3
            if line_num <=s 0 then
                goto .osl_ret
            end
            if a0 <s 0 then
                goto .osl_ret
            end
            t0 = mem64[state + kyogre.ST_MOD_LEN]
            if a0 >=s t0 then
                goto .osl_ret
            end
            invoke core.mod_ptr
            line_len = mem64[r0 + kyogre.MOD_SRC] // holds src_base until .osl_found
            if line_len == 0 then
                goto .osl_ret
            end
            // Resume from cached (src_base, line, ptr) when scanning forward in same buffer
            src_ptr = line_len
            t0 = 1
            if cache_ptr ~= 0 then
                t1 = mem64[cache_ptr]
                if t1 == line_len then
                    t1 = mem64[cache_ptr + 8]
                    if t1 >s 0 then
                        if t1 <=s line_num then
                            t0 = t1
                            src_ptr = mem64[cache_ptr + 16]
                        end
                    end
                end
            end
        .osl_find:
            if t0 == line_num then
                goto .osl_found
            end
            t1:32 = mem8[src_ptr]
            if t1:32 == 0 then
                goto .osl_ret
            end
            src_ptr += 1
            if t1:32 == '\n' then
                t0 += 1
            end
            goto .osl_find
        .osl_found:
            if cache_ptr ~= 0 then
                mem64[cache_ptr] = line_len
                mem64[cache_ptr + 8] = line_num
                mem64[cache_ptr + 16] = src_ptr
            end
            // Measure line length up to \r, \n, or NUL (cap 255)
            line_len = 0
        .osl_len:
            if line_len >=s 255 then
                goto .osl_emit
            end
            t1:32 = mem8[src_ptr + line_len]
            if t1:32 == 0 then
                goto .osl_emit
            end
            if t1:32 == '\n' then
                goto .osl_emit
            end
            if t1:32 == '\r' then
                goto .osl_emit
            end
            line_len += 1
            goto .osl_len
        .osl_emit:
            addr.near @a0, .osl_pfx
            invoke sys.out_cstr
            a0 = file_path
            invoke debug_info.map_path
            a0 := r0
            invoke sys.out_cstr
            a0:32 = ':'
            invoke sys.out_push_byte
            a0 = line_num
            invoke sys.out_dec
            addr.near @a0, .osl_bar
            invoke sys.out_cstr
            a0 = src_ptr
            a1 = line_len
            invoke sys.out_bytes
            a0:32 = '\n'
            invoke sys.out_push_byte
        .osl_ret:
        end
        ret
    end
.osl_pfx: byte "; ", 0
.osl_bar: byte " | ", 0

align 4
// out_pad_to(arg0=col_start_out_len, arg1=target_width)
out_pad_to:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let t0 @ abi.t0

        frame save abi.lr, align 16
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            t0 -= a0
            if t0 <s a1 then
                a1 -= t0
                a0:32 = ' '
                invoke sys.out_fill
            end
        end
        ret
    end

align 4
// we_emit_one_stmt(arg0=Stmt*, arg1=data_buf, arg2=data_len, arg3=base_org)
we_emit_one_stmt:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let stmt @ abi.s0
        let data_buf @ abi.s1
        let off @ abi.s2
        let sz @ abi.s3
        let col_start @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(data_len: u64, base_org: u64), align 16
            stmt = a0
            data_buf = a1
            mem64[stack + frame.data_len] = a2
            mem64[stack + frame.base_org] = a3

            t0 = mem64[stmt + kyogre.SN_SUGAR]
            if t0 == 0 then
                goto .weo_ret
            end
            t0 = mem64[stmt + kyogre.SN_KIND]
            if t0 == 0 then
                addr.near @a0, .we_lpfx
                invoke sys.out_cstr
                a0 = mem64[stmt + kyogre.SN_ARG1]
                invoke sys.out_dec
                addr.near @a0, .we_lsfx
                invoke sys.out_cstr
                goto .weo_ret
            end
            if t0 ~= kyogre.STMT_INSN then
                goto .weo_ret
            end
            sz = mem64[stmt + kyogre.SN_SIZE_B]
            if sz == 0 then
                goto .weo_ret
            end
            if data_buf == 0 then
                goto .weo_ret
            end
            off = mem64[stmt + kyogre.SN_OFFSET]
            t0 = off
            t0 += sz
            t1 = mem64[stack + frame.data_len]
            if t0 >u t1 then
                goto .weo_ret
            end
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                if sz ~= 4 then
                    goto .weo_ret
                end
            end

            a0:32 = '\t'
            invoke sys.out_push_byte
            col_start = mem64[state + kyogre.ST_OUT_LEN]
            t0 = mem64[stack + frame.base_org]
            t0 += off                   // addr
            t1 = mem64[state + kyogre.ST_ARCH]
            if t1 == kyogre.ARCH_AARCH64 then
                a0:32 = mem32[data_buf + off]
                a1 = t0
                invoke a64_dis.disasm_one
            else
                a0 = data_buf
                a0 += off
                a1 = sz
                a2 = t0
                a3 = mem64[stmt + kyogre.SN_BITS]
                invoke x86_dis.disasm_one
            end

            a0 = col_start
            a1 = 28
            invoke out_pad_to
            addr.near @a0, .we_cmt
            invoke sys.out_cstr
            a0 = mem64[stmt + kyogre.SN_FILE]
            if a0 == 0 then
                addr.near @a0, .we_mem
            else
                invoke debug_info.map_path
                a0 := r0
            end
            invoke sys.out_cstr
            a0:32 = ':'
            invoke sys.out_push_byte
            a0 = mem64[stmt + kyogre.SN_LINE]
            invoke sys.out_dec
            a0:32 = '\n'
            invoke sys.out_push_byte
        .weo_ret:
        end
        ret
    end
.we_cmt:  byte " // ", 0
.we_mem:  byte "<mem>", 0
.we_lpfx: byte ".L", 0
.we_lsfx: byte ":\n", 0

align 4
// write_expand_stdout()
// Prints all sugar/mechanical expanded labels & concrete instructions to stdout.
write_expand_stdout:
    do portable
        let a0 @ abi.arg0
        a0 = 0
        tail_invoke write_expand_to
    end

align 4
// write_expand_to(arg0=out_path_or_0) -> ret0=0 on success, non-zero on write error
// Prints all sugar/mechanical expanded labels & concrete instructions to out_path (or stdout if 0 or "-").
// Supports both flat binary (`bin`) and relocatable ELF64 object (`obj`) modes.
// Preserves ST_OUT_BUF bytes & ST_OUT_LEN.
write_expand_to:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let p0 @ abi.s0
        let p1 @ abi.s1
        let p2 @ abi.s2
        let p3 @ abi.s3
        let p4 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(bin_copy: u64, bin_len: u64, reg_rec: u64, reg_stmts: u64, reg_slen: u64, out_path: u64, ret_val: u64), align 16
            mem64[stack + frame.out_path] = a0
            p0 = mem64[state + kyogre.ST_OUT_BUF]
            p1 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.bin_len] = p1

            // Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
            a0 = p1
            invoke sys.alloc
            mem64[stack + frame.bin_copy] = r0
            a1 = p0
            a2 = p1
            a3 = r0
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a3] = t0
                a1 += 8
                a3 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0:32 = mem8[a1]
                mem8[a3] = t0:32
                a1 += 1
                a3 += 1
                a2 -= 1
            end
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0

            t0 = mem64[state + kyogre.ST_OUT_FMT]
            if t0 == kyogre.FMT_ELF64_OBJ then
                goto .we_obj
            end

            // Flat binary mode: walk ST_STMTS[0..ST_STMT_LEN)
            p2 = 0
            p3 = mem64[state + kyogre.ST_STMT_LEN]
        .we_lp:
            if p2 >=s p3 then
                goto .we_flush
            end
            a0 = p2
            invoke core.stmt_ptr
            a0 := r0
            a1 = mem64[stack + frame.bin_copy]
            a2 = mem64[stack + frame.bin_len]
            a3 = mem64[state + kyogre.ST_ORG]
            invoke we_emit_one_stmt
            p2 += 1
            goto .we_lp

            // ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN)
        .we_obj:
            p2 = 0
            p3 = mem64[state + kyogre.ST_REG_LEN]
        .we_rlp:
            if p2 >=s p3 then
                goto .we_flush
            end
            a0 = p2
            invoke core.reg_ptr
            mem64[stack + frame.reg_rec] = r0
            t0 = mem64[r0 + kyogre.RG_EMITTED]
            if t0 == 0 then
                goto .we_rnx
            end
            t0 = mem64[r0 + kyogre.RG_STMTS]
            mem64[stack + frame.reg_stmts] = t0
            t0 = mem64[r0 + kyogre.RG_STMT_LEN]
            mem64[stack + frame.reg_slen] = t0
            p4 = 0
        .we_rslp:
            t0 = mem64[stack + frame.reg_slen]
            if p4 >=s t0 then
                goto .we_rnx
            end
            t1 = kyogre.SN_SIZE
            a0 = p4
            a0 *= t1
            t1 = mem64[stack + frame.reg_stmts]
            a0 += t1
            t1 = mem64[stack + frame.reg_rec]
            a1 = mem64[t1 + kyogre.RG_DATA_BUF]
            a2 = mem64[t1 + kyogre.RG_DATA_LEN]
            a3 = 0
            invoke we_emit_one_stmt
            p4 += 1
            goto .we_rslp
        .we_rnx:
            p2 += 1
            goto .we_rlp

        .we_flush:
            t0 = 0
            mem64[stack + frame.ret_val] = t0
            a0 = mem64[stack + frame.out_path]
            t1 = 0
            if a0 ~= 0 then
                t0:32 = mem8[a0]
                if t0:32 == '-' then
                    t0:32 = mem8[a0 + 1]
                    if t0:32 == 0 then
                        t1 = 1
                    end
                end
            else
                t1 = 1
            end
            if t1 ~= 0 then
                a0 = 1                      // stdout
                a1 = mem64[state + kyogre.ST_OUT_BUF]
                a2 = mem64[state + kyogre.ST_OUT_LEN]
                if a2 ~= 0 then
                    invoke sys.write_fd
                end
            else
                a1 = mem64[state + kyogre.ST_OUT_BUF]
                a2 = mem64[state + kyogre.ST_OUT_LEN]
                invoke sys.write_file
                mem64[stack + frame.ret_val] = r0
            end
            // Restore original binary bytes into ST_OUT_BUF & ST_OUT_LEN
            a1 = mem64[stack + frame.bin_copy]
            a2 = mem64[stack + frame.bin_len]
            a3 = mem64[state + kyogre.ST_OUT_BUF]
            mem64[state + kyogre.ST_OUT_LEN] = a2
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a3] = t0
                a1 += 8
                a3 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0:32 = mem8[a1]
                mem8[a3] = t0:32
                a1 += 1
                a3 += 1
                a2 -= 1
            end
            r0 = mem64[stack + frame.ret_val]
        end
        ret
    end

align 4
// write_list_file(arg0=list_path) -> ret0=0 on success, -1 on error
// Preserves ST_OUT_LEN = bin_len on return so subsequent --map sees exact binary size.
write_list_file:
    do portable
        let a0 @ abi.arg0
        let a1 @ abi.arg1
        let a2 @ abi.arg2
        let a3 @ abi.arg3
        let r0 @ abi.ret0
        let t0 @ abi.t0
        let t1 @ abi.t1
        let p0 @ abi.s0
        let p1 @ abi.s1
        let p2 @ abi.s2
        let p3 @ abi.s3
        let p4 @ abi.s4

        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(list_path: u64, bin_copy: u64, bin_len: u64, last_reg: u64, last_file: u64, last_line: u64, last_mod: u64, col_start: u64, hex_show: u64, hex_j: u64, addr: u64, st_off: u64, st_sz: u64, src_cache: u64[3]), align 16
            mem64[stack + frame.list_path] = a0
            p0 = mem64[state + kyogre.ST_OUT_BUF]
            p1 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.bin_len] = p1

            // Copy binary bytes into arena before reusing ST_OUT_BUF
            a0 = p1
            invoke sys.alloc
            mem64[stack + frame.bin_copy] = r0
            a1 = p0
            a2 = p1
            a3 = r0
            while a2 >=u 8 do
                t0 = mem64[a1]
                mem64[a3] = t0
                a1 += 8
                a3 += 8
                a2 -= 8
            end
            while a2 ~= 0 do
                t0:32 = mem8[a1]
                mem8[a3] = t0:32
                a1 += 1
                a3 += 1
                a2 -= 1
            end
            t0 = 0
            mem64[state + kyogre.ST_OUT_LEN] = t0

            // Header
            addr.near @a0, .wl_hdr1
            invoke sys.out_cstr
            t0 = mem64[state + kyogre.ST_ARCH]
            if t0 == kyogre.ARCH_AARCH64 then
                addr.near @a0, .wl_a64
            else
                addr.near @a0, .wl_x86
            end
            invoke sys.out_cstr
            addr.near @a0, .wl_hdr2
            invoke sys.out_cstr
            a0 = mem64[state + kyogre.ST_ORG]
            invoke sys.out_hex_raw
            addr.near @a0, .wl_hdr3
            invoke sys.out_cstr
            a0 = mem64[stack + frame.bin_len]
            invoke sys.out_dec
            addr.near @a0, .wl_hdr4
            invoke sys.out_cstr

            t0 = -2
            mem64[stack + frame.last_reg] = t0
            t0 = 0
            mem64[stack + frame.last_file] = t0
            mem64[stack + frame.src_cache] = t0
            mem64[stack + frame.src_cache + 8] = t0
            mem64[stack + frame.src_cache + 16] = t0
            t0 = -1
            mem64[stack + frame.last_line] = t0
            mem64[stack + frame.last_mod] = t0

            p0 = 0                      // i = 0
            p1 = mem64[state + kyogre.ST_STMT_LEN]
        .wl_lp:
            if p0 >=s p1 then
                goto .wl_finish
            end
            a0 = p0
            invoke core.stmt_ptr
            p2 = r0                     // Stmt* st
            p3 = mem64[p2 + kyogre.SN_KIND]
            if p3 == kyogre.STMT_ANCHOR then
                goto .wl_nx
            end

            // Check region transition
            p4 = mem64[p2 + kyogre.SN_SRC_REG]
            t0 = mem64[stack + frame.last_reg]
            if p4 ~= t0 then
                if p4 >=s 0 then
                    addr.near @a0, .wl_remit
                    invoke sys.out_cstr
                    a0 = mem64[p2 + kyogre.SN_MOD]
                    a1 = p4
                    invoke out_origin
                    addr.near @a0, .wl_sp_lp
                    invoke sys.out_cstr
                    a0 = mem64[p2 + kyogre.SN_MOD]
                    invoke core.mod_ptr
                    a0 = mem64[r0 + kyogre.MOD_PATH]
                    invoke debug_info.map_path
                    a0 := r0
                    invoke sys.out_cstr
                    addr.near @a0, .wl_rend2
                    invoke sys.out_cstr
                else
                    if t0 >=s 0 then
                        addr.near @a0, .wl_regend
                        invoke sys.out_cstr
                    end
                end
                mem64[stack + frame.last_reg] = p4
                t0 = -1
                mem64[stack + frame.last_line] = t0
            end

            // Check source line change
            a2 = mem64[p2 + kyogre.SN_FILE]
            if a2 ~= 0 then
                a1 = mem64[p2 + kyogre.SN_LINE]
                a0 = mem64[p2 + kyogre.SN_MOD]
                t0 = mem64[stack + frame.last_file]
                if a2 == t0 then
                    t0 = mem64[stack + frame.last_line]
                    if a1 == t0 then
                        t0 = mem64[stack + frame.last_mod]
                        if a0 == t0 then
                            goto .wl_stmt
                        end
                    end
                end
                mem64[stack + frame.last_file] = a2
                mem64[stack + frame.last_line] = a1
                mem64[stack + frame.last_mod] = a0
                addr_stack @a3, frame.src_cache
                invoke out_src_line
            end

        .wl_stmt:
            t0 = mem64[state + kyogre.ST_ORG]
            t1 = mem64[p2 + kyogre.SN_OFFSET]
            mem64[stack + frame.st_off] = t1
            t0 += t1                    // addr = org + st->offset
            mem64[stack + frame.addr] = t0

            if p3 == kyogre.STMT_LABEL then
                goto .wl_label
            end
            if p3 == kyogre.STMT_INSN then
                goto .wl_insn
            end
            if p3 == kyogre.STMT_DATA then
                goto .wl_data
            end

            // STMT_FILL / STMT_ALIGN / STMT_PADTO
            a0 = t0
            a1 = 16
            invoke sys.out_hex_pad
            a0:32 = ' '
            a1 = 28
            invoke sys.out_fill
            if p3 == kyogre.STMT_FILL then
                addr.near @a0, .wl_s_fill
            else
                if p3 == kyogre.STMT_ALIGN then
                    addr.near @a0, .wl_s_align
                else
                    addr.near @a0, .wl_s_padto
                end
            end
            invoke sys.out_cstr
            a0 = mem64[p2 + kyogre.SN_SIZE_B]
            invoke sys.out_dec
            addr.near @a0, .wl_s_bhex
            invoke sys.out_cstr
            a0 = mem64[p2 + kyogre.SN_ARG2]
            a0 &= 0xff
            a1 = 2
            invoke sys.out_hex_pad
            addr.near @a0, .wl_s_padt
            invoke sys.out_cstr
            goto .wl_trail_loc

        .wl_label:
            a0 = t0
            a1 = 16
            invoke sys.out_hex_pad
            a0:32 = ' '
            a1 = 28
            invoke sys.out_fill
            a0 = mem64[p2 + kyogre.SN_ARG1]
            invoke core.sym_ptr
            p4 = r0
            t0 = mem64[p4 + kyogre.SM_KIND]
            if t0 == kyogre.SYM_PRIVATE_LABEL then
                addr.near @a0, .wl_s_dotL
                invoke sys.out_cstr
                a0 = mem64[p2 + kyogre.SN_ARG1]
                invoke sys.out_dec
                addr.near @a0, .wl_s_lext
                invoke sys.out_cstr
            else
                a0 = mem64[p4 + kyogre.SM_NAME]
                invoke sys.out_cstr
                addr.near @a0, .wl_s_lcol
                invoke sys.out_cstr
            end
            a0 = mem64[p2 + kyogre.SN_MOD]
            a1 = mem64[p2 + kyogre.SN_SRC_REG]
            invoke out_origin
            a0:32 = '\n'
            invoke sys.out_push_byte
            goto .wl_nx

        .wl_insn:
            a0 = t0
            a1 = 16
            invoke sys.out_hex_pad
            addr.near @a0, .wl_sp2
            invoke sys.out_cstr
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.col_start] = t0
            p4 = mem64[p2 + kyogre.SN_SIZE_B]
            mem64[stack + frame.st_sz] = p4
            t0 = 10
            if p4 <=s t0 then
                t0 = p4
            end
            mem64[stack + frame.hex_show] = t0
            t0 = 0
            mem64[stack + frame.hex_j] = t0
        .wl_ih_lp:
            t0 = mem64[stack + frame.hex_j]
            t1 = mem64[stack + frame.hex_show]
            if t0 >=s t1 then
                goto .wl_ih_dot
            end
            a1 = mem64[stack + frame.st_off]
            a1 += t0
            a2 = mem64[stack + frame.bin_len]
            if a1 >=s a2 then
                goto .wl_ih_dot
            end
            a2 = mem64[stack + frame.bin_copy]
            a0:32 = mem8[a2 + a1]
            a1 = 2
            invoke sys.out_hex_pad
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.hex_j]
            t0 += 1
            mem64[stack + frame.hex_j] = t0
            goto .wl_ih_lp
        .wl_ih_dot:
            if p4 >s 10 then
                addr.near @a0, .wl_dots
                invoke sys.out_cstr
            end
            a0 = mem64[stack + frame.col_start]
            a1 = 26
            invoke out_pad_to
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.col_start] = t0
            t0 = mem64[stack + frame.st_off]
            t1 = t0
            t1 += p4
            a1 = mem64[stack + frame.bin_len]
            if t1 >u a1 then
                goto .wl_dis_inv
            end
            a2 = mem64[stack + frame.bin_copy]
            a1 = mem64[state + kyogre.ST_ARCH]
            if a1 == kyogre.ARCH_AARCH64 then
                if p4 ~= 4 then
                    goto .wl_dis_inv
                end
                a0:32 = mem32[a2 + t0]
                a1 = mem64[stack + frame.addr]
                invoke a64_dis.disasm_one
            else
                a0 = a2
                a0 += t0
                a1 = p4
                a2 = mem64[stack + frame.addr]
                a3 = mem64[p2 + kyogre.SN_BITS]
                invoke x86_dis.disasm_one
            end
            goto .wl_dis_pad
        .wl_dis_inv:
            addr.near @a0, .wl_inv
            invoke sys.out_cstr
        .wl_dis_pad:
            a0 = mem64[stack + frame.col_start]
            a1 = 33
            invoke out_pad_to
            t0 = mem64[p2 + kyogre.SN_SUGAR]
            if t0 == 0 then
                addr.near @a0, .wl_s_raw
            else
                addr.near @a0, .wl_s_ext
            end
            invoke sys.out_cstr
            goto .wl_trail_loc

        .wl_data:
            a0 = t0
            a1 = 16
            invoke sys.out_hex_pad
            addr.near @a0, .wl_sp2
            invoke sys.out_cstr
            t0 = mem64[state + kyogre.ST_OUT_LEN]
            mem64[stack + frame.col_start] = t0
            p4 = mem64[p2 + kyogre.SN_SIZE_B]
            t0 = 8
            if p4 <=s t0 then
                t0 = p4
            end
            mem64[stack + frame.hex_show] = t0
            t0 = 0
            mem64[stack + frame.hex_j] = t0
        .wl_dh_lp:
            t0 = mem64[stack + frame.hex_j]
            t1 = mem64[stack + frame.hex_show]
            if t0 >=s t1 then
                goto .wl_dh_dot
            end
            a1 = mem64[stack + frame.st_off]
            a1 += t0
            a2 = mem64[stack + frame.bin_len]
            if a1 >=s a2 then
                goto .wl_dh_dot
            end
            a2 = mem64[stack + frame.bin_copy]
            a0:32 = mem8[a2 + a1]
            a1 = 2
            invoke sys.out_hex_pad
            a0:32 = ' '
            invoke sys.out_push_byte
            t0 = mem64[stack + frame.hex_j]
            t0 += 1
            mem64[stack + frame.hex_j] = t0
            goto .wl_dh_lp
        .wl_dh_dot:
            if p4 >s 8 then
                addr.near @a0, .wl_dots
                invoke sys.out_cstr
            end
            a0 = mem64[stack + frame.col_start]
            a1 = 26
            invoke out_pad_to
            t0 = mem64[p2 + kyogre.SN_ARG1]
            if t0 == 1 then
                addr.near @a0, .wl_s_byte
            else
                if t0 == 2 then
                    addr.near @a0, .wl_s_word
                else
                    if t0 == 4 then
                        addr.near @a0, .wl_s_dword
                    else
                        addr.near @a0, .wl_s_qword
                    end
                end
            end
            invoke sys.out_cstr
            a0 = p4
            invoke sys.out_dec
            addr.near @a0, .wl_s_dat
            invoke sys.out_cstr

        .wl_trail_loc:
            a0 = mem64[p2 + kyogre.SN_MOD]
            a1 = mem64[p2 + kyogre.SN_SRC_REG]
            invoke out_origin
            addr.near @a0, .wl_sp_lp
            invoke sys.out_cstr
            a0 = mem64[p2 + kyogre.SN_FILE]
            if a0 == 0 then
                addr.near @a0, .wl_s_mem
            else
                invoke debug_info.map_path
                a0 := r0
            end
            invoke sys.out_cstr
            a0:32 = ':'
            invoke sys.out_push_byte
            a0 = mem64[p2 + kyogre.SN_LINE]
            invoke sys.out_dec
            addr.near @a0, .wl_s_rpn
            invoke sys.out_cstr

        .wl_nx:
            p0 += 1
            goto .wl_lp

        .wl_finish:
            a0 = mem64[stack + frame.list_path]
            a1 = mem64[state + kyogre.ST_OUT_BUF]
            a2 = mem64[state + kyogre.ST_OUT_LEN]
            invoke sys.write_file
            // Restore ST_OUT_LEN = bin_len so --map sees exact binary byte count
            t0 = mem64[stack + frame.bin_len]
            mem64[state + kyogre.ST_OUT_LEN] = t0
        end
        ret
    end

.wl_hdr1:    byte "; Kyogre Expanded Assembly Listing (arch=", 0
.wl_a64:     byte "aarch64", 0
.wl_x86:     byte "x86", 0
.wl_hdr2:    byte ", org=0x", 0
.wl_hdr3:    byte ", size=", 0
.wl_hdr4:    byte " bytes)\n", 0
.wl_remit:   byte "\n; === emit ", 0
.wl_sp_lp:   byte " (", 0
.wl_rend2:   byte ") ===\n", 0
.wl_regend:  byte "; === end region ===\n", 0
.wl_sp2:     byte "  ", 0
.wl_dots:    byte "...", 0
.wl_inv:     byte "<invalid>", 0
.wl_s_lcol:  byte ":  ; ", 0
.wl_s_dotL:  byte ".L", 0
.wl_s_lext:  byte ":  ; [ext] ", 0
.wl_s_raw:   byte "; [raw] ", 0
.wl_s_ext:   byte "; [ext] ", 0
.wl_s_byte:  byte "byte     (", 0
.wl_s_word:  byte "word     (", 0
.wl_s_dword: byte "dword    (", 0
.wl_s_qword: byte "qword    (", 0
.wl_s_dat:   byte " bytes)  ; [data] ", 0
.wl_s_fill:  byte "fill       ", 0
.wl_s_align: byte "align      ", 0
.wl_s_padto: byte "padto      ", 0
.wl_s_bhex:  byte " bytes (0x", 0
.wl_s_padt:  byte ")  ; [pad] ", 0
.wl_s_mem:   byte "<mem>", 0
.wl_s_rpn:   byte ")\n", 0
