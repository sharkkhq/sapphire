// x86-64 SSE2..SSE4.1 & VEX AVX/AVX2/FMA3 Encoder & Disassembler
// Portable assembly (aapcs64 + sysv_x64).

// SimdTbl entry (16 bytes):
//   [0]  = name cstr*
//   [8]  = packed u64:
//          bits  0..7  : op
//          bits  8..15 : store_op (0 if none)
//          bits 16..18 : map (1=0F, 2=0F38, 3=0F3A)
//          bits 20..21 : pp  (0=none, 1=66, 2=F3, 3=F2)
//          bit  24     : has_imm8
//          bit  25     : is_2op_vex
//          bit  26     : allow_256
//          bit  27     : vex_w
//          bit  28     : half_dst_256
//          bit  29     : half_src_256

// ApplyRmArgs (56 bytes): caller-owned parameter record for apply_rm_op(args*)
ARO_INSN = 0
ARO_OP   = 8
ARO_MODE = 16
ARO_ES   = 24
ARO_MEM  = 32
ARO_RCLS = 40
ARO_MSZ  = 48
ARO_SIZE = 56

// XSimdEncCtx (128 bytes): shared by try_encode and its enc_* helpers
// Prefix [0..56) matches ApplyRmArgs so helpers can pass ctx* directly to apply_rm_op.
XSC_INSN     = 0
XSC_ARO_OP   = 8
XSC_MODE     = 16
XSC_ES       = 24
XSC_MEM      = 32
XSC_ARO_RCLS = 40
XSC_ARO_MSZ  = 48
XSC_BEST     = 56
XSC_MNEM     = 64
XSC_NOPS     = 72
XSC_O0       = 80
XSC_O1       = 88
XSC_O2       = 96
XSC_O3       = 104
XSC_IS_VEX   = 112
XSC_BASE_MN  = 120
XSC_SIZE     = 128

// XSimdDisCtx (72 bytes): shared by disasm_simd_op and its disasm_simd_* helpers
XDC_DC     = 0
XDC_MAP    = 8
XDC_PP     = 16
XDC_OP     = 24
XDC_IS_VEX = 32
XDC_PFX    = 40
XDC_IS_YMM = 48
XDC_VSZ    = 56
XDC_VVVV   = 64
XDC_SIZE   = 72

// ============================================================================
// Portable Contracts (all self-contained helpers + entire disassembler;
// apply_rm_op / enc_* / try_encode call x86_enc.resolve_mem / expr.eval and
// are verified standalone on both ABIs in tests/difftest/test_wp17_x86_simd.sh)
// ============================================================================

contract set_vex
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5
    clobbers  abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract set_mand_pp
    inputs    abi.arg0, abi.arg1
    clobbers  abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract set_legacy_op
    inputs    abi.arg0, abi.arg1, abi.arg2
    clobbers  abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract finish_cand
    inputs    abi.arg0, abi.arg1, state
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
    stack_max 192
    stack_net 0
end
contract check_imm8
    inputs    abi.arg0
    outputs   abi.ret0, abi.ret1
    clobbers  abi.arg0, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract tbl_expect_msz
    inputs    abi.arg0, abi.arg1
    outputs   abi.ret0
    clobbers  abi.arg2, abi.arg3, abi.t0, flags
    stack_max 0
    stack_net 0
end
contract out_vreg
    inputs    abi.arg0, abi.arg1, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract out_mm
    inputs    abi.arg0, state
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret0, abi.t0, abi.t1, flags
    stack_max 128
    stack_net 0
end
contract disasm_simd_1op
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_simd_vex_m2
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 448
    stack_net 0
end
contract disasm_simd_vex_m3
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_simd_shifts_cvt
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_simd_msk_pextr
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_simd_tbl
    inputs    abi.arg0, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 384
    stack_net 0
end
contract disasm_simd_op
    inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
    outputs   abi.ret0
    clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.ret1, abi.t0, abi.t1, flags
    stack_max 576
    stack_net 0
end
if_arch aarch64
    contract apply_rm_op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 640
        stack_net 0
    end
    contract enc_0op_1op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_fma_bcast
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_perm_gather
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_vex_extr_p4
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_legacy
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_vex
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_simd
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_packed_shifts
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_conv_msk
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_movdq
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract enc_pextr_pinsr_mmx
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 896
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, x8, flags
        stack_max 1280
        stack_net 0
    end
elseif_arch x86
    contract apply_rm_op
        inputs    abi.arg0, state
        outputs   abi.ret0
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 640
        stack_net 0
    end
    contract enc_0op_1op
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_fma_bcast
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_vex_perm_gather
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_vex_extr_p4
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_legacy
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_vex
        inputs    abi.arg0, abi.arg1, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_tbl_simd
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1024
        stack_net 0
    end
    contract enc_packed_shifts
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_conv_msk
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_movdq
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract enc_pextr_pinsr_mmx
        inputs    abi.arg0, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 896
        stack_net 0
    end
    contract try_encode
        inputs    abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, state
        outputs   abi.ret0, abi.ret1
        clobbers  abi.arg0, abi.arg1, abi.arg2, abi.arg3, abi.arg4, abi.arg5, abi.t0, abi.t1, flags
        stack_max 1280
        stack_net 0
    end
end

align 4
// Helper: set_vex(es*, map, pp, L, W, vvvv)
set_vex:
    do portable
        let es_p @ abi.arg0, map @ abi.arg1, pp @ abi.arg2, vl @ abi.arg3, vw @ abi.arg4, vv @ abi.arg5
        let rex @ abi.t0
        rex = mem64[es_p + x86_enc.ES_REX]
        rex |= 0x100            // use_vex
        map &= 31
        map <<= 12
        rex |= map
        pp &= 3
        pp <<= 18
        rex |= pp
        vl &= 1
        vl <<= 20
        rex |= vl
        vw &= 1
        vw <<= 21
        rex |= vw
        vv &= 15
        vv <<= 24
        rex |= vv
        mem64[es_p + x86_enc.ES_REX] = rex
        ret
    end

// Helper: set_mand_pp(es*, pp)
set_mand_pp:
    do portable
        let es_p @ abi.arg0, pp @ abi.arg1, tbl @ abi.arg2, bv @ abi.arg3, pfx @ abi.t0
        addr.near @tbl, t_pp_pfx
        bv = mem8[tbl + pp]
        if bv ~= 0 then
            pfx = mem64[es_p + x86_enc.ES_PFX]
            bv <<= 8
            pfx |= bv
            mem64[es_p + x86_enc.ES_PFX] = pfx
        end
        ret
    end

// Helper: set_legacy_op(es*, map, op)
set_legacy_op:
    do portable
        let es_p @ abi.arg0, map @ abi.arg1, op @ abi.arg2, tmp @ abi.arg3, v @ abi.t0
        if map == 1 then
            tmp = 2
            mem64[es_p + x86_enc.ES_OPLEN] = tmp
            v = op
            v <<= 8
            v |= 0x0f
            mem64[es_p + x86_enc.ES_OP0] = v
        else
            tmp = 3
            mem64[es_p + x86_enc.ES_OPLEN] = tmp
            v = 0x38
            if map == 3 then
                v = 0x3a
            end
            v <<= 8
            v |= 0x0f
            op <<= 16
            v |= op
            mem64[es_p + x86_enc.ES_OP0] = v
        end
        ret
    end

// Helper: finish_cand(es*, best*) -> (1, 1)
finish_cand:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, r0 @ abi.ret0, r1 @ abi.ret1
        let s_best @ abi.s0
        frame save abi.lr, abi.s0, locals(f_cand: u8[32]), align 16
            s_best = a1
            addr_stack @a1, frame.f_cand
            invoke x86_enc.build_cand
            a0 = s_best
            addr_stack @a1, frame.f_cand
            invoke x86_enc.cand_consider
            r0 = 1
            r1 = 1
        end
        ret
    end

// Helper: check_imm8(val) -> (u8 @ ret0, ok @ ret1)
check_imm8:
    do portable
        let val @ abi.arg0, r0 @ abi.ret0, r1 @ abi.ret1, lo @ abi.t0
        assert_distinct val, r1
        lo = -128
        if val <s lo then
            r0 := val
            r1 = 0
        elseif val >s 255 then
            r0 := val
            r1 = 0
        else
            val &= 255
            r0 := val
            r1 = 1
        end
        ret
    end

// Helper: tbl_expect_msz(packed, is256) -> expect_msz
// Uses SF_MSZ (bits 33..35: 0=default, 1=1B, 2=2B, 3=4B, 4=8B, 5=16B, 6=8B/32B) and SF_HSRC.
tbl_expect_msz:
    do portable
        let packed @ abi.arg0, is256 @ abi.arg1, r0 @ abi.ret0
        let msz @ abi.arg2, tmp @ abi.arg3, tbl @ abi.t0
        msz = packed
        msz >>= 33
        msz &= 7
        if msz == 0 then
            tmp = packed
            tmp >>= 29
            tmp &= 1
            if tmp ~= 0 then
                r0 = 8
                if is256 ~= 0 then
                    r0 = 16
                end
            else
                r0 = 16
                if is256 ~= 0 then
                    r0 = 32
                end
            end
        elseif msz == 6 then
            r0 = 8
            if is256 ~= 0 then
                r0 = 32
            end
        else
            addr.near @tbl, t_msz_bytes
            msz = mem8[tbl + msz]
            tmp = packed
            tmp >>= 29
            tmp &= 1
            if tmp ~= 0 then
                if is256 ~= 0 then
                    msz <<= 1
                end
            end
            r0 = msz
        end
        ret
    end

// Helper: apply_rm_op(args: ApplyRmArgs*) -> status (0=unmatched, 1=ok, 2=err)
// expect_rcls: >0 exact reg class, -1 any GP reg, -2 XMM or YMM, -3 MEM ONLY, -4 GP32 or GP64 (64-bit)
// expect_msz : >0 require XO_SZHINT==0 or ==expect_msz, 0 any mem size, -1 REG ONLY
apply_rm_op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_args @ abi.s0, s_op @ abi.s1
        frame save abi.lr, abi.s0, abi.s1, align 16
            s_args = a0
            s_op = mem64[s_args + ARO_OP]
            t0 = mem64[s_op + x86_enc.XO_KIND]
            if t0 == x86_enc.XOP_REG then
                t0 = mem64[s_args + ARO_RCLS]
                a1 = mem64[s_op + x86_enc.XO_RCLS]
                a2 = 0 // matched
                t1 = -3
                if t0 == t1 then
                    a2 = 0
                else
                    t1 = -1
                    if t0 == t1 then
                        a0 = a1
                        invoke x86_enc.is_gp
                        if r0 ~= 0 then
                            a2 = 1
                        end
                    else
                        t1 = -2
                        if t0 == t1 then
                            if a1 == x86_enc.XR_XMM then
                                a2 = 1
                            elseif a1 == x86_enc.XR_YMM then
                                a2 = 1
                            end
                        else
                            t1 = -4
                            if t0 == t1 then
                                if a1 == x86_enc.XR_GP32 then
                                    a2 = 1
                                elseif a1 == x86_enc.XR_GP64 then
                                    t0 = mem64[s_args + ARO_MODE]
                                    if t0 == 64 then
                                        a2 = 1
                                    end
                                end
                            elseif a1 == t0 then
                                a2 = 1
                            end
                        end
                    end
                end
                if a2 ~= 0 then
                    a0 = mem64[s_args + ARO_ES]
                    a1 = mem64[s_op + x86_enc.XO_RCLS]
                    a2 = mem64[s_op + x86_enc.XO_RNUM]
                    invoke x86_enc.es_apply_rm_reg
                    r0 = 1
                else
                    r0 = 0
                end
            elseif t0 == x86_enc.XOP_MEM then
                t0 = mem64[s_args + ARO_MSZ]
                t1 = -1
                if t0 == t1 then
                    r0 = 0
                else
                    a2 = 1
                    if t0 ~= 0 then
                        t1 = mem64[s_op + x86_enc.XO_SZHINT]
                        if t1 ~= 0 then
                            if t1 ~= t0 then
                                a2 = 0
                            end
                        end
                    end
                    if a2 == 0 then
                        r0 = 0
                    else
                        a0 = mem64[s_args + ARO_INSN]
                        a1 = s_op
                        a2 = mem64[s_args + ARO_MODE]
                        a3 = mem64[s_args + ARO_MEM]
                        invoke x86_enc.resolve_mem
                        if r0 == 0 then
                            r0 = 2
                        else
                            a1 = mem64[s_args + ARO_MEM]
                            t0 = mem64[a1 + x86_enc.EM_VALID]
                            if t0 == 0 then
                                r0 = 2
                            else
                                a0 = mem64[s_args + ARO_ES]
                                invoke x86_enc.es_apply_rm_mem
                                r0 = 1
                            end
                        end
                    end
                end
            else
                r0 = 0
            end
        end
        ret
    end
// ---- Encoder Helper 0: 0-op emms & 1-op memory-only ([v]ldmxcsr/[v]stmxcsr, clflush, prefetch*) ----
// enc_0op_1op(ctx: XSimdEncCtx*) -> (handled, ok)
enc_0op_1op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_ext @ abi.s2, s_msz @ abi.s3, s_mn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            t0 = mem64[s_ctx + XSC_NOPS]
            if t0 == 0 then
                a0 = mem64[s_ctx + XSC_MNEM]
                addr.near @a1, s_emms
                invoke sys.streq
                if r0 == 0 then
                    r0 = 0
                    r1 = 0
                else
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = mem64[s_ctx + XSC_INSN]
                    a2 = mem64[s_ctx + XSC_MODE]
                    invoke x86_enc.es_init
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = 1
                    a2 = 0x77
                    invoke set_legacy_op
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = mem64[s_ctx + XSC_BEST]
                    invoke finish_cand
                end
            elseif t0 == 1 then
                s_mn = mem64[s_ctx + XSC_MNEM]
                s_op = 0xae
                s_ext = 2
                s_msz = 4
                a0 = mem64[s_ctx + XSC_BASE_MN]
                addr.near @a1, s_ldmxcsr
                invoke sys.streq
                if r0 == 0 then
                    s_ext = 3
                    a0 = mem64[s_ctx + XSC_BASE_MN]
                    addr.near @a1, s_stmxcsr
                    invoke sys.streq
                end
                if r0 == 0 then
                    t0 = mem64[s_ctx + XSC_IS_VEX]
                    if t0 == 0 then
                        s_ext = 7
                        s_msz = 1
                        a0 = s_mn
                        addr.near @a1, s_clflush
                        invoke sys.streq
                        if r0 == 0 then
                            s_op = 0x18
                            s_ext = 0
                            a0 = s_mn
                            addr.near @a1, s_prefetchnta
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_ext = 1
                            a0 = s_mn
                            addr.near @a1, s_prefetcht0
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_ext = 2
                            a0 = s_mn
                            addr.near @a1, s_prefetcht1
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_ext = 3
                            a0 = s_mn
                            addr.near @a1, s_prefetcht2
                            invoke sys.streq
                        end
                    end
                end
                if r0 == 0 then
                    r0 = 0
                    r1 = 0
                else
                    a0 = mem64[s_ctx + XSC_O0]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    if t0 ~= x86_enc.XOP_MEM then
                        r0 = 0
                        r1 = 0
                    else
                        a0 = mem64[s_ctx + XSC_ES]
                        a1 = mem64[s_ctx + XSC_INSN]
                        a2 = mem64[s_ctx + XSC_MODE]
                        invoke x86_enc.es_init
                        a0 = mem64[s_ctx + XSC_ES]
                        t0 = mem64[s_ctx + XSC_IS_VEX]
                        if t0 ~= 0 then
                            a1 = 1
                            a2 = 0
                            a3 = 0
                            a4 = 0
                            a5 = 0
                            invoke set_vex
                            a0 = mem64[s_ctx + XSC_ES]
                            t0 = 1
                            mem64[a0 + x86_enc.ES_OPLEN] = t0
                            mem64[a0 + x86_enc.ES_OP0] = s_op
                        else
                            a1 = 1
                            a2 = s_op
                            invoke set_legacy_op
                        end
                        a0 = mem64[s_ctx + XSC_ES]
                        t0 = s_ext
                        t0 <<= 16
                        mem64[a0 + x86_enc.ES_MODRM] = t0
                        t0 = mem64[s_ctx + XSC_O0]
                        mem64[s_ctx + XSC_ARO_OP] = t0
                        t0 = -3
                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                        mem64[s_ctx + XSC_ARO_MSZ] = s_msz
                        a0 = s_ctx
                        invoke apply_rm_op
                        if r0 == 0 then
                            r0 = 0
                            r1 = 0
                        elseif r0 == 2 then
                            r0 = 1
                            r1 = 0
                        else
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_BEST]
                            invoke finish_cand
                        end
                    end
                end
            else
                r0 = 0
                r1 = 0
            end
        end
        ret
    end

// ---- Encoder Helper 1a/1b: VEX FMA3 & Broadcasts ----
// enc_vex_fma_bcast(ctx: XSimdEncCtx*) -> (handled, ok)
enc_vex_fma_bcast:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_w @ abi.s2, s_sc @ abi.s3, s_mn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_mn = mem64[s_ctx + XSC_MNEM]
            t0 = mem64[s_ctx + XSC_NOPS]
            r0 = 0
            r1 = 0

            // 1a. FMA3: vfm{add,sub} / vfnm{add,sub} / vfm{addsub,subadd} + {132,213,231} + {ps,pd,ss,sd}
            if t0 == 3 then
                t1 = mem8[s_mn + 1]
                if t1 == 'f' then
                    // Parse is_n (a2), p (a0), kind (a3: 0=add,1=sub,2=addsub,3=subadd)
                    t1 = mem8[s_mn + 2]
                    a2 = 0 // is_n
                    a0 = 0 // p (0 = mismatch)
                    if t1 == 'm' then
                        a0 = s_mn
                        a0 += 3
                    elseif t1 == 'n' then
                        t1 = mem8[s_mn + 3]
                        if t1 == 'm' then
                            a2 = 1
                            a0 = s_mn
                            a0 += 4
                        end
                    end
                    if a0 ~= 0 then
                        a3 = -1 // kind
                        t0 = mem8[a0]
                        t1 = mem8[a0 + 1]
                        a1 = mem8[a0 + 2]
                        if t0 == 'a' then
                            if t1 == 'd' then
                                if a1 == 'd' then
                                    a3 = 0
                                    a0 += 3
                                    if a2 == 0 then
                                        t0 = mem8[a0]
                                        if t0 == 's' then
                                            t1 = mem8[a0 + 1]
                                            a1 = mem8[a0 + 2]
                                            if t1 == 'u' then
                                                if a1 == 'b' then
                                                    a3 = 2
                                                    a0 += 3
                                                else
                                                    a3 = -1
                                                end
                                            else
                                                a3 = -1
                                            end
                                        end
                                    end
                                end
                            end
                        elseif t0 == 's' then
                            if t1 == 'u' then
                                if a1 == 'b' then
                                    a3 = 1
                                    a0 += 3
                                    if a2 == 0 then
                                        t0 = mem8[a0]
                                        if t0 == 'a' then
                                            t1 = mem8[a0 + 1]
                                            a1 = mem8[a0 + 2]
                                            if t1 == 'd' then
                                                if a1 == 'd' then
                                                    a3 = 3
                                                    a0 += 3
                                                else
                                                    a3 = -1
                                                end
                                            else
                                                a3 = -1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        if a3 >=s 0 then
                            // Match "132" (0x98), "213" (0xA8), "231" (0xB8)
                            t0 = mem8[a0]
                            t1 = mem8[a0 + 1]
                            a1 = mem8[a0 + 2]
                            s_op = 0
                            if t0 == '1' then
                                if t1 == '3' then
                                    if a1 == '2' then
                                        s_op = 0x98
                                    end
                                end
                            elseif t0 == '2' then
                                if t1 == '1' then
                                    if a1 == '3' then
                                        s_op = 0xa8
                                    end
                                elseif t1 == '3' then
                                    if a1 == '1' then
                                        s_op = 0xb8
                                    end
                                end
                            end
                            if s_op ~= 0 then
                                a0 += 3
                                t0 = mem8[a0]
                                t1 = mem8[a0 + 1]
                                a1 = mem8[a0 + 2]
                                if a1 == 0 then
                                    s_w = -1
                                    s_sc = -1
                                    if t0 == 'p' then
                                        s_sc = 0
                                    elseif t0 == 's' then
                                        s_sc = 1
                                    end
                                    if t1 == 's' then
                                        s_w = 0
                                    elseif t1 == 'd' then
                                        s_w = 1
                                    end
                                    if s_sc >=s 0 then
                                        if s_w >=s 0 then
                                            // Validate o0, o1 regs
                                            a0 = mem64[s_ctx + XSC_O0]
                                            a1 = mem64[s_ctx + XSC_O1]
                                            t0 = mem64[a0 + x86_enc.XO_KIND]
                                            t1 = mem64[a1 + x86_enc.XO_KIND]
                                            a4 = 0 // valid
                                            if t0 == x86_enc.XOP_REG then
                                                if t1 == x86_enc.XOP_REG then
                                                    t0 = mem64[a0 + x86_enc.XO_RCLS]
                                                    t1 = mem64[a1 + x86_enc.XO_RCLS]
                                                    if t0 == t1 then
                                                        if t0 == x86_enc.XR_XMM then
                                                            a4 = 1
                                                        elseif t0 == x86_enc.XR_YMM then
                                                            if s_sc == 0 then
                                                                a4 = 1
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                            if a4 ~= 0 then
                                                if a3 >=s 2 then
                                                    if s_sc ~= 0 then
                                                        a4 = 0
                                                    else
                                                        s_op -= 2
                                                        a3 -= 2
                                                        s_op += a3
                                                    end
                                                else
                                                    a2 <<= 2
                                                    s_op += a2
                                                    a3 <<= 1
                                                    s_op += a3
                                                    s_op += s_sc
                                                end
                                            end
                                            if a4 ~= 0 then
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_INSN]
                                                a2 = mem64[s_ctx + XSC_MODE]
                                                invoke x86_enc.es_init
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = 2
                                                a2 = 1
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a3 = 0
                                                if t1 == x86_enc.XR_YMM then
                                                    a3 = 1
                                                end
                                                a4 = s_w
                                                t0 = mem64[s_ctx + XSC_O1]
                                                a5 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke set_vex
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                                mem64[a0 + x86_enc.ES_OP0] = s_op
                                                t0 = mem64[s_ctx + XSC_O0]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_reg_fld
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                mem64[s_ctx + XSC_ARO_RCLS] = t1
                                                a1 = 16
                                                if t1 == x86_enc.XR_YMM then
                                                    a1 = 32
                                                end
                                                if s_sc ~= 0 then
                                                    a1 = 4
                                                    if s_w ~= 0 then
                                                        a1 = 8
                                                    end
                                                end
                                                mem64[s_ctx + XSC_ARO_MSZ] = a1
                                                t0 = mem64[s_ctx + XSC_O2]
                                                mem64[s_ctx + XSC_ARO_OP] = t0
                                                a0 = s_ctx
                                                invoke apply_rm_op
                                                if r0 == 0 then
                                                    r0 = 0
                                                    r1 = 0
                                                elseif r0 == 2 then
                                                    r0 = 1
                                                    r1 = 0
                                                    goto .done
                                                else
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    a1 = mem64[s_ctx + XSC_BEST]
                                                    invoke finish_cand
                                                    goto .done
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            elseif t0 == 2 then
                // 1b. Broadcasts: vbroadcastss/sd/f128/i128, vpbroadcastb/w/d/q
                a0 = mem64[s_ctx + XSC_O0]
                t0 = mem64[a0 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t1 = mem64[a0 + x86_enc.XO_RCLS]
                    a4 = 0
                    if t1 == x86_enc.XR_XMM then
                        a4 = 1
                    elseif t1 == x86_enc.XR_YMM then
                        a4 = 1
                    end
                    if a4 ~= 0 then
                        s_op = 0
                        s_w = 0   // msz
                        s_sc = 0  // rcls
                        a0 = s_mn
                        addr.near @a1, s_vbroadcastss
                        invoke sys.streq
                        if r0 ~= 0 then
                            s_op = 0x18
                            s_w = 4
                            s_sc = x86_enc.XR_XMM
                        else
                            a0 = s_mn
                            addr.near @a1, s_vbroadcastsd
                            invoke sys.streq
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + XSC_O0]
                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                if t1 == x86_enc.XR_YMM then
                                    s_op = 0x19
                                    s_w = 8
                                    s_sc = x86_enc.XR_XMM
                                end
                            else
                                a0 = s_mn
                                addr.near @a1, s_vpbroadcastb
                                invoke sys.streq
                                if r0 ~= 0 then
                                    s_op = 0x78
                                    s_w = 1
                                    s_sc = x86_enc.XR_XMM
                                else
                                    a0 = s_mn
                                    addr.near @a1, s_vpbroadcastw
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        s_op = 0x79
                                        s_w = 2
                                        s_sc = x86_enc.XR_XMM
                                    else
                                        a0 = s_mn
                                        addr.near @a1, s_vpbroadcastd
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            s_op = 0x58
                                            s_w = 4
                                            s_sc = x86_enc.XR_XMM
                                        else
                                            a0 = s_mn
                                            addr.near @a1, s_vpbroadcastq
                                            invoke sys.streq
                                            if r0 ~= 0 then
                                                s_op = 0x59
                                                s_w = 8
                                                s_sc = x86_enc.XR_XMM
                                            else
                                                a0 = s_mn
                                                addr.near @a1, s_vbroadcastf128
                                                invoke sys.streq
                                                if r0 ~= 0 then
                                                    t0 = mem64[s_ctx + XSC_O0]
                                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                    if t1 == x86_enc.XR_YMM then
                                                        s_op = 0x1a
                                                        s_w = 16
                                                        s_sc = -3
                                                    end
                                                else
                                                    a0 = s_mn
                                                    addr.near @a1, s_vbroadcasti128
                                                    invoke sys.streq
                                                    if r0 ~= 0 then
                                                        t0 = mem64[s_ctx + XSC_O0]
                                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                        if t1 == x86_enc.XR_YMM then
                                                            s_op = 0x5a
                                                            s_w = 16
                                                            s_sc = -3
                                                        end
                                                    end
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        if s_op ~= 0 then
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_INSN]
                            a2 = mem64[s_ctx + XSC_MODE]
                            invoke x86_enc.es_init
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = 2
                            a2 = 1
                            t0 = mem64[s_ctx + XSC_O0]
                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                            a3 = 0
                            if t1 == x86_enc.XR_YMM then
                                a3 = 1
                            end
                            a4 = 0
                            a5 = 0
                            invoke set_vex
                            a0 = mem64[s_ctx + XSC_ES]
                            t0 = 1
                            mem64[a0 + x86_enc.ES_OPLEN] = t0
                            mem64[a0 + x86_enc.ES_OP0] = s_op
                            t0 = mem64[s_ctx + XSC_O0]
                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                            invoke x86_enc.es_apply_reg_fld
                            t0 = mem64[s_ctx + XSC_O1]
                            mem64[s_ctx + XSC_ARO_OP] = t0
                            mem64[s_ctx + XSC_ARO_RCLS] = s_sc
                            mem64[s_ctx + XSC_ARO_MSZ] = s_w
                            a0 = s_ctx
                            invoke apply_rm_op
                            if r0 == 0 then
                                r0 = 0
                                r1 = 0
                            elseif r0 == 2 then
                                r0 = 1
                                r1 = 0
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            end
                        else
                            r0 = 0
                            r1 = 0
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 1c: VEX vpermq/pd, vpermd/ps, vpermilps/pd, AVX2 VSIB gathers ----
// enc_vex_perm_gather(ctx: XSimdEncCtx*) -> (handled, ok)
enc_vex_perm_gather:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_imm @ abi.s2, s_w @ abi.s3, s_mn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_l: u64, f_n67: u64, f_bcls: u64, f_bnum: u64, f_inum: u64, f_sc: u64, f_disp: u64), align 16
            s_ctx = a0
            s_w = 0
            s_mn = mem64[s_ctx + XSC_MNEM]
            t0 = mem64[s_ctx + XSC_NOPS]
            r0 = 0
            r1 = 0
            if t0 == 3 then
                // 1. vpermq (0x00) / vpermpd (0x01) ymm, ymm/m, imm8
                s_op = 0x00
                a0 = s_mn
                addr.near @a1, s_vpermq
                invoke sys.streq
                if r0 == 0 then
                    s_op = 0x01
                    a0 = s_mn
                    addr.near @a1, s_vpermpd
                    invoke sys.streq
                end
                if r0 ~= 0 then
                    r0 = 0
                    r1 = 0
                    a0 = mem64[s_ctx + XSC_O0]
                    a1 = mem64[s_ctx + XSC_O2]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    if t0 == x86_enc.XOP_REG then
                        t0 = mem64[a0 + x86_enc.XO_RCLS]
                        if t0 == x86_enc.XR_YMM then
                            t0 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                a0 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                invoke expr.eval
                                if a3 == 0 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 := r0
                                    invoke check_imm8
                                    if r1 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    else
                                        s_imm = r0
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 3
                                        a2 = 1
                                        a3 = 1
                                        a4 = 1
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        t0 = mem64[s_ctx + XSC_O1]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = x86_enc.XR_YMM
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        t0 = 32
                                        mem64[s_ctx + XSC_ARO_MSZ] = t0
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_IBYTES] = t0
                                            mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    // 2. vpermd (0x36) / vpermps (0x16) ymm, ymm, ymm/m256
                    s_op = 0x36
                    a0 = s_mn
                    addr.near @a1, s_vpermd
                    invoke sys.streq
                    if r0 == 0 then
                        s_op = 0x16
                        a0 = s_mn
                        addr.near @a1, s_vpermps
                        invoke sys.streq
                    end
                    if r0 ~= 0 then
                        r0 = 0
                        r1 = 0
                        a0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[s_ctx + XSC_O1]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        t1 = mem64[a1 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            if t1 == x86_enc.XOP_REG then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_YMM then
                                    if t1 == x86_enc.XR_YMM then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 2
                                        a2 = 1
                                        a3 = 1
                                        a4 = 0
                                        t0 = mem64[s_ctx + XSC_O1]
                                        a5 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        t0 = mem64[s_ctx + XSC_O2]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = x86_enc.XR_YMM
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        t0 = 32
                                        mem64[s_ctx + XSC_ARO_MSZ] = t0
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    else
                        // 3. vpermilps (0) / vpermilpd (1)
                        s_op = 0
                        a0 = s_mn
                        addr.near @a1, s_vpermilps
                        invoke sys.streq
                        if r0 == 0 then
                            s_op = 1
                            a0 = s_mn
                            addr.near @a1, s_vpermilpd
                            invoke sys.streq
                        end
                        if r0 ~= 0 then
                            r0 = 0
                            r1 = 0
                            a0 = mem64[s_ctx + XSC_O0]
                            t0 = mem64[a0 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t1 = mem64[a0 + x86_enc.XO_RCLS]
                                a4 = 0
                                if t1 == x86_enc.XR_XMM then
                                    a4 = 1
                                elseif t1 == x86_enc.XR_YMM then
                                    a4 = 1
                                end
                                if a4 ~= 0 then
                                    a1 = mem64[s_ctx + XSC_O2]
                                    t0 = mem64[a1 + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_IMM then
                                        a0 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                        invoke expr.eval
                                        if a3 == 0 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 := r0
                                            invoke check_imm8
                                            if r1 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            else
                                                s_imm = r0
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_INSN]
                                                a2 = mem64[s_ctx + XSC_MODE]
                                                invoke x86_enc.es_init
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = 3
                                                a2 = 1
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a3 = 0
                                                if t1 == x86_enc.XR_YMM then
                                                    a3 = 1
                                                end
                                                a4 = 0
                                                a5 = 0
                                                invoke set_vex
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                                s_op += 0x04
                                                mem64[a0 + x86_enc.ES_OP0] = s_op
                                                t0 = mem64[s_ctx + XSC_O0]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_reg_fld
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                mem64[s_ctx + XSC_ARO_RCLS] = t1
                                                a1 = 16
                                                if t1 == x86_enc.XR_YMM then
                                                    a1 = 32
                                                end
                                                mem64[s_ctx + XSC_ARO_MSZ] = a1
                                                t0 = mem64[s_ctx + XSC_O1]
                                                mem64[s_ctx + XSC_ARO_OP] = t0
                                                a0 = s_ctx
                                                invoke apply_rm_op
                                                if r0 == 0 then
                                                    r0 = 0
                                                    r1 = 0
                                                elseif r0 == 2 then
                                                    r0 = 1
                                                    r1 = 0
                                                    goto .done
                                                else
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    t0 = 1
                                                    mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                    mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                                    a1 = mem64[s_ctx + XSC_BEST]
                                                    invoke finish_cand
                                                    goto .done
                                                end
                                            end
                                        end
                                    else
                                        // reg form: o0=reg, o1=reg(same), o2=rm
                                        a1 = mem64[s_ctx + XSC_O1]
                                        t0 = mem64[a1 + x86_enc.XO_KIND]
                                        if t0 == x86_enc.XOP_REG then
                                            t0 = mem64[a1 + x86_enc.XO_RCLS]
                                            if t0 == t1 then
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_INSN]
                                                a2 = mem64[s_ctx + XSC_MODE]
                                                invoke x86_enc.es_init
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = 2
                                                a2 = 1
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a3 = 0
                                                if t1 == x86_enc.XR_YMM then
                                                    a3 = 1
                                                end
                                                a4 = 0
                                                t0 = mem64[s_ctx + XSC_O1]
                                                a5 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke set_vex
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                                s_op += 0x0c
                                                mem64[a0 + x86_enc.ES_OP0] = s_op
                                                t0 = mem64[s_ctx + XSC_O0]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_reg_fld
                                                t0 = mem64[s_ctx + XSC_O0]
                                                t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                mem64[s_ctx + XSC_ARO_RCLS] = t1
                                                a1 = 16
                                                if t1 == x86_enc.XR_YMM then
                                                    a1 = 32
                                                end
                                                mem64[s_ctx + XSC_ARO_MSZ] = a1
                                                t0 = mem64[s_ctx + XSC_O2]
                                                mem64[s_ctx + XSC_ARO_OP] = t0
                                                a0 = s_ctx
                                                invoke apply_rm_op
                                                if r0 == 0 then
                                                    r0 = 0
                                                    r1 = 0
                                                elseif r0 == 2 then
                                                    r0 = 1
                                                    r1 = 0
                                                    goto .done
                                                else
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    a1 = mem64[s_ctx + XSC_BEST]
                                                    invoke finish_cand
                                                    goto .done
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        else
                            // 4. AVX2 VSIB gathers (gather_tbl)
                            addr.near @s_imm, gather_tbl
                            s_op = 0
                            while s_op == 0 do
                                a1 = mem64[s_imm]
                                if a1 == 0 then
                                    s_op = -1
                                else
                                    a0 = s_mn
                                    invoke sys.streq
                                    if r0 ~= 0 then
                                        t0 = mem64[s_imm + 8]
                                        s_op = t0
                                        s_op &= 255
                                        s_w = t0
                                        s_w >>= 8
                                    else
                                        s_imm += 16
                                    end
                                end
                            end
                            r0 = 0
                            r1 = 0
                            if s_op >s 0 then
                                a0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[s_ctx + XSC_O1]
                                a2 = mem64[s_ctx + XSC_O2]
                                a4 = 0 // valid
                                t0 = mem64[a0 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_REG then
                                    t0 = mem64[a1 + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_MEM then
                                        t0 = mem64[a2 + x86_enc.XO_KIND]
                                        if t0 == x86_enc.XOP_REG then
                                            t0 = mem64[a0 + x86_enc.XO_RCLS]
                                            t1 = mem64[a2 + x86_enc.XO_RCLS]
                                            if t0 == t1 then
                                                if t0 == x86_enc.XR_XMM then
                                                    a4 = 1
                                                elseif t0 == x86_enc.XR_YMM then
                                                    a4 = 1
                                                end
                                            end
                                        end
                                    end
                                end
                                a5 = 0
                                if a4 ~= 0 then
                                    // Extract base & index from o1 (a1)
                                    a3 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                    mem64[stack + frame.f_bcls] = a3
                                    t0 = mem64[a1 + x86_enc.XO_BASE_NUM]
                                    mem64[stack + frame.f_bnum] = t0
                                    a5 = mem64[a1 + x86_enc.XO_IDX_CLS]
                                    t0 = mem64[a1 + x86_enc.XO_IDX_NUM]
                                    mem64[stack + frame.f_inum] = t0
                                    t0 = mem64[a1 + x86_enc.XO_SCALE]
                                    mem64[stack + frame.f_sc] = t0
                                    if a5 == 0 then
                                        // No idx: if base is XMM/YMM, move base -> idx with scale=1
                                        if a3 == x86_enc.XR_XMM then
                                            a5 = a3
                                            t0 = mem64[stack + frame.f_bnum]
                                            mem64[stack + frame.f_inum] = t0
                                            a3 = 0
                                            mem64[stack + frame.f_bcls] = a3
                                            mem64[stack + frame.f_bnum] = a3
                                            t0 = 1
                                            mem64[stack + frame.f_sc] = t0
                                        elseif a3 == x86_enc.XR_YMM then
                                            a5 = a3
                                            t0 = mem64[stack + frame.f_bnum]
                                            mem64[stack + frame.f_inum] = t0
                                            a3 = 0
                                            mem64[stack + frame.f_bcls] = a3
                                            mem64[stack + frame.f_bnum] = a3
                                            t0 = 1
                                            mem64[stack + frame.f_sc] = t0
                                        else
                                            a4 = 0
                                        end
                                    else
                                        // If base is XMM/YMM and idx is GP with scale==1, swap
                                        t1 = 0
                                        if a3 == x86_enc.XR_XMM then
                                            t1 = 1
                                        elseif a3 == x86_enc.XR_YMM then
                                            t1 = 1
                                        end
                                        if t1 ~= 0 then
                                            t0 = mem64[stack + frame.f_sc]
                                            if t0 ~= 1 then
                                                a4 = 0
                                            else
                                                t0 = a3
                                                a3 = a5
                                                a5 = t0
                                                mem64[stack + frame.f_bcls] = a3
                                                t0 = mem64[stack + frame.f_bnum]
                                                t1 = mem64[stack + frame.f_inum]
                                                mem64[stack + frame.f_bnum] = t1
                                                mem64[stack + frame.f_inum] = t0
                                            end
                                        end
                                    end
                                end
                                if a4 ~= 0 then
                                    // Validate idx class (a5) and determine L (f_l)
                                    t0 = mem64[a0 + x86_enc.XO_RCLS] // dst_cls
                                    t1 = s_op
                                    t1 &= 1
                                    if t1 == 0 then
                                        if s_w == 0 then
                                            if a5 ~= t0 then
                                                a4 = 0
                                            end
                                        else
                                            if a5 ~= x86_enc.XR_XMM then
                                                a4 = 0
                                            end
                                        end
                                        t1 = 0
                                        if t0 == x86_enc.XR_YMM then
                                            t1 = 1
                                        end
                                        mem64[stack + frame.f_l] = t1
                                    else
                                        if s_w == 0 then
                                            if t0 ~= x86_enc.XR_XMM then
                                                a4 = 0
                                            elseif a5 == x86_enc.XR_XMM then
                                                t1 = 0
                                                mem64[stack + frame.f_l] = t1
                                            elseif a5 == x86_enc.XR_YMM then
                                                t1 = 1
                                                mem64[stack + frame.f_l] = t1
                                            else
                                                a4 = 0
                                            end
                                        else
                                            if a5 ~= t0 then
                                                a4 = 0
                                            end
                                            t1 = 0
                                            if t0 == x86_enc.XR_YMM then
                                                t1 = 1
                                            end
                                            mem64[stack + frame.f_l] = t1
                                        end
                                    end
                                end
                                if a4 ~= 0 then
                                    // Architectural overlap check: dst, mask, idx must all be distinct
                                    t0 = mem64[a0 + x86_enc.XO_RNUM]
                                    t1 = mem64[a2 + x86_enc.XO_RNUM]
                                    a5 = mem64[stack + frame.f_inum]
                                    if t0 == t1 then
                                        a4 = 0
                                    elseif t0 == a5 then
                                        a4 = 0
                                    elseif t1 == a5 then
                                        a4 = 0
                                    end
                                end
                                if a4 ~= 0 then
                                    // Check memory size hint: 4 for W==0, 8 for W==1
                                    t0 = mem64[a1 + x86_enc.XO_SZHINT]
                                    if t0 ~= 0 then
                                        t1 = 4
                                        if s_w ~= 0 then
                                            t1 = 8
                                        end
                                        if t0 ~= t1 then
                                            a4 = 0
                                        end
                                    end
                                end
                                if a4 ~= 0 then
                                    // Base must be 0, GP64 (in 64-bit), or GP32 (in 64-bit -> 0x67, or 32-bit)
                                    t0 = 0
                                    mem64[stack + frame.f_n67] = t0
                                    a3 = mem64[stack + frame.f_bcls]
                                    t1 = mem64[s_ctx + XSC_MODE]
                                    if a3 == x86_enc.XR_GP64 then
                                        if t1 ~= 64 then
                                            a4 = 0
                                        end
                                    elseif a3 == x86_enc.XR_GP32 then
                                        if t1 == 16 then
                                            a4 = 0
                                        elseif t1 == 64 then
                                            t0 = 1
                                            mem64[stack + frame.f_n67] = t0
                                        end
                                    elseif a3 ~= 0 then
                                        a4 = 0
                                    end
                                end
                                if a4 ~= 0 then
                                    t0 = 0
                                    mem64[stack + frame.f_disp] = t0
                                    a0 = mem64[a1 + x86_enc.XO_DISP]
                                    a5 = 1 // disp_ok
                                    if a0 ~= 0 then
                                        invoke expr.eval
                                        if a3 == 0 then
                                            a5 = 0
                                        else
                                            mem64[stack + frame.f_disp] = r0
                                            a0 := r0
                                            a3 = 4
                                            a4 = 0
                                            t0 = mem64[s_ctx + XSC_MODE]
                                            if t0 == 64 then
                                                t1 = mem64[stack + frame.f_n67]
                                                if t1 == 0 then
                                                    a4 = 2
                                                end
                                            end
                                            invoke x86_enc.imm_fits_sz
                                            if r0 == 0 then
                                                a5 = 0
                                            else
                                                a5 = 1
                                            end
                                        end
                                    end
                                    if a5 == 0 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 2
                                        a2 = 1
                                        a3 = mem64[stack + frame.f_l]
                                        a4 = s_w
                                        t0 = mem64[s_ctx + XSC_O2]
                                        a5 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[a0 + x86_enc.ES_PFX]
                                        t0 = mem64[stack + frame.f_n67]
                                        if t0 ~= 0 then
                                            a1 |= 16
                                        end
                                        t0 = mem64[s_ctx + XSC_O1]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = -1
                                        if t1 ~= a2 then
                                            t1 += 1
                                            t1 <<= 16
                                            a1 |= t1
                                        end
                                        mem64[a0 + x86_enc.ES_PFX] = a1
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        // Build VSIB ModRM + SIB + disp + REX.X + REX.B
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[stack + frame.f_bcls]
                                        a2 = mem64[stack + frame.f_bnum]
                                        a3 = mem64[stack + frame.f_inum]
                                        a4 = mem64[stack + frame.f_sc]
                                        t0 = 0
                                        if a4 == 2 then
                                            t0 = 1
                                        elseif a4 == 4 then
                                            t0 = 2
                                        elseif a4 == 8 then
                                            t0 = 3
                                        end
                                        // REX.X / REX.B
                                        a5 = mem64[a0 + x86_enc.ES_REX]
                                        t1 = a3
                                        t1 &= 8
                                        if t1 ~= 0 then
                                            a5 |= 2
                                        end
                                        if a1 ~= 0 then
                                            t1 = a2
                                            t1 &= 8
                                            if t1 ~= 0 then
                                                a5 |= 1
                                            end
                                        end
                                        mem64[a0 + x86_enc.ES_REX] = a5
                                        // SIB byte = (ss<<6) | ((idx&7)<<3) | (bcls ? (bnum&7) : 5)
                                        a5 = 5
                                        if a1 ~= 0 then
                                            a5 = a2
                                            a5 &= 7
                                        end
                                        t1 = a3
                                        t1 &= 7
                                        t1 <<= 3
                                        t0 <<= 6
                                        t0 |= t1
                                        t0 |= a5 // t0 = sib byte
                                        // Mod (a3) & dbytes (a4)
                                        a5 = mem64[stack + frame.f_disp]
                                        if a1 == 0 then
                                            a3 = 0
                                            a4 = 4
                                        elseif a5 == 0 then
                                            t1 = a2
                                            t1 &= 7
                                            if t1 == 5 then
                                                a3 = 1
                                                a4 = 1
                                            else
                                                a3 = 0
                                                a4 = 0
                                            end
                                        else
                                            t1 = -128
                                            if a5 <s t1 then
                                                a3 = 2
                                                a4 = 4
                                            elseif a5 >s 127 then
                                                a3 = 2
                                                a4 = 4
                                            else
                                                a3 = 1
                                                a4 = 1
                                            end
                                        end
                                        a1 = mem64[a0 + x86_enc.ES_MODRM]
                                        a1 |= 1
                                        a3 <<= 8
                                        a1 |= a3
                                        t1 = 4
                                        t1 <<= 24
                                        a1 |= t1
                                        t1 = 1
                                        t1 <<= 32
                                        a1 |= t1
                                        t0 <<= 40
                                        a1 |= t0
                                        mem64[a0 + x86_enc.ES_MODRM] = a1
                                        mem64[a0 + x86_enc.ES_DBYTES] = a4
                                        mem64[a0 + x86_enc.ES_DISPU32] = a5
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 1d: VEX vcvtps2ph, vextract128, v[p]maskmov*, 4-op vperm2*/vinsert128/vblendv* ----
// enc_vex_extr_p4(ctx: XSimdEncCtx*) -> (handled, ok)
enc_vex_extr_p4:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_aux @ abi.s2, s_op1 @ abi.s3, s_mn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_memop: u64), align 16
            s_ctx = a0
            s_op1 = 0
            s_mn = mem64[s_ctx + XSC_MNEM]
            t0 = mem64[s_ctx + XSC_NOPS]
            r0 = 0
            r1 = 0
            if t0 == 3 then
                // vcvtps2ph xmm/m64|m128, xmm|ymm, imm8
                a0 = s_mn
                addr.near @a1, s_vcvtps2ph
                invoke sys.streq
                if r0 ~= 0 then
                    r0 = 0
                    r1 = 0
                    a0 = mem64[s_ctx + XSC_O1]
                    a1 = mem64[s_ctx + XSC_O2]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    if t0 == x86_enc.XOP_REG then
                        t1 = mem64[a0 + x86_enc.XO_RCLS]
                        a4 = 0
                        if t1 == x86_enc.XR_XMM then
                            a4 = 1
                        elseif t1 == x86_enc.XR_YMM then
                            a4 = 1
                        end
                        if a4 ~= 0 then
                            t0 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                a0 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                invoke expr.eval
                                if a3 == 0 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 := r0
                                    invoke check_imm8
                                    if r1 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    else
                                        s_aux = r0
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 3
                                        a2 = 1
                                        t0 = mem64[s_ctx + XSC_O1]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a3 = 0
                                        if t1 == x86_enc.XR_YMM then
                                            a3 = 1
                                        end
                                        a4 = 0
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        t0 = 0x1d
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                        t0 = mem64[s_ctx + XSC_O1]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        t0 = mem64[s_ctx + XSC_O1]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a1 = 8
                                        if t1 == x86_enc.XR_YMM then
                                            a1 = 16
                                        end
                                        t0 = mem64[s_ctx + XSC_O0]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = x86_enc.XR_XMM
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_IBYTES] = t0
                                            mem64[a0 + x86_enc.ES_IVAL] = s_aux
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    // vextracti128 (0x39) / vextractf128 (0x19) xmm/m, ymm, imm8
                    s_op = 0x39
                    a0 = s_mn
                    addr.near @a1, s_vextracti128
                    invoke sys.streq
                    if r0 == 0 then
                        s_op = 0x19
                        a0 = s_mn
                        addr.near @a1, s_vextractf128
                        invoke sys.streq
                    end
                    if r0 ~= 0 then
                        r0 = 0
                        r1 = 0
                        a0 = mem64[s_ctx + XSC_O1]
                        a1 = mem64[s_ctx + XSC_O2]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t0 = mem64[a0 + x86_enc.XO_RCLS]
                            if t0 == x86_enc.XR_YMM then
                                t0 = mem64[a1 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_IMM then
                                    a0 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                    invoke expr.eval
                                    if a3 == 0 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 := r0
                                        invoke check_imm8
                                        if r1 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        else
                                            s_aux = r0
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_INSN]
                                            a2 = mem64[s_ctx + XSC_MODE]
                                            invoke x86_enc.es_init
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = 3
                                            a2 = 1
                                            a3 = 1
                                            a4 = 0
                                            a5 = 0
                                            invoke set_vex
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_OPLEN] = t0
                                            mem64[a0 + x86_enc.ES_OP0] = s_op
                                            t0 = mem64[s_ctx + XSC_O1]
                                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                                            invoke x86_enc.es_apply_reg_fld
                                            t0 = mem64[s_ctx + XSC_O0]
                                            mem64[s_ctx + XSC_ARO_OP] = t0
                                            t0 = x86_enc.XR_XMM
                                            mem64[s_ctx + XSC_ARO_RCLS] = t0
                                            t0 = 16
                                            mem64[s_ctx + XSC_ARO_MSZ] = t0
                                            a0 = s_ctx
                                            invoke apply_rm_op
                                            if r0 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            elseif r0 == 2 then
                                                r0 = 1
                                                r1 = 0
                                                goto .done
                                            else
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                mem64[a0 + x86_enc.ES_IVAL] = s_aux
                                                a1 = mem64[s_ctx + XSC_BEST]
                                                invoke finish_cand
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    else
                        // vmaskmovps(2C/2E), vmaskmovpd(2D/2F), vpmaskmovd(8C/8E,W=0), vpmaskmovq(8C/8E,W=1)
                        s_op = 0x2c
                        s_aux = 0 // W
                        a0 = s_mn
                        addr.near @a1, s_vmaskmovps
                        invoke sys.streq
                        if r0 == 0 then
                            s_op = 0x2d
                            a0 = s_mn
                            addr.near @a1, s_vmaskmovpd
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_op = 0x8c
                            a0 = s_mn
                            addr.near @a1, s_vpmaskmovd
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_op = 0x8c
                            s_aux = 1
                            a0 = s_mn
                            addr.near @a1, s_vpmaskmovq
                            invoke sys.streq
                        end
                        a4 = r0
                        r0 = 0
                        r1 = 0
                        if a4 ~= 0 then
                            a1 = mem64[s_ctx + XSC_O1]
                            t0 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                a4 = 0
                                if t1 == x86_enc.XR_XMM then
                                    a4 = 1
                                elseif t1 == x86_enc.XR_YMM then
                                    a4 = 1
                                end
                                if a4 ~= 0 then
                                    a0 = mem64[s_ctx + XSC_O0]
                                    a2 = mem64[s_ctx + XSC_O2]
                                    t0 = mem64[a0 + x86_enc.XO_KIND]
                                    s_op1 = 0 // reg_op
                                    if t0 == x86_enc.XOP_REG then
                                        t0 = mem64[a0 + x86_enc.XO_RCLS]
                                        if t0 == t1 then
                                            s_op1 = a0
                                            mem64[stack + frame.f_memop] = a2
                                        end
                                    elseif t0 == x86_enc.XOP_MEM then
                                        t0 = mem64[a2 + x86_enc.XO_KIND]
                                        if t0 == x86_enc.XOP_REG then
                                            t0 = mem64[a2 + x86_enc.XO_RCLS]
                                            if t0 == t1 then
                                                s_op += 2
                                                s_op1 = a2
                                                mem64[stack + frame.f_memop] = a0
                                            end
                                        end
                                    end
                                    if s_op1 ~= 0 then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 2
                                        a2 = 1
                                        t0 = mem64[s_ctx + XSC_O1]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a3 = 0
                                        if t1 == x86_enc.XR_YMM then
                                            a3 = 1
                                        end
                                        a4 = s_aux
                                        a5 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                        a1 = mem64[s_op1 + x86_enc.XO_RCLS]
                                        a2 = mem64[s_op1 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        t0 = mem64[s_ctx + XSC_O1]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a1 = 16
                                        if t1 == x86_enc.XR_YMM then
                                            a1 = 32
                                        end
                                        t0 = mem64[stack + frame.f_memop]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = -3
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            elseif t0 == 4 then
                // 4-op vperm2i128(46), vperm2f128(06), vinserti128(38), vinsertf128(18)
                s_op = 0x46
                s_aux = x86_enc.XR_YMM
                a0 = s_mn
                addr.near @a1, s_vperm2i128
                invoke sys.streq
                if r0 == 0 then
                    s_op = 0x06
                    a0 = s_mn
                    addr.near @a1, s_vperm2f128
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_op = 0x38
                    s_aux = x86_enc.XR_XMM
                    a0 = s_mn
                    addr.near @a1, s_vinserti128
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_op = 0x18
                    s_aux = x86_enc.XR_XMM
                    a0 = s_mn
                    addr.near @a1, s_vinsertf128
                    invoke sys.streq
                end
                if r0 ~= 0 then
                    r0 = 0
                    r1 = 0
                    a0 = mem64[s_ctx + XSC_O0]
                    a1 = mem64[s_ctx + XSC_O1]
                    a2 = mem64[s_ctx + XSC_O3]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    if t0 == x86_enc.XOP_REG then
                        t0 = mem64[a1 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t0 = mem64[a2 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_YMM then
                                    if t1 == x86_enc.XR_YMM then
                                        a0 = mem64[a2 + x86_enc.XO_BASE_CLS]
                                        invoke expr.eval
                                        if a3 == 0 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 := r0
                                            invoke check_imm8
                                            if r1 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            else
                                                s_op1 = r0 // imm8
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_INSN]
                                                a2 = mem64[s_ctx + XSC_MODE]
                                                invoke x86_enc.es_init
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = 3
                                                a2 = 1
                                                a3 = 1
                                                a4 = 0
                                                t0 = mem64[s_ctx + XSC_O1]
                                                a5 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke set_vex
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                                mem64[a0 + x86_enc.ES_OP0] = s_op
                                                t0 = mem64[s_ctx + XSC_O0]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_reg_fld
                                                t0 = mem64[s_ctx + XSC_O2]
                                                mem64[s_ctx + XSC_ARO_OP] = t0
                                                mem64[s_ctx + XSC_ARO_RCLS] = s_aux
                                                a1 = 16
                                                if s_aux == x86_enc.XR_YMM then
                                                    a1 = 32
                                                end
                                                mem64[s_ctx + XSC_ARO_MSZ] = a1
                                                a0 = s_ctx
                                                invoke apply_rm_op
                                                if r0 == 0 then
                                                    r0 = 0
                                                    r1 = 0
                                                elseif r0 == 2 then
                                                    r0 = 1
                                                    r1 = 0
                                                    goto .done
                                                else
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    t0 = 1
                                                    mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                    mem64[a0 + x86_enc.ES_IVAL] = s_op1
                                                    a1 = mem64[s_ctx + XSC_BEST]
                                                    invoke finish_cand
                                                    goto .done
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    // VEX 4-op variable blends: vblendvps(4A), vblendvpd(4B), vpblendvb(4C)
                    s_op = 0x4a
                    a0 = s_mn
                    addr.near @a1, s_vblendvps
                    invoke sys.streq
                    if r0 == 0 then
                        s_op = 0x4b
                        a0 = s_mn
                        addr.near @a1, s_vblendvpd
                        invoke sys.streq
                    end
                    if r0 == 0 then
                        s_op = 0x4c
                        a0 = s_mn
                        addr.near @a1, s_vpblendvb
                        invoke sys.streq
                    end
                    a4 = r0
                    r0 = 0
                    r1 = 0
                    if a4 ~= 0 then
                        a0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[s_ctx + XSC_O1]
                        a2 = mem64[s_ctx + XSC_O3]
                        a4 = 0
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t0 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t0 = mem64[a2 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_REG then
                                    t0 = mem64[a0 + x86_enc.XO_RCLS]
                                    t1 = mem64[a1 + x86_enc.XO_RCLS]
                                    if t0 == t1 then
                                        t1 = mem64[a2 + x86_enc.XO_RCLS]
                                        if t0 == t1 then
                                            if t0 == x86_enc.XR_XMM then
                                                a4 = 1
                                            elseif t0 == x86_enc.XR_YMM then
                                                a4 = 1
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        if a4 ~= 0 then
                            s_op1 = mem64[a2 + x86_enc.XO_RNUM]
                            t0 = mem64[s_ctx + XSC_MODE]
                            if t0 ~= 64 then
                                if s_op1 >=s 8 then
                                    a4 = 0
                                end
                            end
                        end
                        if a4 ~= 0 then
                            s_op1 <<= 4
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_INSN]
                            a2 = mem64[s_ctx + XSC_MODE]
                            invoke x86_enc.es_init
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = 3
                            a2 = 1
                            t0 = mem64[s_ctx + XSC_O0]
                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                            a3 = 0
                            if t1 == x86_enc.XR_YMM then
                                a3 = 1
                            end
                            a4 = 0
                            t0 = mem64[s_ctx + XSC_O1]
                            a5 = mem64[t0 + x86_enc.XO_RNUM]
                            invoke set_vex
                            a0 = mem64[s_ctx + XSC_ES]
                            t0 = 1
                            mem64[a0 + x86_enc.ES_OPLEN] = t0
                            mem64[a0 + x86_enc.ES_OP0] = s_op
                            t0 = mem64[s_ctx + XSC_O0]
                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                            invoke x86_enc.es_apply_reg_fld
                            t0 = mem64[s_ctx + XSC_O0]
                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                            mem64[s_ctx + XSC_ARO_RCLS] = t1
                            a1 = 16
                            if t1 == x86_enc.XR_YMM then
                                a1 = 32
                            end
                            mem64[s_ctx + XSC_ARO_MSZ] = a1
                            t0 = mem64[s_ctx + XSC_O2]
                            mem64[s_ctx + XSC_ARO_OP] = t0
                            a0 = s_ctx
                            invoke apply_rm_op
                            if r0 == 0 then
                                r0 = 0
                                r1 = 0
                            elseif r0 == 2 then
                                r0 = 1
                                r1 = 0
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                mem64[a0 + x86_enc.ES_IVAL] = s_op1
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end
// ---- Encoder Helper 2a: Legacy SSE / MMX table encoding ----
// enc_tbl_legacy(ctx: XSimdEncCtx*, packed: u64) -> (handled, ok)
enc_tbl_legacy:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_pk @ abi.s1, s_imm @ abi.s2, s_op @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_pk = a1
            r0 = 0
            r1 = 0
            t0 = s_pk
            t0 >>= 36
            t0 &= 1 // SF_VEXONLY
            if t0 == 0 then
                s_aux = s_pk
                s_aux >>= 24
                s_aux &= 1 // has_imm8
                t0 = s_aux
                t0 += 2
                t1 = mem64[s_ctx + XSC_NOPS]
                a2 = 0 // nops_ok
                if t1 == t0 then
                    a2 = 1
                elseif t1 == 3 then
                    // 3-op implicit xmm0 for sha256rnds2(cb), pblendvb(10), blendvps(14), blendvpd(15)
                    t0 = s_pk
                    t0 >>= 30
                    t0 &= 1 // SF_NOVEX
                    if t0 ~= 0 then
                        t0 = s_pk
                        t0 &= 255
                        a3 = 0
                        if t0 == 0xcb then
                            a3 = 1
                        elseif t0 == 0x10 then
                            a3 = 1
                        elseif t0 == 0x14 then
                            a3 = 1
                        elseif t0 == 0x15 then
                            a3 = 1
                        end
                        if a3 ~= 0 then
                            a0 = mem64[s_ctx + XSC_O2]
                            t0 = mem64[a0 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_XMM then
                                    t0 = mem64[a0 + x86_enc.XO_RNUM]
                                    if t0 == 0 then
                                        a2 = 1
                                    end
                                end
                            end
                        end
                    end
                end
                if a2 ~= 0 then
                    s_imm = 0
                    a2 = 1 // 1=continue, 0=unhandled, 2=err
                    if s_aux ~= 0 then
                        a0 = mem64[s_ctx + XSC_O2]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 ~= x86_enc.XOP_IMM then
                            a2 = 0
                        else
                            a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
                            invoke expr.eval
                            if a3 == 0 then
                                a2 = 2
                            else
                                a0 := r0
                                invoke check_imm8
                                if r1 == 0 then
                                    a2 = 0
                                else
                                    s_imm = r0
                                    a2 = 1
                                end
                            end
                        end
                    end
                    if a2 == 2 then
                        r0 = 1
                        r1 = 0
                        goto .done
                    elseif a2 == 1 then
                        a0 = mem64[s_ctx + XSC_O0]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t1 = s_pk
                            t1 >>= 37
                            t1 &= 1 // SF_STONLY
                            if t1 == 0 then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_MM then
                                    t1 = s_pk
                                    t1 >>= 38
                                    t1 &= 1 // SF_MMX
                                    if t1 ~= 0 then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = s_pk
                                        a1 >>= 16
                                        a1 &= 7
                                        a2 = s_pk
                                        a2 &= 255
                                        invoke set_legacy_op
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        a1 = 8
                                        t0 = s_pk
                                        t0 >>= 16
                                        t0 &= 7
                                        if t0 == 1 then
                                            t0 = s_pk
                                            t0 &= 255
                                            if t0 >=s 0x60 then
                                                if t0 <=s 0x62 then
                                                    a1 = 4
                                                end
                                            end
                                        end
                                        t0 = s_pk
                                        t0 >>= 32
                                        t0 &= 1 // SF_REGONLY
                                        if t0 ~= 0 then
                                            a1 = -1
                                        end
                                        t0 = mem64[s_ctx + XSC_O1]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = x86_enc.XR_MM
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            if s_aux ~= 0 then
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            end
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                elseif t0 == x86_enc.XR_XMM then
                                    t1 = s_pk
                                    t1 >>= 39
                                    t1 &= 1 // SF_MMXONLY
                                    if t1 == 0 then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = s_pk
                                        a1 >>= 20
                                        a1 &= 3
                                        invoke set_mand_pp
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = s_pk
                                        a1 >>= 16
                                        a1 &= 7
                                        a2 = s_pk
                                        a2 &= 255
                                        invoke set_legacy_op
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        a0 = s_pk
                                        a1 = 0
                                        invoke tbl_expect_msz
                                        a1 = r0
                                        t0 = s_pk
                                        t0 >>= 32
                                        t0 &= 1 // SF_REGONLY
                                        if t0 ~= 0 then
                                            a1 = -1
                                        end
                                        a2 = x86_enc.XR_XMM
                                        t0 = s_pk
                                        t0 >>= 31
                                        t0 &= 1 // SF_MEMONLY
                                        if t0 ~= 0 then
                                            a2 = -3
                                        end
                                        t0 = mem64[s_ctx + XSC_O1]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        mem64[s_ctx + XSC_ARO_RCLS] = a2
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            if s_aux ~= 0 then
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            end
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        elseif t0 == x86_enc.XOP_MEM then
                            // Legacy SSE/MMX store
                            s_op = s_pk
                            s_op >>= 8
                            s_op &= 255
                            if s_op ~= 0 then
                                if s_aux == 0 then
                                    a1 = mem64[s_ctx + XSC_O1]
                                    t0 = mem64[a1 + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_REG then
                                        t0 = mem64[a1 + x86_enc.XO_RCLS]
                                        a2 = 0
                                        if t0 == x86_enc.XR_XMM then
                                            t1 = s_pk
                                            t1 >>= 39
                                            t1 &= 1 // SF_MMXONLY
                                            if t1 == 0 then
                                                a2 = 1
                                            end
                                        elseif t0 == x86_enc.XR_MM then
                                            t1 = s_pk
                                            t1 >>= 38
                                            t1 &= 1 // SF_MMX
                                            if t1 ~= 0 then
                                                a2 = 1
                                            end
                                        end
                                        if a2 ~= 0 then
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_INSN]
                                            a2 = mem64[s_ctx + XSC_MODE]
                                            invoke x86_enc.es_init
                                            t0 = mem64[s_ctx + XSC_O1]
                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                            if t1 ~= x86_enc.XR_MM then
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = s_pk
                                                a1 >>= 20
                                                a1 &= 3
                                                invoke set_mand_pp
                                            end
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = 1
                                            a2 = s_op
                                            invoke set_legacy_op
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = mem64[s_ctx + XSC_O1]
                                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                                            invoke x86_enc.es_apply_reg_fld
                                            t0 = mem64[s_ctx + XSC_O1]
                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                            if t1 == x86_enc.XR_MM then
                                                a1 = 8
                                            else
                                                a0 = s_pk
                                                a1 = 0
                                                invoke tbl_expect_msz
                                                a1 = r0
                                            end
                                            t0 = mem64[s_ctx + XSC_O0]
                                            mem64[s_ctx + XSC_ARO_OP] = t0
                                            t0 = -3
                                            mem64[s_ctx + XSC_ARO_RCLS] = t0
                                            mem64[s_ctx + XSC_ARO_MSZ] = a1
                                            a0 = s_ctx
                                            invoke apply_rm_op
                                            if r0 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            elseif r0 == 2 then
                                                r0 = 1
                                                r1 = 0
                                                goto .done
                                            else
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_BEST]
                                                invoke finish_cand
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 2b: VEX table encoding ----
// enc_tbl_vex(ctx: XSimdEncCtx*, packed: u64) -> (handled, ok)
enc_tbl_vex:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_pk @ abi.s1, s_imm @ abi.s2, s_is256 @ abi.s3, s_esrc @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_himm: u64, f_stop: u64), align 16
            s_ctx = a0
            s_pk = a1
            s_is256 = 0
            r0 = 0
            r1 = 0
            t0 = s_pk
            t0 >>= 30
            t0 &= 1 // SF_NOVEX
            if t0 == 0 then
                // Special: 3-op vmovss / vmovsd xmm, xmm, xmm (op=0x10, pp>=2, nops==3)
                a4 = 0 // handled_vss3
                t0 = s_pk
                t0 &= 255
                if t0 == 0x10 then
                    t0 = s_pk
                    t0 >>= 20
                    t0 &= 3
                    if t0 >=s 2 then
                        t1 = mem64[s_ctx + XSC_NOPS]
                        if t1 == 3 then
                            a0 = mem64[s_ctx + XSC_O0]
                            a1 = mem64[s_ctx + XSC_O1]
                            a2 = mem64[s_ctx + XSC_O2]
                            t1 = mem64[a0 + x86_enc.XO_KIND]
                            if t1 == x86_enc.XOP_REG then
                                t1 = mem64[a1 + x86_enc.XO_KIND]
                                if t1 == x86_enc.XOP_REG then
                                    t1 = mem64[a2 + x86_enc.XO_KIND]
                                    if t1 == x86_enc.XOP_REG then
                                        t1 = mem64[a0 + x86_enc.XO_RCLS]
                                        if t1 == x86_enc.XR_XMM then
                                            t1 = mem64[a1 + x86_enc.XO_RCLS]
                                            if t1 == x86_enc.XR_XMM then
                                                t1 = mem64[a2 + x86_enc.XO_RCLS]
                                                if t1 == x86_enc.XR_XMM then
                                                    a4 = 1
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                if a4 ~= 0 then
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = mem64[s_ctx + XSC_INSN]
                    a2 = mem64[s_ctx + XSC_MODE]
                    invoke x86_enc.es_init
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = 1
                    a2 = s_pk
                    a2 >>= 20
                    a2 &= 3
                    a3 = 0
                    a4 = 0
                    t0 = mem64[s_ctx + XSC_O1]
                    a5 = mem64[t0 + x86_enc.XO_RNUM]
                    invoke set_vex
                    a0 = mem64[s_ctx + XSC_ES]
                    t0 = 1
                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                    // Canonical 2-byte VEX when dst<8 && src2>=8 (use store_op 0x11)
                    a1 = mem64[s_ctx + XSC_O0]
                    a2 = mem64[s_ctx + XSC_O2]
                    t0 = mem64[a1 + x86_enc.XO_RNUM]
                    t1 = mem64[a2 + x86_enc.XO_RNUM]
                    a3 = 0
                    if t0 <s 8 then
                        if t1 >=s 8 then
                            a3 = 1
                        end
                    end
                    if a3 ~= 0 then
                        t0 = 0x11
                        mem64[a0 + x86_enc.ES_OP0] = t0
                        a1 = mem64[a2 + x86_enc.XO_RCLS]
                        a2 = mem64[a2 + x86_enc.XO_RNUM]
                        invoke x86_enc.es_apply_reg_fld
                        a0 = mem64[s_ctx + XSC_ES]
                        t0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                        invoke x86_enc.es_apply_rm_reg
                    else
                        t0 = 0x10
                        mem64[a0 + x86_enc.ES_OP0] = t0
                        t0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                        invoke x86_enc.es_apply_reg_fld
                        a0 = mem64[s_ctx + XSC_ES]
                        t0 = mem64[s_ctx + XSC_O2]
                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                        invoke x86_enc.es_apply_rm_reg
                    end
                    a0 = mem64[s_ctx + XSC_ES]
                    a1 = mem64[s_ctx + XSC_BEST]
                    invoke finish_cand
                    goto .done
                else
                    // Check if 2-op store path: (is_2op && nops==2 && o0==MEM) OR (!is_2op && nops==2 && o0==MEM)
                    t0 = s_pk
                    t0 >>= 24
                    t0 &= 1
                    mem64[stack + frame.f_himm] = t0
                    a4 = 0 // 0=none, 1=v2_load, 2=v2_store, 3=v3
                    t1 = s_pk
                    t1 >>= 25
                    t1 &= 1 // is_2op_vex
                    a0 = mem64[s_ctx + XSC_O0]
                    a1 = mem64[s_ctx + XSC_NOPS]
                    if t1 ~= 0 then
                        t0 += 2
                        if a1 == t0 then
                            t1 = mem64[a0 + x86_enc.XO_KIND]
                            if t1 == x86_enc.XOP_REG then
                                a4 = 1
                            elseif t1 == x86_enc.XOP_MEM then
                                a4 = 2
                            end
                        end
                    else
                        if a1 == 2 then
                            t1 = mem64[a0 + x86_enc.XO_KIND]
                            if t1 == x86_enc.XOP_MEM then
                                a4 = 2
                            end
                        else
                            t0 += 3
                            if a1 == t0 then
                                a4 = 3
                            end
                        end
                    end

                    if a4 == 1 then
                        // 2-op VEX load/reg-reg
                        s_imm = 0
                        a2 = 1
                        t0 = mem64[stack + frame.f_himm]
                        if t0 ~= 0 then
                            a0 = mem64[s_ctx + XSC_O2]
                            t1 = mem64[a0 + x86_enc.XO_KIND]
                            if t1 ~= x86_enc.XOP_IMM then
                                a2 = 0
                            else
                                a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
                                invoke expr.eval
                                if a3 == 0 then
                                    a2 = 2
                                else
                                    a0 := r0
                                    invoke check_imm8
                                    if r1 == 0 then
                                        a2 = 0
                                    else
                                        s_imm = r0
                                        a2 = 1
                                    end
                                end
                            end
                        end
                        if a2 == 2 then
                            r0 = 1
                            r1 = 0
                            goto .done
                        elseif a2 == 1 then
                            t0 = s_pk
                            t0 >>= 37
                            t0 &= 1 // SF_STONLY
                            if t0 == 0 then
                                a0 = mem64[s_ctx + XSC_O0]
                                t1 = mem64[a0 + x86_enc.XO_RCLS]
                                a3 = 0
                                if t1 == x86_enc.XR_XMM then
                                    a3 = 1
                                    s_is256 = 0
                                elseif t1 == x86_enc.XR_YMM then
                                    a3 = 1
                                    s_is256 = 1
                                end
                                // half_dst (bit 28)
                                if a3 ~= 0 then
                                    t0 = s_pk
                                    t0 >>= 28
                                    t0 &= 1
                                    if t0 ~= 0 then
                                        if s_is256 ~= 0 then
                                            a3 = 0
                                        else
                                            a1 = mem64[s_ctx + XSC_O1]
                                            t1 = mem64[a1 + x86_enc.XO_KIND]
                                            if t1 == x86_enc.XOP_REG then
                                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                                if t1 == x86_enc.XR_YMM then
                                                    s_is256 = 1
                                                end
                                            elseif t1 == x86_enc.XOP_MEM then
                                                t1 = mem64[a1 + x86_enc.XO_SZHINT]
                                                if t1 == 0 then
                                                    a3 = 0
                                                elseif t1 == 32 then
                                                    s_is256 = 1
                                                end
                                            end
                                        end
                                    end
                                end
                                if a3 ~= 0 then
                                    if s_is256 ~= 0 then
                                        t0 = s_pk
                                        t0 >>= 26
                                        t0 &= 1 // SF_256
                                        if t0 == 0 then
                                            a3 = 0
                                        end
                                    end
                                end
                                if a3 ~= 0 then
                                    s_esrc = x86_enc.XR_XMM
                                    if s_is256 ~= 0 then
                                        t0 = s_pk
                                        t0 >>= 29
                                        t0 &= 1 // SF_HSRC
                                        if t0 == 0 then
                                            s_esrc = x86_enc.XR_YMM
                                        end
                                    end
                                    // 2-op vmovss/vmovsd (op=0x10, map=1, pp>=2) is MEM ONLY
                                    t0 = s_pk
                                    t0 &= 255
                                    if t0 == 0x10 then
                                        t0 = s_pk
                                        t0 >>= 16
                                        t0 &= 7
                                        if t0 == 1 then
                                            t0 = s_pk
                                            t0 >>= 20
                                            t0 &= 3
                                            if t0 >=s 2 then
                                                s_esrc = -3
                                            end
                                        end
                                    end
                                    t0 = s_pk
                                    t0 >>= 31
                                    t0 &= 1 // SF_MEMONLY
                                    if t0 ~= 0 then
                                        s_esrc = -3
                                    end

                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = s_pk
                                    a1 >>= 16
                                    a1 &= 7
                                    a2 = s_pk
                                    a2 >>= 20
                                    a2 &= 3
                                    a3 = s_is256
                                    a4 = s_pk
                                    a4 >>= 27
                                    a4 &= 1
                                    a5 = 0
                                    invoke set_vex
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                    // Canonical 2-byte VEX for reg-reg moves with store_op when dst<8 && src>=8
                                    a4 = 0
                                    a1 = mem64[s_ctx + XSC_O1]
                                    t0 = mem64[a1 + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_REG then
                                        t1 = s_pk
                                        t1 >>= 8
                                        t1 &= 255
                                        if t1 ~= 0 then
                                            a2 = mem64[s_ctx + XSC_O0]
                                            t0 = mem64[a2 + x86_enc.XO_RNUM]
                                            if t0 <s 8 then
                                                t0 = mem64[a1 + x86_enc.XO_RNUM]
                                                if t0 >=s 8 then
                                                    t0 = mem64[a1 + x86_enc.XO_RCLS]
                                                    if t0 == s_esrc then
                                                        a4 = t1
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    if a4 ~= 0 then
                                        mem64[a0 + x86_enc.ES_OP0] = a4
                                        a2 = mem64[a1 + x86_enc.XO_RNUM]
                                        a1 = mem64[a1 + x86_enc.XO_RCLS]
                                        invoke x86_enc.es_apply_reg_fld
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_rm_reg
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    else
                                        t0 = s_pk
                                        t0 &= 255
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        a0 = s_pk
                                        a1 = s_is256
                                        invoke tbl_expect_msz
                                        a1 = r0
                                        t0 = s_pk
                                        t0 >>= 32
                                        t0 &= 1 // SF_REGONLY
                                        if t0 ~= 0 then
                                            a1 = -1
                                        end
                                        t0 = mem64[s_ctx + XSC_O1]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        mem64[s_ctx + XSC_ARO_RCLS] = s_esrc
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = mem64[stack + frame.f_himm]
                                            if t0 ~= 0 then
                                                t0 = 1
                                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                                mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            end
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    elseif a4 == 2 then
                        // VEX 2-op store
                        t0 = s_pk
                        t0 >>= 8
                        t0 &= 255
                        mem64[stack + frame.f_stop] = t0
                        t1 = mem64[stack + frame.f_himm]
                        if t0 ~= 0 then
                            if t1 == 0 then
                                a1 = mem64[s_ctx + XSC_O1]
                                t0 = mem64[a1 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_REG then
                                    t1 = mem64[a1 + x86_enc.XO_RCLS]
                                    a3 = 0
                                    if t1 == x86_enc.XR_XMM then
                                        a3 = 1
                                        s_is256 = 0
                                    elseif t1 == x86_enc.XR_YMM then
                                        t0 = s_pk
                                        t0 >>= 26
                                        t0 &= 1
                                        if t0 ~= 0 then
                                            a3 = 1
                                            s_is256 = 1
                                        end
                                    end
                                    if a3 ~= 0 then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = s_pk
                                        a1 >>= 16
                                        a1 &= 7
                                        a2 = s_pk
                                        a2 >>= 20
                                        a2 &= 3
                                        a3 = s_is256
                                        a4 = 0
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        t0 = mem64[stack + frame.f_stop]
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                        t0 = mem64[s_ctx + XSC_O1]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        a0 = s_pk
                                        a1 = s_is256
                                        invoke tbl_expect_msz
                                        t0 = mem64[s_ctx + XSC_O0]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        t0 = -3
                                        mem64[s_ctx + XSC_ARO_RCLS] = t0
                                        mem64[s_ctx + XSC_ARO_MSZ] = r0
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    elseif a4 == 3 then
                        // 3-op VEX (or 4-op with imm8)
                        a0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[s_ctx + XSC_O1]
                        a3 = 0
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        t1 = mem64[a1 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            if t1 == x86_enc.XOP_REG then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == t1 then
                                    if t0 == x86_enc.XR_XMM then
                                        a3 = 1
                                        s_is256 = 0
                                    elseif t0 == x86_enc.XR_YMM then
                                        t1 = s_pk
                                        t1 >>= 26
                                        t1 &= 1
                                        if t1 ~= 0 then
                                            a3 = 1
                                            s_is256 = 1
                                        end
                                    end
                                end
                            end
                        end
                        if a3 ~= 0 then
                            s_imm = 0
                            a2 = 1
                            t0 = mem64[stack + frame.f_himm]
                            if t0 ~= 0 then
                                a0 = mem64[s_ctx + XSC_O3]
                                t1 = mem64[a0 + x86_enc.XO_KIND]
                                if t1 ~= x86_enc.XOP_IMM then
                                    a2 = 0
                                else
                                    a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
                                    invoke expr.eval
                                    if a3 == 0 then
                                        a2 = 2
                                    else
                                        a0 := r0
                                        invoke check_imm8
                                        if r1 == 0 then
                                            a2 = 0
                                        else
                                            s_imm = r0
                                            a2 = 1
                                        end
                                    end
                                end
                            end
                            if a2 == 2 then
                                r0 = 1
                                r1 = 0
                                goto .done
                            elseif a2 == 1 then
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_INSN]
                                a2 = mem64[s_ctx + XSC_MODE]
                                invoke x86_enc.es_init
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = s_pk
                                a1 >>= 16
                                a1 &= 7
                                a2 = s_pk
                                a2 >>= 20
                                a2 &= 3
                                a3 = s_is256
                                a4 = s_pk
                                a4 >>= 27
                                a4 &= 1
                                t0 = mem64[s_ctx + XSC_O1]
                                a5 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke set_vex
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                t0 = s_pk
                                t0 &= 255
                                mem64[a0 + x86_enc.ES_OP0] = t0
                                t0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                a0 = s_pk
                                a1 = s_is256
                                invoke tbl_expect_msz
                                a1 = r0
                                t0 = s_pk
                                t0 >>= 32
                                t0 &= 1 // SF_REGONLY
                                if t0 ~= 0 then
                                    a1 = -1
                                end
                                t0 = mem64[s_ctx + XSC_O0]
                                a2 = mem64[t0 + x86_enc.XO_RCLS]
                                t0 = s_pk
                                t0 >>= 31
                                t0 &= 1 // SF_MEMONLY
                                if t0 ~= 0 then
                                    a2 = -3
                                end
                                t0 = mem64[s_ctx + XSC_O2]
                                mem64[s_ctx + XSC_ARO_OP] = t0
                                mem64[s_ctx + XSC_ARO_RCLS] = a2
                                mem64[s_ctx + XSC_ARO_MSZ] = a1
                                a0 = s_ctx
                                invoke apply_rm_op
                                if r0 == 0 then
                                    r0 = 0
                                    r1 = 0
                                elseif r0 == 2 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[stack + frame.f_himm]
                                    if t0 ~= 0 then
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_IBYTES] = t0
                                        mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                    end
                                    a1 = mem64[s_ctx + XSC_BEST]
                                    invoke finish_cand
                                    goto .done
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 2: PCLMULQDQ pseudo-mnemonics + simd_tbl scan ----
// enc_tbl_simd(ctx: XSimdEncCtx*) -> (handled, ok)
enc_tbl_simd:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_imm @ abi.s1, s_rm @ abi.s2, s_ptr @ abi.s3, s_bmn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_imm = 0
            s_bmn = mem64[s_ctx + XSC_BASE_MN]
            r0 = 0
            r1 = 0
            // PCLMULQDQ pseudo-mnemonics: [v]pclmullqlqdq(00), hqlqdq(01), lqhqdq(10), hqhqdq(11)
            t0 = mem64[s_ctx + XSC_IS_VEX]
            t0 += 2
            t1 = mem64[s_ctx + XSC_NOPS]
            a3 = 0
            if t1 == t0 then
                s_imm = 0x00
                a0 = s_bmn
                addr.near @a1, s_pclmullqlqdq
                invoke sys.streq
                if r0 == 0 then
                    s_imm = 0x01
                    a0 = s_bmn
                    addr.near @a1, s_pclmulhqlqdq
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_imm = 0x10
                    a0 = s_bmn
                    addr.near @a1, s_pclmullqhqdq
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_imm = 0x11
                    a0 = s_bmn
                    addr.near @a1, s_pclmulhqhqdq
                    invoke sys.streq
                end
                a3 = r0
            end
            if a3 ~= 0 then
                r0 = 0
                r1 = 0
                a0 = mem64[s_ctx + XSC_O0]
                t0 = mem64[a0 + x86_enc.XO_KIND]
                if t0 == x86_enc.XOP_REG then
                    t0 = mem64[a0 + x86_enc.XO_RCLS]
                    if t0 == x86_enc.XR_XMM then
                        s_rm = mem64[s_ctx + XSC_O1]
                        a4 = 1
                        t0 = mem64[s_ctx + XSC_IS_VEX]
                        if t0 ~= 0 then
                            t1 = mem64[s_rm + x86_enc.XO_KIND]
                            if t1 ~= x86_enc.XOP_REG then
                                a4 = 0
                            else
                                t1 = mem64[s_rm + x86_enc.XO_RCLS]
                                if t1 ~= x86_enc.XR_XMM then
                                    a4 = 0
                                else
                                    s_rm = mem64[s_ctx + XSC_O2]
                                end
                            end
                        end
                        if a4 ~= 0 then
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_INSN]
                            a2 = mem64[s_ctx + XSC_MODE]
                            invoke x86_enc.es_init
                            a0 = mem64[s_ctx + XSC_ES]
                            t0 = mem64[s_ctx + XSC_IS_VEX]
                            if t0 ~= 0 then
                                a1 = 3
                                a2 = 1
                                a3 = 0
                                a4 = 0
                                t1 = mem64[s_ctx + XSC_O1]
                                a5 = mem64[t1 + x86_enc.XO_RNUM]
                                invoke set_vex
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                t0 = 0x44
                                mem64[a0 + x86_enc.ES_OP0] = t0
                            else
                                a1 = 1
                                invoke set_mand_pp
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = 3
                                a2 = 0x44
                                invoke set_legacy_op
                            end
                            a0 = mem64[s_ctx + XSC_ES]
                            t0 = mem64[s_ctx + XSC_O0]
                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                            invoke x86_enc.es_apply_reg_fld
                            mem64[s_ctx + XSC_ARO_OP] = s_rm
                            t0 = x86_enc.XR_XMM
                            mem64[s_ctx + XSC_ARO_RCLS] = t0
                            t0 = 16
                            mem64[s_ctx + XSC_ARO_MSZ] = t0
                            a0 = s_ctx
                            invoke apply_rm_op
                            if r0 == 0 then
                                r0 = 0
                                r1 = 0
                            elseif r0 == 2 then
                                r0 = 1
                                r1 = 0
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            end
                        end
                    end
                end
            else
                // Scan simd_tbl
                addr.near @s_ptr, simd_tbl
                s_imm = 0 // found flag
                while s_imm == 0 do
                    a1 = mem64[s_ptr]
                    if a1 == 0 then
                        s_imm = -1
                    else
                        a0 = s_bmn
                        invoke sys.streq
                        if r0 ~= 0 then
                            s_imm = 1
                        else
                            s_ptr += 16
                        end
                    end
                end
                if s_imm >s 0 then
                    a0 = s_ctx
                    a1 = mem64[s_ptr + 8]
                    t0 = mem64[s_ctx + XSC_IS_VEX]
                    if t0 ~= 0 then
                        invoke enc_tbl_vex
                        goto .done
                    else
                        invoke enc_tbl_legacy
                        goto .done
                    end
                else
                    r0 = 0
                    r1 = 0
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 3: Packed Integer Shifts (SSE + VEX + MMX) ----
// enc_packed_shifts(ctx: XSimdEncCtx*) -> (handled, ok)
enc_packed_shifts:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_pk @ abi.s1, s_imm @ abi.s2, s_ptr @ abi.s3, s_bmn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_bmn = mem64[s_ctx + XSC_BASE_MN]
            r0 = 0
            r1 = 0
            addr.near @s_ptr, shift_tbl
            s_imm = 0
            while s_imm == 0 do
                a1 = mem64[s_ptr]
                if a1 == 0 then
                    s_imm = -1
                else
                    a0 = s_bmn
                    invoke sys.streq
                    if r0 ~= 0 then
                        s_imm = 1
                    else
                        s_ptr += 16
                    end
                end
            end
            r0 = 0
            r1 = 0
            if s_imm >s 0 then
                s_pk = mem64[s_ptr + 8]
                t0 = mem64[s_ctx + XSC_IS_VEX]
                if t0 == 0 then
                    // Legacy SSE/MMX shift: 2 ops, o0 = XMM or (MM && !imm_only)
                    t1 = mem64[s_ctx + XSC_NOPS]
                    if t1 == 2 then
                        a0 = mem64[s_ctx + XSC_O0]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t1 = mem64[a0 + x86_enc.XO_RCLS]
                            a4 = 0
                            if t1 == x86_enc.XR_XMM then
                                a4 = 1
                            elseif t1 == x86_enc.XR_MM then
                                t0 = s_pk
                                t0 >>= 24
                                t0 &= 1
                                if t0 == 0 then
                                    a4 = 1
                                end
                            end
                            if a4 ~= 0 then
                                a1 = mem64[s_ctx + XSC_O1]
                                t0 = mem64[a1 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_IMM then
                                    a0 = mem64[a1 + x86_enc.XO_BASE_CLS]
                                    invoke expr.eval
                                    if a3 == 0 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 := r0
                                        invoke check_imm8
                                        if r1 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        else
                                            s_imm = r0
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_INSN]
                                            a2 = mem64[s_ctx + XSC_MODE]
                                            invoke x86_enc.es_init
                                            t0 = mem64[s_ctx + XSC_O0]
                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                            if t1 ~= x86_enc.XR_MM then
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = 1
                                                invoke set_mand_pp
                                            end
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = 1
                                            a2 = s_pk
                                            a2 >>= 8
                                            a2 &= 255
                                            invoke set_legacy_op
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = s_pk
                                            t0 >>= 16
                                            t0 &= 7
                                            t0 <<= 16
                                            mem64[a0 + x86_enc.ES_MODRM] = t0
                                            t0 = mem64[s_ctx + XSC_O0]
                                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                                            invoke x86_enc.es_apply_rm_reg
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_IBYTES] = t0
                                            mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                else
                                    t0 = s_pk
                                    t0 >>= 24
                                    t0 &= 1 // imm_only
                                    if t0 == 0 then
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        t0 = mem64[s_ctx + XSC_O0]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        if t1 ~= x86_enc.XR_MM then
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = 1
                                            invoke set_mand_pp
                                        end
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 1
                                        a2 = s_pk
                                        a2 &= 255
                                        invoke set_legacy_op
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        t0 = mem64[s_ctx + XSC_O0]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a1 = 16
                                        if t1 == x86_enc.XR_MM then
                                            a1 = 8
                                        end
                                        t0 = mem64[s_ctx + XSC_O1]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        mem64[s_ctx + XSC_ARO_RCLS] = t1
                                        mem64[s_ctx + XSC_ARO_MSZ] = a1
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    // VEX packed shift: 3 ops, o0 & o1 matching XMM/YMM
                    t1 = mem64[s_ctx + XSC_NOPS]
                    if t1 == 3 then
                        a0 = mem64[s_ctx + XSC_O0]
                        a1 = mem64[s_ctx + XSC_O1]
                        a4 = 0
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        t1 = mem64[a1 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            if t1 == x86_enc.XOP_REG then
                                t0 = mem64[a0 + x86_enc.XO_RCLS]
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == t1 then
                                    if t0 == x86_enc.XR_XMM then
                                        a4 = 1
                                    elseif t0 == x86_enc.XR_YMM then
                                        a4 = 1
                                    end
                                end
                            end
                        end
                        if a4 ~= 0 then
                            a2 = mem64[s_ctx + XSC_O2]
                            t0 = mem64[a2 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                a0 = mem64[a2 + x86_enc.XO_BASE_CLS]
                                invoke expr.eval
                                if a3 == 0 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 := r0
                                    invoke check_imm8
                                    if r1 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    else
                                        s_imm = r0
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 1
                                        a2 = 1
                                        t0 = mem64[s_ctx + XSC_O0]
                                        t1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a3 = 0
                                        if t1 == x86_enc.XR_YMM then
                                            a3 = 1
                                        end
                                        a4 = 0
                                        a5 = mem64[t0 + x86_enc.XO_RNUM] // vvvv = o0!
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        t0 = s_pk
                                        t0 >>= 8
                                        t0 &= 255
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                        t0 = s_pk
                                        t0 >>= 16
                                        t0 &= 7
                                        t0 <<= 16
                                        mem64[a0 + x86_enc.ES_MODRM] = t0
                                        t0 = mem64[s_ctx + XSC_O1]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_rm_reg
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_IBYTES] = t0
                                        mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            else
                                t0 = s_pk
                                t0 >>= 24
                                t0 &= 1 // imm_only
                                if t0 == 0 then
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = 1
                                    a2 = 1
                                    t0 = mem64[s_ctx + XSC_O0]
                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                    a3 = 0
                                    if t1 == x86_enc.XR_YMM then
                                        a3 = 1
                                    end
                                    a4 = 0
                                    t0 = mem64[s_ctx + XSC_O1]
                                    a5 = mem64[t0 + x86_enc.XO_RNUM]
                                    invoke set_vex
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                    t0 = s_pk
                                    t0 &= 255
                                    mem64[a0 + x86_enc.ES_OP0] = t0
                                    t0 = mem64[s_ctx + XSC_O0]
                                    a1 = mem64[t0 + x86_enc.XO_RCLS]
                                    a2 = mem64[t0 + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    t0 = mem64[s_ctx + XSC_O2]
                                    mem64[s_ctx + XSC_ARO_OP] = t0
                                    t0 = x86_enc.XR_XMM
                                    mem64[s_ctx + XSC_ARO_RCLS] = t0
                                    t0 = 16
                                    mem64[s_ctx + XSC_ARO_MSZ] = t0
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end
// ---- Encoder Helper 4a/4b/4c: GP <-> XMM Conversions & Masks ----
// enc_conv_msk(ctx: XSimdEncCtx*) -> (handled, ok)
enc_conv_msk:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_pp @ abi.s1, s_op @ abi.s2, s_gsz @ abi.s3, s_bmn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_bmn = mem64[s_ctx + XSC_BASE_MN]
            r0 = 0
            r1 = 0

            // 4a. cvtsi2ss (pp=2) / cvtsi2sd (pp=3)
            s_pp = 2
            a0 = s_bmn
            addr.near @a1, s_cvtsi2ss
            invoke sys.streq
            if r0 == 0 then
                s_pp = 3
                a0 = s_bmn
                addr.near @a1, s_cvtsi2sd
                invoke sys.streq
            end
            if r0 ~= 0 then
                r0 = 0
                r1 = 0
                t0 = mem64[s_ctx + XSC_IS_VEX]
                t0 += 2
                t1 = mem64[s_ctx + XSC_NOPS]
                if t1 == t0 then
                    a0 = mem64[s_ctx + XSC_O0]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    if t0 == x86_enc.XOP_REG then
                        t0 = mem64[a0 + x86_enc.XO_RCLS]
                        if t0 == x86_enc.XR_XMM then
                            s_op = mem64[s_ctx + XSC_O1] // src
                            a4 = 1
                            t0 = mem64[s_ctx + XSC_IS_VEX]
                            if t0 ~= 0 then
                                t1 = mem64[s_op + x86_enc.XO_KIND]
                                if t1 ~= x86_enc.XOP_REG then
                                    a4 = 0
                                else
                                    t1 = mem64[s_op + x86_enc.XO_RCLS]
                                    if t1 ~= x86_enc.XR_XMM then
                                        a4 = 0
                                    else
                                        s_op = mem64[s_ctx + XSC_O2]
                                    end
                                end
                            end
                            if a4 ~= 0 then
                                s_gsz = 0
                                t0 = mem64[s_op + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_REG then
                                    a0 = mem64[s_op + x86_enc.XO_RCLS]
                                    invoke x86_enc.is_gp
                                    if r0 ~= 0 then
                                        a0 = mem64[s_op + x86_enc.XO_RCLS]
                                        invoke x86_enc.reg_size
                                        s_gsz = r0
                                    end
                                elseif t0 == x86_enc.XOP_MEM then
                                    s_gsz = mem64[s_op + x86_enc.XO_SZHINT]
                                    if s_gsz == 0 then
                                        t1 = mem64[s_ctx + XSC_MODE]
                                        if t1 ~= 64 then
                                            s_gsz = 4
                                        end
                                    end
                                end
                                a4 = 0
                                if s_gsz == 4 then
                                    a4 = 1
                                elseif s_gsz == 8 then
                                    t1 = mem64[s_ctx + XSC_MODE]
                                    if t1 == 64 then
                                        a4 = 1
                                    end
                                end
                                if a4 ~= 0 then
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_IS_VEX]
                                    if t0 ~= 0 then
                                        a1 = 1
                                        a2 = s_pp
                                        a3 = 0
                                        a4 = 0
                                        if s_gsz == 8 then
                                            a4 = 1
                                        end
                                        t1 = mem64[s_ctx + XSC_O1]
                                        a5 = mem64[t1 + x86_enc.XO_RNUM]
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        t0 = 0x2a
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                    else
                                        a1 = s_pp
                                        invoke set_mand_pp
                                        a0 = mem64[s_ctx + XSC_ES]
                                        if s_gsz == 8 then
                                            t0 = mem64[a0 + x86_enc.ES_REX]
                                            t0 |= 8
                                            mem64[a0 + x86_enc.ES_REX] = t0
                                        end
                                        a1 = 1
                                        a2 = 0x2a
                                        invoke set_legacy_op
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_O0]
                                    a1 = mem64[t0 + x86_enc.XO_RCLS]
                                    a2 = mem64[t0 + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    mem64[s_ctx + XSC_ARO_OP] = s_op
                                    t0 = -1
                                    mem64[s_ctx + XSC_ARO_RCLS] = t0
                                    mem64[s_ctx + XSC_ARO_MSZ] = s_gsz
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                else
                                    r0 = 0
                                    r1 = 0
                                end
                            end
                        end
                    end
                end
            else
                r0 = 0
                r1 = 0
                t0 = mem64[s_ctx + XSC_NOPS]
                if t0 == 2 then
                    // 4b. cvttss2si(2,2c), cvttsd2si(3,2c), cvtss2si(2,2d), cvtsd2si(3,2d)
                    s_pp = 2
                    s_op = 0x2c
                    a0 = s_bmn
                    addr.near @a1, s_cvttss2si
                    invoke sys.streq
                    if r0 == 0 then
                        s_pp = 3
                        s_op = 0x2c
                        a0 = s_bmn
                        addr.near @a1, s_cvttsd2si
                        invoke sys.streq
                    end
                    if r0 == 0 then
                        s_pp = 2
                        s_op = 0x2d
                        a0 = s_bmn
                        addr.near @a1, s_cvtss2si
                        invoke sys.streq
                    end
                    if r0 == 0 then
                        s_pp = 3
                        s_op = 0x2d
                        a0 = s_bmn
                        addr.near @a1, s_cvtsd2si
                        invoke sys.streq
                    end
                    if r0 ~= 0 then
                        r0 = 0
                        r1 = 0
                        a0 = mem64[s_ctx + XSC_O0]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            a0 = mem64[a0 + x86_enc.XO_RCLS]
                            invoke x86_enc.is_gp
                            if r0 ~= 0 then
                                t0 = mem64[s_ctx + XSC_O0]
                                a0 = mem64[t0 + x86_enc.XO_RCLS]
                                invoke x86_enc.reg_size
                                s_gsz = r0
                                a4 = 0
                                if s_gsz == 4 then
                                    a4 = 1
                                elseif s_gsz == 8 then
                                    t0 = mem64[s_ctx + XSC_MODE]
                                    if t0 == 64 then
                                        a4 = 1
                                    end
                                end
                                if a4 ~= 0 then
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_IS_VEX]
                                    if t0 ~= 0 then
                                        a1 = 1
                                        a2 = s_pp
                                        a3 = 0
                                        a4 = 0
                                        if s_gsz == 8 then
                                            a4 = 1
                                        end
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                    else
                                        a1 = s_pp
                                        invoke set_mand_pp
                                        a0 = mem64[s_ctx + XSC_ES]
                                        if s_gsz == 8 then
                                            t0 = mem64[a0 + x86_enc.ES_REX]
                                            t0 |= 8
                                            mem64[a0 + x86_enc.ES_REX] = t0
                                        end
                                        a1 = 1
                                        a2 = s_op
                                        invoke set_legacy_op
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_O0]
                                    a1 = mem64[t0 + x86_enc.XO_RCLS]
                                    a2 = mem64[t0 + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    a1 = 4
                                    if s_pp == 3 then
                                        a1 = 8
                                    end
                                    t0 = mem64[s_ctx + XSC_O1]
                                    mem64[s_ctx + XSC_ARO_OP] = t0
                                    t0 = x86_enc.XR_XMM
                                    mem64[s_ctx + XSC_ARO_RCLS] = t0
                                    mem64[s_ctx + XSC_ARO_MSZ] = a1
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                else
                                    r0 = 0
                                    r1 = 0
                                end
                            else
                                r0 = 0
                                r1 = 0
                            end
                        end
                    else
                        // 4c. pmovmskb(1,D7), movmskps(0,50), movmskpd(1,50)
                        s_pp = 1
                        s_op = 0xd7
                        a0 = s_bmn
                        addr.near @a1, s_pmovmskb
                        invoke sys.streq
                        if r0 == 0 then
                            s_pp = 0
                            s_op = 0x50
                            a0 = s_bmn
                            addr.near @a1, s_movmskps
                            invoke sys.streq
                        end
                        if r0 == 0 then
                            s_pp = 1
                            s_op = 0x50
                            a0 = s_bmn
                            addr.near @a1, s_movmskpd
                            invoke sys.streq
                        end
                        a4 = r0
                        r0 = 0
                        r1 = 0
                        if a4 ~= 0 then
                            a0 = mem64[s_ctx + XSC_O0]
                            a1 = mem64[s_ctx + XSC_O1]
                            t0 = mem64[a0 + x86_enc.XO_KIND]
                            t1 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                if t1 == x86_enc.XOP_REG then
                                    t1 = mem64[a1 + x86_enc.XO_RCLS]
                                    a4 = 0
                                    if t1 == x86_enc.XR_XMM then
                                        a4 = 1
                                    elseif t1 == x86_enc.XR_MM then
                                        t0 = mem64[s_ctx + XSC_IS_VEX]
                                        if t0 == 0 then
                                            if s_op == 0xd7 then
                                                s_pp = 0
                                                a4 = 1
                                            end
                                        end
                                    elseif t1 == x86_enc.XR_YMM then
                                        t0 = mem64[s_ctx + XSC_IS_VEX]
                                        if t0 ~= 0 then
                                            a4 = 1
                                        end
                                    end
                                    if a4 ~= 0 then
                                        a0 = mem64[a0 + x86_enc.XO_RCLS]
                                        invoke x86_enc.is_gp
                                        if r0 ~= 0 then
                                            t0 = mem64[s_ctx + XSC_O0]
                                            a0 = mem64[t0 + x86_enc.XO_RCLS]
                                            invoke x86_enc.reg_size
                                            a4 = 0
                                            if r0 == 4 then
                                                a4 = 1
                                            elseif r0 == 8 then
                                                t0 = mem64[s_ctx + XSC_MODE]
                                                if t0 == 64 then
                                                    a4 = 1
                                                end
                                            end
                                            if a4 ~= 0 then
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_INSN]
                                                a2 = mem64[s_ctx + XSC_MODE]
                                                invoke x86_enc.es_init
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = mem64[s_ctx + XSC_IS_VEX]
                                                if t0 ~= 0 then
                                                    a1 = 1
                                                    a2 = s_pp
                                                    t0 = mem64[s_ctx + XSC_O1]
                                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                                    a3 = 0
                                                    if t1 == x86_enc.XR_YMM then
                                                        a3 = 1
                                                    end
                                                    a4 = 0
                                                    a5 = 0
                                                    invoke set_vex
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    t0 = 1
                                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                                    mem64[a0 + x86_enc.ES_OP0] = s_op
                                                else
                                                    a1 = s_pp
                                                    invoke set_mand_pp
                                                    a0 = mem64[s_ctx + XSC_ES]
                                                    a1 = 1
                                                    a2 = s_op
                                                    invoke set_legacy_op
                                                end
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = mem64[s_ctx + XSC_O0]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_reg_fld
                                                a0 = mem64[s_ctx + XSC_ES]
                                                t0 = mem64[s_ctx + XSC_O1]
                                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                                invoke x86_enc.es_apply_rm_reg
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_BEST]
                                                invoke finish_cand
                                                goto .done
                                            else
                                                r0 = 0
                                                r1 = 0
                                            end
                                        else
                                            r0 = 0
                                            r1 = 0
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 4d: [v]movd / [v]movq ----
// enc_movdq(ctx: XSimdEncCtx*) -> (handled, ok)
enc_movdq:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_isq @ abi.s1, s_op @ abi.s2, s_reg @ abi.s3, s_rm @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_reg = 0
            s_rm = 0
            r0 = 0
            r1 = 0
            t0 = mem64[s_ctx + XSC_NOPS]
            if t0 == 2 then
                s_isq = 0
                a0 = mem64[s_ctx + XSC_BASE_MN]
                addr.near @a1, s_movd
                invoke sys.streq
                if r0 == 0 then
                    s_isq = 1
                    a0 = mem64[s_ctx + XSC_BASE_MN]
                    addr.near @a1, s_movq
                    invoke sys.streq
                end
                a3 = r0
                r0 = 0
                r1 = 0
                if a3 ~= 0 then
                    a0 = mem64[s_ctx + XSC_O0]
                    a1 = mem64[s_ctx + XSC_O1]
                    a4 = 0 // mm_side: 0=none, 1=o0 is mm, 2=o1 is mm
                    t0 = mem64[s_ctx + XSC_IS_VEX]
                    if t0 == 0 then
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 == x86_enc.XOP_REG then
                            t0 = mem64[a0 + x86_enc.XO_RCLS]
                            if t0 == x86_enc.XR_MM then
                                a4 = 1
                            end
                        end
                        if a4 == 0 then
                            t0 = mem64[a1 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_REG then
                                t0 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_MM then
                                    a4 = 2
                                end
                            end
                        end
                    end
                    if a4 ~= 0 then
                        // MMX movd / movq
                        if a4 == 1 then
                            s_reg = a0
                            s_rm = a1
                        else
                            s_reg = a1
                            s_rm = a0
                        end
                        if s_isq == 0 then
                            s_op = 0x6e
                            if a4 == 2 then
                                s_op = 0x7e
                            end
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_INSN]
                            a2 = mem64[s_ctx + XSC_MODE]
                            invoke x86_enc.es_init
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = 1
                            a2 = s_op
                            invoke set_legacy_op
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_reg + x86_enc.XO_RCLS]
                            a2 = mem64[s_reg + x86_enc.XO_RNUM]
                            invoke x86_enc.es_apply_reg_fld
                            mem64[s_ctx + XSC_ARO_OP] = s_rm
                            t0 = x86_enc.XR_GP32
                            mem64[s_ctx + XSC_ARO_RCLS] = t0
                            t0 = 4
                            mem64[s_ctx + XSC_ARO_MSZ] = t0
                            a0 = s_ctx
                            invoke apply_rm_op
                            if r0 == 0 then
                                r0 = 0
                                r1 = 0
                            elseif r0 == 2 then
                                r0 = 1
                                r1 = 0
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            end
                        else
                            // MMX movq: GP64 (REX.W 0F 6E/7E) or MM/m64 (0F 6F/7F)
                            t0 = mem64[s_rm + x86_enc.XO_KIND]
                            a3 = 0 // is_gp64
                            if t0 == x86_enc.XOP_REG then
                                t0 = mem64[s_rm + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_GP64 then
                                    a3 = 1
                                end
                            end
                            if a3 ~= 0 then
                                t0 = mem64[s_ctx + XSC_MODE]
                                if t0 == 64 then
                                    s_op = 0x6e
                                    if a4 == 2 then
                                        s_op = 0x7e
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[a0 + x86_enc.ES_REX]
                                    t0 |= 8
                                    mem64[a0 + x86_enc.ES_REX] = t0
                                    a1 = 1
                                    a2 = s_op
                                    invoke set_legacy_op
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_reg + x86_enc.XO_RCLS]
                                    a2 = mem64[s_reg + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    mem64[s_ctx + XSC_ARO_OP] = s_rm
                                    t0 = x86_enc.XR_GP64
                                    mem64[s_ctx + XSC_ARO_RCLS] = t0
                                    t0 = -1
                                    mem64[s_ctx + XSC_ARO_MSZ] = t0
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            else
                                s_op = 0x6f
                                if a4 == 2 then
                                    s_op = 0x7f
                                end
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_INSN]
                                a2 = mem64[s_ctx + XSC_MODE]
                                invoke x86_enc.es_init
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = 1
                                a2 = s_op
                                invoke set_legacy_op
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_reg + x86_enc.XO_RCLS]
                                a2 = mem64[s_reg + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                mem64[s_ctx + XSC_ARO_OP] = s_rm
                                t0 = x86_enc.XR_MM
                                mem64[s_ctx + XSC_ARO_RCLS] = t0
                                t0 = 8
                                mem64[s_ctx + XSC_ARO_MSZ] = t0
                                a0 = s_ctx
                                invoke apply_rm_op
                                if r0 == 0 then
                                    r0 = 0
                                    r1 = 0
                                elseif r0 == 2 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_BEST]
                                    invoke finish_cand
                                    goto .done
                                end
                            end
                        end
                    else
                        // XMM movd / movq
                        a4 = 0 // 1=case1a, 2=case1b, 3=case2/3
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        t1 = mem64[a1 + x86_enc.XO_KIND]
                        if s_isq ~= 0 then
                            if t0 == x86_enc.XOP_REG then
                                a2 = mem64[a0 + x86_enc.XO_RCLS]
                                if a2 == x86_enc.XR_XMM then
                                    if t1 == x86_enc.XOP_MEM then
                                        a4 = 1
                                    elseif t1 == x86_enc.XOP_REG then
                                        a2 = mem64[a1 + x86_enc.XO_RCLS]
                                        if a2 == x86_enc.XR_XMM then
                                            a4 = 1
                                        end
                                    end
                                end
                            elseif t0 == x86_enc.XOP_MEM then
                                a4 = 2
                            end
                        end
                        if a4 == 0 then
                            a4 = 3
                        end
                        if a4 == 1 then
                            // Case 1a: [v]movq xmm, xmm/m64
                            a0 = mem64[s_ctx + XSC_ES]
                            a1 = mem64[s_ctx + XSC_INSN]
                            a2 = mem64[s_ctx + XSC_MODE]
                            invoke x86_enc.es_init
                            t0 = mem64[s_ctx + XSC_IS_VEX]
                            a3 = 0 // canonical 2-byte VEX D6?
                            if t0 ~= 0 then
                                a1 = mem64[s_ctx + XSC_O1]
                                t1 = mem64[a1 + x86_enc.XO_KIND]
                                if t1 == x86_enc.XOP_REG then
                                    a0 = mem64[s_ctx + XSC_O0]
                                    t1 = mem64[a0 + x86_enc.XO_RNUM]
                                    if t1 <s 8 then
                                        t1 = mem64[a1 + x86_enc.XO_RNUM]
                                        if t1 >=s 8 then
                                            a3 = 1
                                        end
                                    end
                                end
                            end
                            if a3 ~= 0 then
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = 1
                                a2 = 1
                                a3 = 0
                                a4 = 0
                                a5 = 0
                                invoke set_vex
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_OPLEN] = t0
                                t0 = 0xd6
                                mem64[a0 + x86_enc.ES_OP0] = t0
                                t0 = mem64[s_ctx + XSC_O1]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_rm_reg
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                if t0 ~= 0 then
                                    a1 = 1
                                    a2 = 2
                                    a3 = 0
                                    a4 = 0
                                    a5 = 0
                                    invoke set_vex
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                    t0 = 0x7e
                                    mem64[a0 + x86_enc.ES_OP0] = t0
                                else
                                    a1 = 2
                                    invoke set_mand_pp
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = 1
                                    a2 = 0x7e
                                    invoke set_legacy_op
                                end
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                t0 = mem64[s_ctx + XSC_O1]
                                mem64[s_ctx + XSC_ARO_OP] = t0
                                t0 = x86_enc.XR_XMM
                                mem64[s_ctx + XSC_ARO_RCLS] = t0
                                t0 = 8
                                mem64[s_ctx + XSC_ARO_MSZ] = t0
                                a0 = s_ctx
                                invoke apply_rm_op
                                if r0 == 0 then
                                    r0 = 0
                                    r1 = 0
                                elseif r0 == 2 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_BEST]
                                    invoke finish_cand
                                    goto .done
                                end
                            end
                        elseif a4 == 2 then
                            // Case 1b: [v]movq m64, xmm
                            if t1 == x86_enc.XOP_REG then
                                t0 = mem64[a1 + x86_enc.XO_RCLS]
                                if t0 == x86_enc.XR_XMM then
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_IS_VEX]
                                    if t0 ~= 0 then
                                        a1 = 1
                                        a2 = 1
                                        a3 = 0
                                        a4 = 0
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        t0 = 0xd6
                                        mem64[a0 + x86_enc.ES_OP0] = t0
                                    else
                                        a1 = 1
                                        invoke set_mand_pp
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = 1
                                        a2 = 0xd6
                                        invoke set_legacy_op
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_O1]
                                    a1 = mem64[t0 + x86_enc.XO_RCLS]
                                    a2 = mem64[t0 + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    t0 = mem64[s_ctx + XSC_O0]
                                    mem64[s_ctx + XSC_ARO_OP] = t0
                                    t0 = -3
                                    mem64[s_ctx + XSC_ARO_RCLS] = t0
                                    t0 = 8
                                    mem64[s_ctx + XSC_ARO_MSZ] = t0
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            end
                        else
                            // Case 2/3: movd xmm, r/m32 (6E) / movq xmm, r64 (6E, W=1) / store (7E)
                            a3 = 1
                            if s_isq ~= 0 then
                                a2 = mem64[s_ctx + XSC_MODE]
                                if a2 ~= 64 then
                                    a3 = 0
                                end
                            end
                            if a3 ~= 0 then
                                s_op = 0
                                if t0 == x86_enc.XOP_REG then
                                    a2 = mem64[a0 + x86_enc.XO_RCLS]
                                    if a2 == x86_enc.XR_XMM then
                                        s_op = 0x6e
                                        s_reg = a0
                                        s_rm = a1
                                    end
                                end
                                if s_op == 0 then
                                    if t1 == x86_enc.XOP_REG then
                                        a2 = mem64[a1 + x86_enc.XO_RCLS]
                                        if a2 == x86_enc.XR_XMM then
                                            s_op = 0x7e
                                            s_reg = a1
                                            s_rm = a0
                                        end
                                    end
                                end
                                if s_op ~= 0 then
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_ctx + XSC_INSN]
                                    a2 = mem64[s_ctx + XSC_MODE]
                                    invoke x86_enc.es_init
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = mem64[s_ctx + XSC_IS_VEX]
                                    if t0 ~= 0 then
                                        a1 = 1
                                        a2 = 1
                                        a3 = 0
                                        a4 = s_isq
                                        a5 = 0
                                        invoke set_vex
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = 1
                                        mem64[a0 + x86_enc.ES_OPLEN] = t0
                                        mem64[a0 + x86_enc.ES_OP0] = s_op
                                    else
                                        a1 = 1
                                        invoke set_mand_pp
                                        a0 = mem64[s_ctx + XSC_ES]
                                        if s_isq ~= 0 then
                                            t0 = mem64[a0 + x86_enc.ES_REX]
                                            t0 |= 8
                                            mem64[a0 + x86_enc.ES_REX] = t0
                                        end
                                        a1 = 1
                                        a2 = s_op
                                        invoke set_legacy_op
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = mem64[s_reg + x86_enc.XO_RCLS]
                                    a2 = mem64[s_reg + x86_enc.XO_RNUM]
                                    invoke x86_enc.es_apply_reg_fld
                                    a1 = x86_enc.XR_GP32
                                    a2 = 4
                                    if s_isq ~= 0 then
                                        a1 = x86_enc.XR_GP64
                                        a2 = -1
                                    end
                                    mem64[s_ctx + XSC_ARO_OP] = s_rm
                                    mem64[s_ctx + XSC_ARO_RCLS] = a1
                                    mem64[s_ctx + XSC_ARO_MSZ] = a2
                                    a0 = s_ctx
                                    invoke apply_rm_op
                                    if r0 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    elseif r0 == 2 then
                                        r0 = 1
                                        r1 = 0
                                        goto .done
                                    else
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_BEST]
                                        invoke finish_cand
                                        goto .done
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Encoder Helper 4e/4f/4g: pextr*, extractps, pinsr*, movnti, MMX/SSE bridge ----
// enc_pextr_pinsr_mmx(ctx: XSimdEncCtx*) -> (handled, ok)
enc_pextr_pinsr_mmx:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_op @ abi.s1, s_aux @ abi.s2, s_imm @ abi.s3, s_bmn @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_src: u64), align 16
            s_ctx = a0
            s_op = 0
            s_aux = 0
            s_bmn = mem64[s_ctx + XSC_BASE_MN]
            r0 = 0
            r1 = 0
            a4 = 0 // matched_pextr

            // 4e. pextrb(14), pextrw(15/C5), pextrd(16,0), pextrq(16,1), extractps(17) (3 ops)
            t0 = mem64[s_ctx + XSC_NOPS]
            if t0 == 3 then
                s_op = 0x14
                s_aux = 0
                a0 = s_bmn
                addr.near @a1, s_pextrb
                invoke sys.streq
                if r0 == 0 then
                    s_op = 0x15
                    a0 = s_bmn
                    addr.near @a1, s_pextrw
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_op = 0x16
                    a0 = s_bmn
                    addr.near @a1, s_pextrd
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_op = 0x16
                    s_aux = 1
                    a0 = s_bmn
                    addr.near @a1, s_pextrq
                    invoke sys.streq
                end
                if r0 == 0 then
                    s_op = 0x17
                    s_aux = 0
                    a0 = s_bmn
                    addr.near @a1, s_extractps
                    invoke sys.streq
                end
                a4 = r0
            end
            r0 = 0
            r1 = 0
            if a4 ~= 0 then
                a3 = 1
                if s_aux ~= 0 then
                    t0 = mem64[s_ctx + XSC_MODE]
                    if t0 ~= 64 then
                        a3 = 0
                    end
                end
                if a3 ~= 0 then
                    a0 = mem64[s_ctx + XSC_O1]
                    a1 = mem64[s_ctx + XSC_O2]
                    t0 = mem64[a0 + x86_enc.XO_KIND]
                    t1 = mem64[a1 + x86_enc.XO_KIND]
                    if t0 ~= x86_enc.XOP_REG then
                        a3 = 0
                    elseif t1 ~= x86_enc.XOP_IMM then
                        a3 = 0
                    else
                        t0 = mem64[a0 + x86_enc.XO_RCLS]
                        if t0 == x86_enc.XR_XMM then
                            a3 = 1
                        elseif t0 == x86_enc.XR_MM then
                            t1 = mem64[s_ctx + XSC_IS_VEX]
                            if t1 ~= 0 then
                                a3 = 0
                            elseif s_op ~= 0x15 then
                                a3 = 0
                            else
                                t1 = mem64[s_ctx + XSC_O0]
                                t1 = mem64[t1 + x86_enc.XO_KIND]
                                if t1 ~= x86_enc.XOP_REG then
                                    a3 = 0
                                end
                            end
                        else
                            a3 = 0
                        end
                    end
                end
                if a3 ~= 0 then
                    a0 = mem64[s_ctx + XSC_O2]
                    a0 = mem64[a0 + x86_enc.XO_BASE_CLS]
                    invoke expr.eval
                    if a3 == 0 then
                        r0 = 1
                        r1 = 0
                        goto .done
                    else
                        a0 := r0
                        invoke check_imm8
                        if r1 == 0 then
                            r0 = 0
                            r1 = 0
                        else
                            s_imm = r0
                            // Canonical SSE2/AVX/MMX pextrw r32/64, xmm/mm, imm8 -> C5
                            a4 = 0 // 0=px_3a, 1=px_c5, 2=unhandled
                            if s_op == 0x15 then
                                a0 = mem64[s_ctx + XSC_O0]
                                t0 = mem64[a0 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_REG then
                                    t1 = mem64[a0 + x86_enc.XO_RCLS]
                                    if t1 == x86_enc.XR_GP32 then
                                        a4 = 1
                                    elseif t1 == x86_enc.XR_GP64 then
                                        t0 = mem64[s_ctx + XSC_MODE]
                                        if t0 == 64 then
                                            a4 = 1
                                        else
                                            a4 = 2
                                        end
                                    else
                                        a4 = 2
                                    end
                                end
                            end
                            if a4 == 2 then
                                r0 = 0
                                r1 = 0
                            elseif a4 == 1 then
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_INSN]
                                a2 = mem64[s_ctx + XSC_MODE]
                                invoke x86_enc.es_init
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_IS_VEX]
                                if t0 ~= 0 then
                                    a1 = 1
                                    a2 = 1
                                    a3 = 0
                                    a4 = 0
                                    a5 = 0
                                    invoke set_vex
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                    t0 = 0xc5
                                    mem64[a0 + x86_enc.ES_OP0] = t0
                                else
                                    t0 = mem64[s_ctx + XSC_O1]
                                    t1 = mem64[t0 + x86_enc.XO_RCLS]
                                    if t1 ~= x86_enc.XR_MM then
                                        a1 = 1
                                        invoke set_mand_pp
                                    end
                                    a0 = mem64[s_ctx + XSC_ES]
                                    a1 = 1
                                    a2 = 0xc5
                                    invoke set_legacy_op
                                end
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_O1]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_rm_reg
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = 1
                                mem64[a0 + x86_enc.ES_IBYTES] = t0
                                mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                a1 = mem64[s_ctx + XSC_BEST]
                                invoke finish_cand
                                goto .done
                            else
                                a0 = mem64[s_ctx + XSC_ES]
                                a1 = mem64[s_ctx + XSC_INSN]
                                a2 = mem64[s_ctx + XSC_MODE]
                                invoke x86_enc.es_init
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_IS_VEX]
                                if t0 ~= 0 then
                                    a1 = 3
                                    a2 = 1
                                    a3 = 0
                                    a4 = s_aux
                                    a5 = 0
                                    invoke set_vex
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_OPLEN] = t0
                                    mem64[a0 + x86_enc.ES_OP0] = s_op
                                else
                                    a1 = 1
                                    invoke set_mand_pp
                                    a0 = mem64[s_ctx + XSC_ES]
                                    if s_aux ~= 0 then
                                        t0 = mem64[a0 + x86_enc.ES_REX]
                                        t0 |= 8
                                        mem64[a0 + x86_enc.ES_REX] = t0
                                    end
                                    a1 = 3
                                    a2 = s_op
                                    invoke set_legacy_op
                                end
                                a0 = mem64[s_ctx + XSC_ES]
                                t0 = mem64[s_ctx + XSC_O1]
                                a1 = mem64[t0 + x86_enc.XO_RCLS]
                                a2 = mem64[t0 + x86_enc.XO_RNUM]
                                invoke x86_enc.es_apply_reg_fld
                                if s_op == 0x14 then
                                    a1 = -4
                                    a2 = 1
                                elseif s_op == 0x15 then
                                    a1 = -3
                                    a2 = 2
                                elseif s_op == 0x17 then
                                    a1 = -4
                                    a2 = 4
                                elseif s_aux == 0 then
                                    a1 = x86_enc.XR_GP32
                                    a2 = 4
                                else
                                    a1 = x86_enc.XR_GP64
                                    a2 = 8
                                end
                                t0 = mem64[s_ctx + XSC_O0]
                                mem64[s_ctx + XSC_ARO_OP] = t0
                                mem64[s_ctx + XSC_ARO_RCLS] = a1
                                mem64[s_ctx + XSC_ARO_MSZ] = a2
                                a0 = s_ctx
                                invoke apply_rm_op
                                if r0 == 0 then
                                    r0 = 0
                                    r1 = 0
                                elseif r0 == 2 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 = mem64[s_ctx + XSC_ES]
                                    t0 = 1
                                    mem64[a0 + x86_enc.ES_IBYTES] = t0
                                    mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                    a1 = mem64[s_ctx + XSC_BEST]
                                    invoke finish_cand
                                    goto .done
                                end
                            end
                        end
                    end
                end
            else
                // 4f. pinsrb(3,20), pinsrw(1,C4), pinsrd(3,22), pinsrq(3|100,22)
                a4 = 0
                t0 = mem64[s_ctx + XSC_IS_VEX]
                t0 += 3
                t1 = mem64[s_ctx + XSC_NOPS]
                if t1 == t0 then
                    s_op = 0x20
                    s_aux = 3
                    a0 = s_bmn
                    addr.near @a1, s_pinsrb
                    invoke sys.streq
                    if r0 == 0 then
                        s_op = 0xc4
                        s_aux = 1
                        a0 = s_bmn
                        addr.near @a1, s_pinsrw
                        invoke sys.streq
                    end
                    if r0 == 0 then
                        s_op = 0x22
                        s_aux = 3
                        a0 = s_bmn
                        addr.near @a1, s_pinsrd
                        invoke sys.streq
                    end
                    if r0 == 0 then
                        s_op = 0x22
                        s_aux = 0x103
                        a0 = s_bmn
                        addr.near @a1, s_pinsrq
                        invoke sys.streq
                    end
                    a4 = r0
                end
                r0 = 0
                r1 = 0
                if a4 ~= 0 then
                    a3 = 1
                    t0 = s_aux
                    t0 &= 0x100
                    if t0 ~= 0 then
                        t1 = mem64[s_ctx + XSC_MODE]
                        if t1 ~= 64 then
                            a3 = 0
                        end
                    end
                    if a3 ~= 0 then
                        a0 = mem64[s_ctx + XSC_O0]
                        t0 = mem64[a0 + x86_enc.XO_KIND]
                        if t0 ~= x86_enc.XOP_REG then
                            a3 = 0
                        else
                            t0 = mem64[a0 + x86_enc.XO_RCLS]
                            if t0 == x86_enc.XR_XMM then
                                a3 = 1
                            elseif t0 == x86_enc.XR_MM then
                                t1 = mem64[s_ctx + XSC_IS_VEX]
                                if t1 ~= 0 then
                                    a3 = 0
                                elseif s_op ~= 0xc4 then
                                    a3 = 0
                                end
                            else
                                a3 = 0
                            end
                        end
                    end
                    if a3 ~= 0 then
                        a1 = mem64[s_ctx + XSC_O1]
                        a2 = mem64[s_ctx + XSC_O2]
                        t0 = mem64[s_ctx + XSC_IS_VEX]
                        if t0 ~= 0 then
                            t1 = mem64[a1 + x86_enc.XO_KIND]
                            if t1 ~= x86_enc.XOP_REG then
                                a3 = 0
                            else
                                t1 = mem64[a1 + x86_enc.XO_RCLS]
                                if t1 ~= x86_enc.XR_XMM then
                                    a3 = 0
                                else
                                    a1 = mem64[s_ctx + XSC_O2]
                                    a2 = mem64[s_ctx + XSC_O3]
                                end
                            end
                        end
                        if a3 ~= 0 then
                            t0 = mem64[a2 + x86_enc.XO_KIND]
                            if t0 == x86_enc.XOP_IMM then
                                mem64[stack + frame.f_src] = a1
                                a0 = mem64[a2 + x86_enc.XO_BASE_CLS]
                                invoke expr.eval
                                if a3 == 0 then
                                    r0 = 1
                                    r1 = 0
                                    goto .done
                                else
                                    a0 := r0
                                    invoke check_imm8
                                    if r1 == 0 then
                                        r0 = 0
                                        r1 = 0
                                    else
                                        s_imm = r0
                                        a0 = mem64[s_ctx + XSC_ES]
                                        a1 = mem64[s_ctx + XSC_INSN]
                                        a2 = mem64[s_ctx + XSC_MODE]
                                        invoke x86_enc.es_init
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_IS_VEX]
                                        if t0 ~= 0 then
                                            a1 = s_aux
                                            a1 &= 7
                                            a2 = 1
                                            a3 = 0
                                            a4 = s_aux
                                            a4 >>= 8
                                            t1 = mem64[s_ctx + XSC_O1]
                                            a5 = mem64[t1 + x86_enc.XO_RNUM]
                                            invoke set_vex
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_OPLEN] = t0
                                            mem64[a0 + x86_enc.ES_OP0] = s_op
                                        else
                                            t0 = mem64[s_ctx + XSC_O0]
                                            t1 = mem64[t0 + x86_enc.XO_RCLS]
                                            if t1 ~= x86_enc.XR_MM then
                                                a1 = 1
                                                invoke set_mand_pp
                                            end
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = s_aux
                                            t0 &= 0x100
                                            if t0 ~= 0 then
                                                t1 = mem64[a0 + x86_enc.ES_REX]
                                                t1 |= 8
                                                mem64[a0 + x86_enc.ES_REX] = t1
                                            end
                                            a1 = s_aux
                                            a1 &= 7
                                            a2 = s_op
                                            invoke set_legacy_op
                                        end
                                        a0 = mem64[s_ctx + XSC_ES]
                                        t0 = mem64[s_ctx + XSC_O0]
                                        a1 = mem64[t0 + x86_enc.XO_RCLS]
                                        a2 = mem64[t0 + x86_enc.XO_RNUM]
                                        invoke x86_enc.es_apply_reg_fld
                                        if s_op == 0x20 then
                                            a1 = -4
                                            a2 = 1
                                        elseif s_op == 0xc4 then
                                            a1 = -4
                                            a2 = 2
                                        else
                                            t0 = s_aux
                                            t0 &= 0x100
                                            if t0 == 0 then
                                                a1 = x86_enc.XR_GP32
                                                a2 = 4
                                            else
                                                a1 = x86_enc.XR_GP64
                                                a2 = 8
                                            end
                                        end
                                        t0 = mem64[stack + frame.f_src]
                                        mem64[s_ctx + XSC_ARO_OP] = t0
                                        mem64[s_ctx + XSC_ARO_RCLS] = a1
                                        mem64[s_ctx + XSC_ARO_MSZ] = a2
                                        a0 = s_ctx
                                        invoke apply_rm_op
                                        if r0 == 0 then
                                            r0 = 0
                                            r1 = 0
                                        elseif r0 == 2 then
                                            r0 = 1
                                            r1 = 0
                                            goto .done
                                        else
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = 1
                                            mem64[a0 + x86_enc.ES_IBYTES] = t0
                                            mem64[a0 + x86_enc.ES_IVAL] = s_imm
                                            a1 = mem64[s_ctx + XSC_BEST]
                                            invoke finish_cand
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                else
                    // 4g. Legacy-only 2-op: movnti & mmx_br_tbl
                    t0 = mem64[s_ctx + XSC_IS_VEX]
                    t1 = mem64[s_ctx + XSC_NOPS]
                    if t0 == 0 then
                        if t1 == 2 then
                            a0 = mem64[s_ctx + XSC_MNEM]
                            addr.near @a1, s_movnti
                            invoke sys.streq
                            if r0 ~= 0 then
                                r0 = 0
                                r1 = 0
                                a0 = mem64[s_ctx + XSC_O0]
                                a1 = mem64[s_ctx + XSC_O1]
                                t0 = mem64[a0 + x86_enc.XO_KIND]
                                t1 = mem64[a1 + x86_enc.XO_KIND]
                                if t0 == x86_enc.XOP_MEM then
                                    if t1 == x86_enc.XOP_REG then
                                        t0 = mem64[a1 + x86_enc.XO_RCLS]
                                        s_aux = 0
                                        if t0 == x86_enc.XR_GP32 then
                                            s_aux = 4
                                        elseif t0 == x86_enc.XR_GP64 then
                                            t1 = mem64[s_ctx + XSC_MODE]
                                            if t1 == 64 then
                                                s_aux = 8
                                            end
                                        end
                                        if s_aux ~= 0 then
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_INSN]
                                            a2 = mem64[s_ctx + XSC_MODE]
                                            invoke x86_enc.es_init
                                            a0 = mem64[s_ctx + XSC_ES]
                                            if s_aux == 8 then
                                                t0 = mem64[a0 + x86_enc.ES_REX]
                                                t0 |= 8
                                                mem64[a0 + x86_enc.ES_REX] = t0
                                            end
                                            a1 = 1
                                            a2 = 0xc3
                                            invoke set_legacy_op
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = mem64[s_ctx + XSC_O1]
                                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                                            invoke x86_enc.es_apply_reg_fld
                                            t0 = mem64[s_ctx + XSC_O0]
                                            mem64[s_ctx + XSC_ARO_OP] = t0
                                            t0 = -3
                                            mem64[s_ctx + XSC_ARO_RCLS] = t0
                                            mem64[s_ctx + XSC_ARO_MSZ] = s_aux
                                            a0 = s_ctx
                                            invoke apply_rm_op
                                            if r0 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            elseif r0 == 2 then
                                                r0 = 1
                                                r1 = 0
                                                goto .done
                                            else
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_BEST]
                                                invoke finish_cand
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            else
                                // mmx_br_tbl
                                addr.near @s_op, mmx_br_tbl
                                s_imm = 0
                                while s_imm == 0 do
                                    a1 = mem64[s_op]
                                    if a1 == 0 then
                                        s_imm = -1
                                    else
                                        a0 = mem64[s_ctx + XSC_MNEM]
                                        invoke sys.streq
                                        if r0 ~= 0 then
                                            s_imm = 1
                                        else
                                            s_op += 16
                                        end
                                    end
                                end
                                r0 = 0
                                r1 = 0
                                if s_imm >s 0 then
                                    s_aux = mem64[s_op + 8]
                                    a0 = mem64[s_ctx + XSC_O0]
                                    t0 = mem64[a0 + x86_enc.XO_KIND]
                                    if t0 == x86_enc.XOP_REG then
                                        t0 = mem64[a0 + x86_enc.XO_RCLS]
                                        t1 = s_aux
                                        t1 >>= 16
                                        t1 &= 255
                                        if t0 == t1 then
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = mem64[s_ctx + XSC_INSN]
                                            a2 = mem64[s_ctx + XSC_MODE]
                                            invoke x86_enc.es_init
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = s_aux
                                            a1 >>= 8
                                            a1 &= 3
                                            invoke set_mand_pp
                                            a0 = mem64[s_ctx + XSC_ES]
                                            a1 = 1
                                            a2 = s_aux
                                            a2 &= 255
                                            invoke set_legacy_op
                                            a0 = mem64[s_ctx + XSC_ES]
                                            t0 = mem64[s_ctx + XSC_O0]
                                            a1 = mem64[t0 + x86_enc.XO_RCLS]
                                            a2 = mem64[t0 + x86_enc.XO_RNUM]
                                            invoke x86_enc.es_apply_reg_fld
                                            a1 = s_aux
                                            a1 >>= 24
                                            a1 &= 255
                                            a2 = s_aux
                                            a2 >>= 32
                                            a2 &= 255
                                            if a2 == 0xff then
                                                a2 = -1
                                            end
                                            t0 = mem64[s_ctx + XSC_O1]
                                            mem64[s_ctx + XSC_ARO_OP] = t0
                                            mem64[s_ctx + XSC_ARO_RCLS] = a1
                                            mem64[s_ctx + XSC_ARO_MSZ] = a2
                                            a0 = s_ctx
                                            invoke apply_rm_op
                                            if r0 == 0 then
                                                r0 = 0
                                                r1 = 0
                                            elseif r0 == 2 then
                                                r0 = 1
                                                r1 = 0
                                                goto .done
                                            else
                                                a0 = mem64[s_ctx + XSC_ES]
                                                a1 = mem64[s_ctx + XSC_BEST]
                                                invoke finish_cand
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
            r1 = 0
        .done:
        end
        ret
    end

// ---- Main SIMD Encoder Entry ----
// try_encode(insn*, mode_bits, best*, es*, mem*) -> (handled, ok)
try_encode:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, locals(f_ctx: u8[128]), align 16
            addr_stack @s_ctx, frame.f_ctx
            mem64[s_ctx + XSC_INSN] = a0
            mem64[s_ctx + XSC_MODE] = a1
            mem64[s_ctx + XSC_BEST] = a2
            mem64[s_ctx + XSC_ES] = a3
            mem64[s_ctx + XSC_MEM] = a4
            t0 = mem64[a0 + x86_enc.XI_MNEM]
            mem64[s_ctx + XSC_MNEM] = t0
            t1 = mem64[a0 + x86_enc.XI_NOPS]
            mem64[s_ctx + XSC_NOPS] = t1
            t1 = a0
            t1 += x86_enc.XI_OPS
            mem64[s_ctx + XSC_O0] = t1
            t1 += x86_enc.XO_SIZE
            mem64[s_ctx + XSC_O1] = t1
            t1 += x86_enc.XO_SIZE
            mem64[s_ctx + XSC_O2] = t1
            t1 += x86_enc.XO_SIZE
            mem64[s_ctx + XSC_O3] = t1

            // Try x87 first if mnemonic starts with 'f' or 'w'
            t1 = mem8[t0]
            if t1 == 'f' then
                invoke x86_x87.try_encode
            elseif t1 == 'w' then
                invoke x86_x87.try_encode
            else
                r0 = 0
                r1 = 0
            end

            if r0 == 0 then
                t0 = mem64[s_ctx + XSC_MNEM]
                t1 = mem8[t0]
                a1 = 0
                if t1 == 'v' then
                    a1 = 1
                end
                mem64[s_ctx + XSC_IS_VEX] = a1
                t0 += a1
                mem64[s_ctx + XSC_BASE_MN] = t0

                a0 = s_ctx
                invoke enc_0op_1op
                if r0 == 0 then
                    t0 = mem64[s_ctx + XSC_IS_VEX]
                    if t0 ~= 0 then
                        a0 = s_ctx
                        invoke enc_vex_fma_bcast
                        if r0 == 0 then
                            a0 = s_ctx
                            invoke enc_vex_perm_gather
                        end
                        if r0 == 0 then
                            a0 = s_ctx
                            invoke enc_vex_extr_p4
                        end
                    end
                end
                if r0 == 0 then
                    a0 = s_ctx
                    invoke enc_tbl_simd
                end
                if r0 == 0 then
                    a0 = s_ctx
                    invoke enc_packed_shifts
                end
                if r0 == 0 then
                    a0 = s_ctx
                    invoke enc_conv_msk
                end
                if r0 == 0 then
                    a0 = s_ctx
                    invoke enc_movdq
                end
                if r0 == 0 then
                    a0 = s_ctx
                    invoke enc_pextr_pinsr_mmx
                end
            end
        end
        ret
    end
// ============================================================================
// x86-64 SSE2..SSE4.1 & VEX AVX/AVX2/FMA3 Disassembler
// ============================================================================

// Helper: out_vreg(is_ymm[0|1], idx)
out_vreg:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, s_idx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            s_idx = a1
            if a0 ~= 0 then
                a0 = 'y'
            else
                a0 = 'x'
            end
            invoke sys.out_push_byte
            addr.near @a0, s_mm
            invoke sys.out_cstr
            a0 = s_idx
            invoke sys.out_dec
        end
        ret
    end

// Helper: out_mm(idx) -> outputs "mm0".."mm7"
out_mm:
    do portable
        let a0 @ abi.arg0, s_idx @ abi.s0
        frame save abi.lr, abi.s0, align 16
            a0 &= 7
            s_idx = a0
            addr.near @a0, s_mm
            invoke sys.out_cstr
            a0 = s_idx
            invoke sys.out_dec
        end
        ret
    end

// ---- Disassembler Helper 1: 1-op & legacy specials (emms, movnti, prefetch*, [v]ld/stmxcsr, clflush) ----
// disasm_simd_1op(ctx: XSimdDisCtx*) -> status (0=next, 1=ok, 2=fail)
disasm_simd_1op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_dc @ abi.s1, s_reg @ abi.s2, s_rm @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, align 16
            s_ctx = a0
            s_dc = mem64[s_ctx + XDC_DC]
            r0 = 0
            t0 = mem64[s_ctx + XDC_MAP]
            t1 = mem64[s_ctx + XDC_PP]
            if t0 == 1 then
                if t1 == 0 then
                    a1 = mem64[s_ctx + XDC_OP]
                    a2 = mem64[s_ctx + XDC_IS_VEX]
                    if a1 == 0xae then
                        // [v]ldmxcsr (/2), [v]stmxcsr (/3), clflush (/7 legacy)
                        t0 = mem64[s_dc + x86_dis.DC_POS]
                        t1 = mem64[s_dc + x86_dis.DC_LEN]
                        if t0 >=s t1 then
                            r0 = 2
                            goto .done
                        else
                            a0 = mem64[s_dc + x86_dis.DC_CODE]
                            a3 = mem8[a0 + t0]
                            t0 = a3
                            t0 &= 0xc0
                            if t0 == 0xc0 then
                                r0 = 2
                                goto .done
                            else
                                a3 >>= 3
                                a3 &= 7
                                if a3 == 2 then
                                    a0 = 1 // mxcsr
                                elseif a3 == 3 then
                                    a0 = 1 // mxcsr
                                elseif a2 == 0 then
                                    if a3 == 7 then
                                        a0 = 2 // clflush
                                    else
                                        a0 = 0
                                    end
                                else
                                    a0 = 0
                                end
                                if a0 == 0 then
                                    r0 = 2
                                    goto .done
                                elseif a0 == 2 then
                                    a0 = s_dc
                                    a1 = 1
                                    a2 = 0
                                    a3 = 0
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_rm = a2
                                        addr.near @a0, s_clflush
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        r0 = 1
                                        goto .done
                                    end
                                else
                                    a3 = 1
                                    if a2 ~= 0 then
                                        t0 = mem64[s_ctx + XDC_VVVV]
                                        if t0 ~= 0 then
                                            a3 = 0
                                        end
                                    end
                                    if a3 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        a0 = s_dc
                                        a1 = 4
                                        a2 = 0
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_reg &= 7
                                            s_rm = a2
                                            t0 = mem64[s_ctx + XDC_IS_VEX]
                                            if t0 ~= 0 then
                                                a0 = 'v'
                                                invoke sys.out_push_byte
                                            end
                                            if s_reg == 3 then
                                                addr.near @a0, s_stmxcsr
                                            else
                                                addr.near @a0, s_ldmxcsr
                                            end
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            r0 = 1
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    elseif a2 == 0 then
                        if a1 == 0x77 then
                            addr.near @a0, s_emms
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        elseif a1 == 0xc3 then
                            // 0F C3: movnti m32/64, r32/64 (mod != 3)
                            t0 = mem64[s_dc + x86_dis.DC_POS]
                            t1 = mem64[s_dc + x86_dis.DC_LEN]
                            if t0 >=s t1 then
                                r0 = 2
                                goto .done
                            else
                                a0 = mem64[s_dc + x86_dis.DC_CODE]
                                a3 = mem8[a0 + t0]
                                a3 &= 0xc0
                                if a3 == 0xc0 then
                                    r0 = 2
                                    goto .done
                                else
                                    s_aux = 4
                                    t0 = mem64[s_ctx + XDC_PFX]
                                    t0 &= 0x800
                                    if t0 ~= 0 then
                                        s_aux = 8
                                    end
                                    a0 = s_dc
                                    a1 = s_aux
                                    a2 = 0
                                    a3 = 0
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_reg = a1
                                        s_rm = a2
                                        addr.near @a0, s_movnti
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = s_aux
                                        a1 = s_reg
                                        a2 = 1
                                        invoke x86_dis.gp_name
                                        a0 := r0
                                        invoke sys.out_cstr
                                        r0 = 1
                                        goto .done
                                    end
                                end
                            end
                        elseif a1 == 0x18 then
                            // prefetch* (mod != 3, ext 0..3)
                            t0 = mem64[s_dc + x86_dis.DC_POS]
                            t1 = mem64[s_dc + x86_dis.DC_LEN]
                            if t0 >=s t1 then
                                r0 = 2
                                goto .done
                            else
                                a0 = mem64[s_dc + x86_dis.DC_CODE]
                                a3 = mem8[a0 + t0]
                                t0 = a3
                                t0 &= 0xc0
                                if t0 == 0xc0 then
                                    r0 = 2
                                    goto .done
                                else
                                    a3 >>= 3
                                    a3 &= 7
                                    if a3 >s 3 then
                                        r0 = 2
                                        goto .done
                                    else
                                        a0 = s_dc
                                        a1 = 1
                                        a2 = 0
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_reg &= 7
                                            s_rm = a2
                                            if s_reg == 0 then
                                                addr.near @a0, s_prefetchnta
                                            elseif s_reg == 1 then
                                                addr.near @a0, s_prefetcht0
                                            elseif s_reg == 2 then
                                                addr.near @a0, s_prefetcht1
                                            else
                                                addr.near @a0, s_prefetcht2
                                            end
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            r0 = 1
                                            goto .done
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Disassembler Helper 2: VEX-only specials (map=1 vzero*, map=2 gathers/FMA3/bcast/perm/maskmov) ----
// disasm_simd_vex_m2(ctx: XSimdDisCtx*) -> status (0=next, 1=ok, 2=fail)
disasm_simd_vex_m2:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_dc @ abi.s1, s_reg @ abi.s2, s_rm @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_mod: u64, f_sib: u64, f_hd: u64, f_dv: u64, f_dy: u64, f_iy: u64), align 16
            s_ctx = a0
            s_dc = mem64[s_ctx + XDC_DC]
            r0 = 0
            a1 = mem64[s_ctx + XDC_MAP]
            a2 = mem64[s_ctx + XDC_PP]
            a3 = mem64[s_ctx + XDC_OP]

            // vzeroupper / vzeroall: map=1, pp=0, op=0x77, vvvv==0
            if a1 == 1 then
                if a2 == 0 then
                    if a3 == 0x77 then
                        t0 = mem64[s_ctx + XDC_VVVV]
                        if t0 ~= 0 then
                            r0 = 2
                            goto .done
                        else
                            t1 = mem64[s_ctx + XDC_IS_YMM]
                            if t1 ~= 0 then
                                addr.near @a0, s_vzeroall
                            else
                                addr.near @a0, s_vzeroupper
                            end
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        end
                    end
                end
            elseif a1 == 2 then
                if a2 == 1 then
                    // Classify map=2, pp=1 opcodes:
                    // 1=gather(90..93), 2=fma_as(96/97/a6/a7/b6/b7), 3=fma_std(98..9f/a8..af/b8..bf),
                    // 4=bcast, 5=vpermd/vpermps, 6=vpermil_r, 7=vmaskmov
                    a0 = 0
                    if a3 >=s 0x90 then
                        if a3 <=s 0x93 then
                            a0 = 1
                        end
                    end
                    if a0 == 0 then
                        t0 = a3
                        t0 &= 0xfe
                        if t0 == 0x96 then
                            a0 = 2
                        elseif t0 == 0xa6 then
                            a0 = 2
                        elseif t0 == 0xb6 then
                            a0 = 2
                        else
                            t0 = a3
                            t0 &= 0xf8
                            if t0 == 0x98 then
                                a0 = 3
                            elseif t0 == 0xa8 then
                                a0 = 3
                            elseif t0 == 0xb8 then
                                a0 = 3
                            end
                        end
                    end

                    if a0 == 1 then
                        // AVX2 VSIB gathers: op 0x90..0x93
                        a0 = s_dc
                        invoke x86_dis.dec_u8
                        if r1 == 0 then
                            r0 = 2
                            goto .done
                        else
                            t0 = r0
                            t0 >>= 6 // mod
                            t1 = r0
                            t1 &= 7  // rm
                            if t0 == 3 then
                                r0 = 2
                                goto .done
                            elseif t1 ~= 4 then
                                r0 = 2
                                goto .done
                            else
                                mem64[stack + frame.f_mod] = t0
                                s_reg = r0
                                s_reg >>= 3
                                s_reg &= 7
                                t0 = mem64[s_ctx + XDC_PFX]
                                t0 >>= 8
                                t0 &= 4
                                if t0 ~= 0 then
                                    s_reg |= 8
                                end
                                a0 = s_dc
                                invoke x86_dis.dec_u8
                                if r1 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    mem64[stack + frame.f_sib] = r0
                                    t0 = mem64[stack + frame.f_mod]
                                    t1 = r0
                                    t1 &= 7 // base_low
                                    a2 = 0 // has_disp
                                    a3 = 0 // disp_val
                                    a1 = 1 // ok
                                    if t0 == 0 then
                                        if t1 == 5 then
                                            a0 = s_dc
                                            invoke x86_dis.dec_u32
                                            if r1 == 0 then
                                                a1 = 0
                                                a2 = 0
                                                a3 = 0
                                            else
                                                a3 = sext32(r0)
                                                a2 = 1
                                                a1 = 1
                                            end
                                        end
                                    elseif t0 == 1 then
                                        a0 = s_dc
                                        invoke x86_dis.dec_u8
                                        if r1 == 0 then
                                            a1 = 0
                                            a2 = 0
                                            a3 = 0
                                        else
                                            a3 = sext8(r0)
                                            a2 = 1
                                            a1 = 1
                                        end
                                    else
                                        a0 = s_dc
                                        invoke x86_dis.dec_u32
                                        if r1 == 0 then
                                            a1 = 0
                                            a2 = 0
                                            a3 = 0
                                        else
                                            a3 = sext32(r0)
                                            a2 = 1
                                            a1 = 1
                                        end
                                    end
                                    if a1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        mem64[stack + frame.f_hd] = a2
                                        mem64[stack + frame.f_dv] = a3
                                        t0 = mem64[s_ctx + XDC_PFX]
                                        t0 >>= 37
                                        t0 &= 1 // W
                                        a1 = mem64[s_ctx + XDC_OP]
                                        a1 -= 0x90
                                        a1 <<= 1
                                        a1 += t0
                                        a1 <<= 4
                                        addr.near @a2, gather_tbl
                                        a0 = mem64[a2 + a1]
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        // dst_is_ymm, idx_is_ymm
                                        t0 = mem64[s_ctx + XDC_PFX]
                                        t0 >>= 37
                                        t0 &= 1 // W
                                        t1 = mem64[s_ctx + XDC_OP]
                                        t1 &= 1
                                        a1 = mem64[s_ctx + XDC_IS_YMM]
                                        a2 = a1 // dst_is_ymm
                                        if t1 ~= 0 then
                                            if t0 == 0 then
                                                a2 = 0
                                            end
                                        end
                                        a3 = a1 // idx_is_ymm
                                        if t1 == 0 then
                                            if t0 ~= 0 then
                                                a3 = 0
                                            end
                                        end
                                        mem64[stack + frame.f_dy] = a2
                                        mem64[stack + frame.f_iy] = a3
                                        a0 = a2
                                        a1 = s_reg
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = '['
                                        invoke sys.out_push_byte
                                        // Optional base GP reg
                                        t0 = mem64[stack + frame.f_mod]
                                        t1 = mem64[stack + frame.f_sib]
                                        s_aux = t1
                                        s_aux &= 7
                                        a1 = 1
                                        if t0 == 0 then
                                            if s_aux == 5 then
                                                a1 = 0
                                            end
                                        end
                                        if a1 ~= 0 then
                                            t0 = mem64[s_ctx + XDC_PFX]
                                            t0 >>= 8
                                            t0 &= 1
                                            if t0 ~= 0 then
                                                s_aux |= 8
                                            end
                                            a0 = s_dc
                                            invoke x86_dis.dec_asize
                                            a0 := r0
                                            a0 >>= 3
                                            a1 = s_aux
                                            a2 = 1
                                            invoke x86_dis.gp_name
                                            a0 := r0
                                            invoke sys.out_cstr
                                            addr.near @a0, s_plus
                                            invoke sys.out_cstr
                                        end
                                        // Vector index reg
                                        t1 = mem64[stack + frame.f_sib]
                                        a1 = t1
                                        a1 >>= 3
                                        a1 &= 7
                                        t0 = mem64[s_ctx + XDC_PFX]
                                        t0 >>= 8
                                        t0 &= 2
                                        if t0 ~= 0 then
                                            a1 |= 8
                                        end
                                        a0 = mem64[stack + frame.f_iy]
                                        invoke out_vreg
                                        // Scale (*2, *4, *8) — portable bounded shift!
                                        t1 = mem64[stack + frame.f_sib]
                                        t1 >>= 6
                                        if t1 ~= 0 then
                                            s_aux = t1
                                            a0 = '*'
                                            invoke sys.out_push_byte
                                            if s_aux == 1 then
                                                a0 = 2
                                            elseif s_aux == 2 then
                                                a0 = 4
                                            else
                                                a0 = 8
                                            end
                                            invoke sys.out_dec
                                        end
                                        t0 = mem64[stack + frame.f_hd]
                                        t1 = mem64[stack + frame.f_dv]
                                        if t0 ~= 0 then
                                            if t1 ~= 0 then
                                                if t1 <s 0 then
                                                    addr.near @a0, s_minus
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.f_dv]
                                                    a0 = -a0
                                                    invoke sys.out_hex
                                                else
                                                    addr.near @a0, s_plus
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.f_dv]
                                                    invoke sys.out_hex
                                                end
                                            end
                                        end
                                        a0 = ']'
                                        invoke sys.out_push_byte
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.f_dy]
                                        a1 = mem64[s_ctx + XDC_VVVV]
                                        invoke out_vreg
                                        r0 = 1
                                        goto .done
                                    end
                                end
                            end
                        end
                    elseif a0 == 2 then
                        // vfmaddsub / vfmsubadd
                        a0 = s_dc
                        a1 = mem64[s_ctx + XDC_VSZ]
                        a2 = 2
                        a3 = 0
                        invoke x86_dis.decode_modrm_str
                        if r0 == 0 then
                            r0 = 2
                            goto .done
                        else
                            s_reg = a1
                            s_rm = a2
                            s_aux = mem64[s_ctx + XDC_OP]
                            t0 = s_aux
                            t0 &= 1
                            if t0 ~= 0 then
                                addr.near @a0, s_vfmsubadd
                            else
                                addr.near @a0, s_vfmaddsub
                            end
                            invoke sys.out_cstr
                            if s_aux <s 0xa0 then
                                addr.near @a0, s_132
                            elseif s_aux <s 0xb0 then
                                addr.near @a0, s_213
                            else
                                addr.near @a0, s_231
                            end
                            invoke sys.out_cstr
                            a0 = 'p'
                            invoke sys.out_push_byte
                            t0 = mem64[s_ctx + XDC_PFX]
                            t0 >>= 37
                            t0 &= 1
                            if t0 ~= 0 then
                                a0 = 'd'
                            else
                                a0 = 's'
                            end
                            invoke sys.out_push_byte
                            a0 = ' '
                            invoke sys.out_push_byte
                            a0 = mem64[s_ctx + XDC_IS_YMM]
                            a1 = s_reg
                            invoke out_vreg
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = mem64[s_ctx + XDC_IS_YMM]
                            a1 = mem64[s_ctx + XDC_VVVV]
                            invoke out_vreg
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = s_rm
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        end
                    elseif a0 == 3 then
                        // FMA3 standard: vfm{add,sub} / vfnm{add,sub}
                        s_aux = a3
                        t0 = s_aux
                        t0 &= 1 // is_sc
                        a1 = mem64[s_ctx + XDC_VSZ]
                        if t0 ~= 0 then
                            a1 = 16
                        end
                        a0 = s_dc
                        a2 = 2
                        a3 = 0
                        invoke x86_dis.decode_modrm_str
                        if r0 == 0 then
                            r0 = 2
                            goto .done
                        else
                            s_reg = a1
                            s_rm = a2
                            addr.near @a0, s_vf
                            invoke sys.out_cstr
                            t0 = s_aux
                            t0 &= 7
                            if t0 >=s 4 then
                                a0 = 'n'
                                invoke sys.out_push_byte
                            end
                            a0 = 'm'
                            invoke sys.out_push_byte
                            t0 = s_aux
                            t0 &= 2
                            if t0 ~= 0 then
                                addr.near @a0, s_sub
                            else
                                addr.near @a0, s_add
                            end
                            invoke sys.out_cstr
                            if s_aux <s 0xa0 then
                                addr.near @a0, s_132
                            elseif s_aux <s 0xb0 then
                                addr.near @a0, s_213
                            else
                                addr.near @a0, s_231
                            end
                            invoke sys.out_cstr
                            t0 = s_aux
                            t0 &= 1
                            if t0 ~= 0 then
                                a0 = 's'
                            else
                                a0 = 'p'
                            end
                            invoke sys.out_push_byte
                            t0 = mem64[s_ctx + XDC_PFX]
                            t0 >>= 37
                            t0 &= 1
                            if t0 ~= 0 then
                                a0 = 'd'
                            else
                                a0 = 's'
                            end
                            invoke sys.out_push_byte
                            a0 = ' '
                            invoke sys.out_push_byte
                            t0 = s_aux
                            t0 &= 1
                            s_aux = mem64[s_ctx + XDC_IS_YMM]
                            if t0 ~= 0 then
                                s_aux = 0
                            end
                            a0 = s_aux
                            a1 = s_reg
                            invoke out_vreg
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = s_aux
                            a1 = mem64[s_ctx + XDC_VVVV]
                            invoke out_vreg
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = s_rm
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        end
                    else
                        // Broadcasts (18/19/1a/5a/78/79/58/59)
                        s_aux = 0
                        a2 = 0 // bc_kind: 1=w0, 2=256, 3=m256
                        if a3 == 0x18 then
                            addr.near @s_aux, s_vbroadcastss
                            a2 = 1
                        elseif a3 == 0x19 then
                            addr.near @s_aux, s_vbroadcastsd
                            a2 = 2
                        elseif a3 == 0x1a then
                            addr.near @s_aux, s_vbroadcastf128
                            a2 = 3
                        elseif a3 == 0x5a then
                            addr.near @s_aux, s_vbroadcasti128
                            a2 = 3
                        elseif a3 == 0x78 then
                            addr.near @s_aux, s_vpbroadcastb
                            a2 = 1
                        elseif a3 == 0x79 then
                            addr.near @s_aux, s_vpbroadcastw
                            a2 = 1
                        elseif a3 == 0x58 then
                            addr.near @s_aux, s_vpbroadcastd
                            a2 = 1
                        elseif a3 == 0x59 then
                            addr.near @s_aux, s_vpbroadcastq
                            a2 = 1
                        end
                        if a2 ~= 0 then
                            a1 = 1 // ok
                            if a2 == 3 then
                                t0 = mem64[s_ctx + XDC_IS_YMM]
                                if t0 == 0 then
                                    a1 = 0
                                else
                                    t0 = mem64[s_dc + x86_dis.DC_POS]
                                    t1 = mem64[s_dc + x86_dis.DC_LEN]
                                    if t0 >=s t1 then
                                        a1 = 0
                                    else
                                        a0 = mem64[s_dc + x86_dis.DC_CODE]
                                        t0 = mem8[a0 + t0]
                                        t0 &= 0xc0
                                        if t0 == 0xc0 then
                                            a1 = 0
                                        end
                                    end
                                end
                            elseif a2 == 2 then
                                t0 = mem64[s_ctx + XDC_IS_YMM]
                                if t0 == 0 then
                                    a1 = 0
                                end
                            end
                            if a1 ~= 0 then
                                t0 = mem64[s_ctx + XDC_VVVV]
                                if t0 ~= 0 then
                                    a1 = 0
                                else
                                    t0 = mem64[s_ctx + XDC_PFX]
                                    t0 >>= 37
                                    t0 &= 1
                                    if t0 ~= 0 then
                                        a1 = 0
                                    end
                                end
                            end
                            if a1 == 0 then
                                r0 = 2
                                goto .done
                            else
                                a0 = s_dc
                                a1 = 16
                                a2 = 2
                                a3 = 0
                                invoke x86_dis.decode_modrm_str
                                if r0 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    s_reg = a1
                                    s_rm = a2
                                    a0 = s_aux
                                    invoke sys.out_cstr
                                    a0 = ' '
                                    invoke sys.out_push_byte
                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                    a1 = s_reg
                                    invoke out_vreg
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = s_rm
                                    invoke sys.out_cstr
                                    r0 = 1
                                    goto .done
                                end
                            end
                        else
                            // vpermd(36) / vpermps(16)
                            if a3 == 0x36 then
                                addr.near @s_aux, s_vpermd
                            elseif a3 == 0x16 then
                                addr.near @s_aux, s_vpermps
                            end
                            if s_aux ~= 0 then
                                t0 = mem64[s_ctx + XDC_IS_YMM]
                                t1 = mem64[s_ctx + XDC_PFX]
                                t1 >>= 37
                                t1 &= 1
                                if t0 == 0 then
                                    r0 = 2
                                    goto .done
                                elseif t1 ~= 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    a0 = s_dc
                                    a1 = 32
                                    a2 = 2
                                    a3 = 0
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_reg = a1
                                        s_rm = a2
                                        a0 = s_aux
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = 1
                                        a1 = s_reg
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = 1
                                        a1 = mem64[s_ctx + XDC_VVVV]
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        r0 = 1
                                        goto .done
                                    end
                                end
                            else
                                // vpermilps(0C) / vpermilpd(0D) reg form
                                if a3 == 0x0c then
                                    addr.near @s_aux, s_vpermilps
                                elseif a3 == 0x0d then
                                    addr.near @s_aux, s_vpermilpd
                                end
                                if s_aux ~= 0 then
                                    t1 = mem64[s_ctx + XDC_PFX]
                                    t1 >>= 37
                                    t1 &= 1
                                    if t1 ~= 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        a0 = s_dc
                                        a1 = mem64[s_ctx + XDC_VSZ]
                                        a2 = 2
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            a0 = s_aux
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            a0 = mem64[s_ctx + XDC_IS_YMM]
                                            a1 = s_reg
                                            invoke out_vreg
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = mem64[s_ctx + XDC_IS_YMM]
                                            a1 = mem64[s_ctx + XDC_VVVV]
                                            invoke out_vreg
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            r0 = 1
                                            goto .done
                                        end
                                    end
                                else
                                    // vmaskmovps(2C/2E), vmaskmovpd(2D/2F), vpmaskmovd/q(8C/8E)
                                    a2 = 0 // is_store
                                    if a3 == 0x2c then
                                        addr.near @s_aux, s_vmaskmovps
                                    elseif a3 == 0x2e then
                                        addr.near @s_aux, s_vmaskmovps
                                        a2 = 1
                                    elseif a3 == 0x2d then
                                        addr.near @s_aux, s_vmaskmovpd
                                    elseif a3 == 0x2f then
                                        addr.near @s_aux, s_vmaskmovpd
                                        a2 = 1
                                    elseif a3 == 0x8c then
                                        t0 = mem64[s_ctx + XDC_PFX]
                                        t0 >>= 37
                                        t0 &= 1
                                        if t0 ~= 0 then
                                            addr.near @s_aux, s_vpmaskmovq
                                        else
                                            addr.near @s_aux, s_vpmaskmovd
                                        end
                                    elseif a3 == 0x8e then
                                        t0 = mem64[s_ctx + XDC_PFX]
                                        t0 >>= 37
                                        t0 &= 1
                                        if t0 ~= 0 then
                                            addr.near @s_aux, s_vpmaskmovq
                                        else
                                            addr.near @s_aux, s_vpmaskmovd
                                        end
                                        a2 = 1
                                    end
                                    if s_aux ~= 0 then
                                        mem64[stack + frame.f_mod] = a2
                                        a1 = 1
                                        if a3 <s 0x80 then
                                            t0 = mem64[s_ctx + XDC_PFX]
                                            t0 >>= 37
                                            t0 &= 1
                                            if t0 ~= 0 then
                                                a1 = 0
                                            end
                                        end
                                        if a1 ~= 0 then
                                            t0 = mem64[s_dc + x86_dis.DC_POS]
                                            t1 = mem64[s_dc + x86_dis.DC_LEN]
                                            if t0 >=s t1 then
                                                a1 = 0
                                            else
                                                a0 = mem64[s_dc + x86_dis.DC_CODE]
                                                t0 = mem8[a0 + t0]
                                                t0 &= 0xc0
                                                if t0 == 0xc0 then
                                                    a1 = 0
                                                end
                                            end
                                        end
                                        if a1 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            a0 = s_dc
                                            a1 = mem64[s_ctx + XDC_VSZ]
                                            a2 = 2
                                            a3 = 0
                                            invoke x86_dis.decode_modrm_str
                                            if r0 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                s_reg = a1
                                                s_rm = a2
                                                a0 = s_aux
                                                invoke sys.out_cstr
                                                a0 = ' '
                                                invoke sys.out_push_byte
                                                t0 = mem64[stack + frame.f_mod]
                                                if t0 == 0 then
                                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                                    a1 = mem64[s_ctx + XDC_VVVV]
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = s_rm
                                                    invoke sys.out_cstr
                                                else
                                                    a0 = s_rm
                                                    invoke sys.out_cstr
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                                    a1 = mem64[s_ctx + XDC_VVVV]
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                end
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Disassembler Helper 3: VEX-only specials (map=3, pp=1) ----
// disasm_simd_vex_m3(ctx: XSimdDisCtx*) -> status (0=next, 1=ok, 2=fail)
disasm_simd_vex_m3:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_dc @ abi.s1, s_reg @ abi.s2, s_rm @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_imm: u64), align 16
            s_ctx = a0
            s_dc = mem64[s_ctx + XDC_DC]
            r0 = 0
            a1 = mem64[s_ctx + XDC_MAP]
            a2 = mem64[s_ctx + XDC_PP]
            a3 = mem64[s_ctx + XDC_OP]
            if a1 == 3 then
                if a2 == 1 then
                    s_aux = 0
                    // vpermilps(04) / vpermilpd(05) imm8
                    if a3 == 0x04 then
                        addr.near @s_aux, s_vpermilps
                    elseif a3 == 0x05 then
                        addr.near @s_aux, s_vpermilpd
                    end
                    if s_aux ~= 0 then
                        t0 = mem64[s_ctx + XDC_VVVV]
                        t1 = mem64[s_ctx + XDC_PFX]
                        t1 >>= 37
                        t1 &= 1
                        if t0 ~= 0 then
                            r0 = 2
                            goto .done
                        elseif t1 ~= 0 then
                            r0 = 2
                            goto .done
                        else
                            a0 = s_dc
                            a1 = mem64[s_ctx + XDC_VSZ]
                            a2 = 2
                            a3 = 1
                            invoke x86_dis.decode_modrm_str
                            if r0 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_reg = a1
                                s_rm = a2
                                a0 = s_dc
                                invoke x86_dis.dec_u8
                                if r1 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    mem64[stack + frame.f_imm] = r0
                                    a0 = s_aux
                                    invoke sys.out_cstr
                                    a0 = ' '
                                    invoke sys.out_push_byte
                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                    a1 = s_reg
                                    invoke out_vreg
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = s_rm
                                    invoke sys.out_cstr
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.f_imm]
                                    invoke sys.out_hex
                                    r0 = 1
                                    goto .done
                                end
                            end
                        end
                    elseif a3 == 0x1d then
                        // vcvtps2ph
                        t0 = mem64[s_ctx + XDC_VVVV]
                        t1 = mem64[s_ctx + XDC_PFX]
                        t1 >>= 37
                        t1 &= 1
                        if t0 ~= 0 then
                            r0 = 2
                            goto .done
                        elseif t1 ~= 0 then
                            r0 = 2
                            goto .done
                        else
                            a0 = s_dc
                            a1 = 16
                            a2 = 2
                            a3 = 1
                            invoke x86_dis.decode_modrm_str
                            if r0 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_reg = a1
                                s_rm = a2
                                a0 = s_dc
                                invoke x86_dis.dec_u8
                                if r1 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    mem64[stack + frame.f_imm] = r0
                                    addr.near @a0, s_vcvtps2ph
                                    invoke sys.out_cstr
                                    a0 = ' '
                                    invoke sys.out_push_byte
                                    a0 = s_rm
                                    invoke sys.out_cstr
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                    a1 = s_reg
                                    invoke out_vreg
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = mem64[stack + frame.f_imm]
                                    invoke sys.out_hex
                                    r0 = 1
                                    goto .done
                                end
                            end
                        end
                    else
                        // VEX 4-op variable blends: vblendvps(4A), vblendvpd(4B), vpblendvb(4C)
                        if a3 == 0x4a then
                            addr.near @s_aux, s_vblendvps
                        elseif a3 == 0x4b then
                            addr.near @s_aux, s_vblendvpd
                        elseif a3 == 0x4c then
                            addr.near @s_aux, s_vpblendvb
                        end
                        if s_aux ~= 0 then
                            t1 = mem64[s_ctx + XDC_PFX]
                            t1 >>= 37
                            t1 &= 1
                            if t1 ~= 0 then
                                r0 = 2
                                goto .done
                            else
                                a0 = s_dc
                                a1 = mem64[s_ctx + XDC_VSZ]
                                a2 = 2
                                a3 = 1
                                invoke x86_dis.decode_modrm_str
                                if r0 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    s_reg = a1
                                    s_rm = a2
                                    a0 = s_dc
                                    invoke x86_dis.dec_u8
                                    if r1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        r0 >>= 4
                                        r0 &= 15
                                        mem64[stack + frame.f_imm] = r0
                                        a0 = s_aux
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = mem64[s_ctx + XDC_IS_YMM]
                                        a1 = s_reg
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = mem64[s_ctx + XDC_IS_YMM]
                                        a1 = mem64[s_ctx + XDC_VVVV]
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = mem64[s_ctx + XDC_IS_YMM]
                                        a1 = mem64[stack + frame.f_imm]
                                        invoke out_vreg
                                        r0 = 1
                                        goto .done
                                    end
                                end
                            end
                        else
                            // L=1 only: vpermq(00), vpermpd(01), vperm2f128(06), vperm2i128(46), vinserti128(38), vinsertf128(18), vextractf128(19), vextracti128(39)
                            t0 = mem64[s_ctx + XDC_IS_YMM]
                            if t0 ~= 0 then
                                if a3 == 0x00 then
                                    addr.near @s_aux, s_vpermq
                                elseif a3 == 0x01 then
                                    addr.near @s_aux, s_vpermpd
                                end
                                if s_aux ~= 0 then
                                    t0 = mem64[s_ctx + XDC_VVVV]
                                    t1 = mem64[s_ctx + XDC_PFX]
                                    t1 >>= 37
                                    t1 &= 1
                                    if t0 ~= 0 then
                                        r0 = 2
                                        goto .done
                                    elseif t1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        a0 = s_dc
                                        a1 = 32
                                        a2 = 2
                                        a3 = 1
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            a0 = s_dc
                                            invoke x86_dis.dec_u8
                                            if r1 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                mem64[stack + frame.f_imm] = r0
                                                a0 = s_aux
                                                invoke sys.out_cstr
                                                a0 = ' '
                                                invoke sys.out_push_byte
                                                a0 = 1
                                                a1 = s_reg
                                                invoke out_vreg
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.f_imm]
                                                invoke sys.out_hex
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                else
                                    a1 = 0 // 1=vp2(32), 2=vinsert(16), 3=vextract(16)
                                    if a3 == 0x06 then
                                        addr.near @s_aux, s_vperm2f128
                                        a1 = 1
                                    elseif a3 == 0x46 then
                                        addr.near @s_aux, s_vperm2i128
                                        a1 = 1
                                    elseif a3 == 0x38 then
                                        addr.near @s_aux, s_vinserti128
                                        a1 = 2
                                    elseif a3 == 0x18 then
                                        addr.near @s_aux, s_vinsertf128
                                        a1 = 2
                                    elseif a3 == 0x19 then
                                        addr.near @s_aux, s_vextractf128
                                        a1 = 3
                                    elseif a3 == 0x39 then
                                        addr.near @s_aux, s_vextracti128
                                        a1 = 3
                                    end
                                    if a1 == 3 then
                                        t0 = mem64[s_ctx + XDC_VVVV]
                                        t1 = mem64[s_ctx + XDC_PFX]
                                        t1 >>= 37
                                        t1 &= 1
                                        if t0 ~= 0 then
                                            r0 = 2
                                            goto .done
                                        elseif t1 ~= 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            a0 = s_dc
                                            a1 = 16
                                            a2 = 2
                                            a3 = 1
                                            invoke x86_dis.decode_modrm_str
                                            if r0 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                s_reg = a1
                                                s_rm = a2
                                                a0 = s_dc
                                                invoke x86_dis.dec_u8
                                                if r1 == 0 then
                                                    r0 = 2
                                                    goto .done
                                                else
                                                    mem64[stack + frame.f_imm] = r0
                                                    a0 = s_aux
                                                    invoke sys.out_cstr
                                                    a0 = ' '
                                                    invoke sys.out_push_byte
                                                    a0 = s_rm
                                                    invoke sys.out_cstr
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = 1
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.f_imm]
                                                    invoke sys.out_hex
                                                    r0 = 1
                                                    goto .done
                                                end
                                            end
                                        end
                                    elseif a1 ~= 0 then
                                        t1 = mem64[s_ctx + XDC_PFX]
                                        t1 >>= 37
                                        t1 &= 1
                                        if t1 ~= 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            a0 = s_dc
                                            if a1 == 1 then
                                                a1 = 32
                                            else
                                                a1 = 16
                                            end
                                            a2 = 2
                                            a3 = 1
                                            invoke x86_dis.decode_modrm_str
                                            if r0 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                s_reg = a1
                                                s_rm = a2
                                                a0 = s_dc
                                                invoke x86_dis.dec_u8
                                                if r1 == 0 then
                                                    r0 = 2
                                                    goto .done
                                                else
                                                    mem64[stack + frame.f_imm] = r0
                                                    a0 = s_aux
                                                    invoke sys.out_cstr
                                                    a0 = ' '
                                                    invoke sys.out_push_byte
                                                    a0 = 1
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = 1
                                                    a1 = mem64[s_ctx + XDC_VVVV]
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = s_rm
                                                    invoke sys.out_cstr
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                    a0 = mem64[stack + frame.f_imm]
                                                    invoke sys.out_hex
                                                    r0 = 1
                                                    goto .done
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
            r0 = 0
        .done:
        end
        ret
    end
// ---- Disassembler Helper 4: Packed shifts (imm8/rm) + GP<->XMM conversions + F3/F2 movq ----
// disasm_simd_shifts_cvt(ctx: XSimdDisCtx*) -> status (0=next, 1=ok, 2=fail)
disasm_simd_shifts_cvt:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_dc @ abi.s1, s_reg @ abi.s2, s_rm @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_imm: u64), align 16
            s_ctx = a0
            s_dc = mem64[s_ctx + XDC_DC]
            r0 = 0
            a1 = mem64[s_ctx + XDC_MAP]
            if a1 == 1 then
                a2 = mem64[s_ctx + XDC_PP]
                a3 = mem64[s_ctx + XDC_OP]
                // 1. Packed shifts: pp==1 or (pp==0 && is_vex==0)
                t1 = 0
                if a2 == 1 then
                    t1 = 1
                elseif a2 == 0 then
                    t0 = mem64[s_ctx + XDC_IS_VEX]
                    if t0 == 0 then
                        t1 = 1
                    end
                end
                if t1 ~= 0 then
                    if a3 >=s 0x71 then
                        if a3 <=s 0x73 then
                            // Immediate packed shifts require mod == 3
                            t0 = mem64[s_dc + x86_dis.DC_POS]
                            t1 = mem64[s_dc + x86_dis.DC_LEN]
                            if t0 >=s t1 then
                                r0 = 2
                                goto .done
                            else
                                a0 = mem64[s_dc + x86_dis.DC_CODE]
                                t0 = mem8[a0 + t0]
                                t0 &= 0xc0
                                if t0 ~= 0xc0 then
                                    r0 = 2
                                    goto .done
                                else
                                    a0 = s_dc
                                    if a2 ~= 0 then
                                        a1 = mem64[s_ctx + XDC_VSZ]
                                        a2 = 2
                                    else
                                        a1 = 8
                                        a2 = 4
                                    end
                                    a3 = 1
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_reg = a1
                                        s_reg &= 7
                                        s_rm = a2
                                        a0 = s_dc
                                        invoke x86_dis.dec_u8
                                        if r1 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            mem64[stack + frame.f_imm] = r0
                                            s_aux = 0
                                            t0 = mem64[s_ctx + XDC_OP]
                                            if t0 == 0x71 then
                                                if s_reg == 2 then
                                                    addr.near @s_aux, s_psrlw
                                                elseif s_reg == 4 then
                                                    addr.near @s_aux, s_psraw
                                                elseif s_reg == 6 then
                                                    addr.near @s_aux, s_psllw
                                                end
                                            elseif t0 == 0x72 then
                                                if s_reg == 2 then
                                                    addr.near @s_aux, s_psrld
                                                elseif s_reg == 4 then
                                                    addr.near @s_aux, s_psrad
                                                elseif s_reg == 6 then
                                                    addr.near @s_aux, s_pslld
                                                end
                                            else
                                                if s_reg == 2 then
                                                    addr.near @s_aux, s_psrlq
                                                elseif s_reg == 6 then
                                                    addr.near @s_aux, s_psllq
                                                else
                                                    t1 = mem64[s_ctx + XDC_PP]
                                                    if t1 ~= 0 then
                                                        if s_reg == 3 then
                                                            addr.near @s_aux, s_psrldq
                                                        elseif s_reg == 7 then
                                                            addr.near @s_aux, s_pslldq
                                                        end
                                                    end
                                                end
                                            end
                                            if s_aux == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                                if t0 ~= 0 then
                                                    a0 = 'v'
                                                    invoke sys.out_push_byte
                                                end
                                                a0 = s_aux
                                                invoke sys.out_cstr
                                                a0 = ' '
                                                invoke sys.out_push_byte
                                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                                if t0 ~= 0 then
                                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                                    a1 = mem64[s_ctx + XDC_VVVV]
                                                    invoke out_vreg
                                                    addr.near @a0, s_cm
                                                    invoke sys.out_cstr
                                                end
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.f_imm]
                                                invoke sys.out_hex
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if r0 == 0 then
                        // Packed shifts by xmm/m count: D1/D2/D3/E1/E2/F1/F2/F3
                        a3 = mem64[s_ctx + XDC_OP]
                        s_aux = 0
                        if a3 == 0xd1 then
                            addr.near @s_aux, s_psrlw
                        elseif a3 == 0xd2 then
                            addr.near @s_aux, s_psrld
                        elseif a3 == 0xd3 then
                            addr.near @s_aux, s_psrlq
                        elseif a3 == 0xe1 then
                            addr.near @s_aux, s_psraw
                        elseif a3 == 0xe2 then
                            addr.near @s_aux, s_psrad
                        elseif a3 == 0xf1 then
                            addr.near @s_aux, s_psllw
                        elseif a3 == 0xf2 then
                            addr.near @s_aux, s_pslld
                        elseif a3 == 0xf3 then
                            addr.near @s_aux, s_psllq
                        end
                        if s_aux ~= 0 then
                            a0 = s_dc
                            t0 = mem64[s_ctx + XDC_PP]
                            if t0 ~= 0 then
                                a1 = 16
                                a2 = 2
                            else
                                a1 = 8
                                a2 = 4
                            end
                            a3 = 0
                            invoke x86_dis.decode_modrm_str
                            if r0 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_reg = a1
                                s_rm = a2
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 ~= 0 then
                                    a0 = 'v'
                                    invoke sys.out_push_byte
                                end
                                a0 = s_aux
                                invoke sys.out_cstr
                                a0 = ' '
                                invoke sys.out_push_byte
                                t0 = mem64[s_ctx + XDC_PP]
                                if t0 == 0 then
                                    a0 = s_reg
                                    invoke out_mm
                                else
                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                    a1 = s_reg
                                    invoke out_vreg
                                end
                                addr.near @a0, s_cm
                                invoke sys.out_cstr
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 ~= 0 then
                                    a0 = mem64[s_ctx + XDC_IS_YMM]
                                    a1 = mem64[s_ctx + XDC_VVVV]
                                    invoke out_vreg
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                end
                                a0 = s_rm
                                invoke sys.out_cstr
                                r0 = 1
                                goto .done
                            end
                        end
                    end
                elseif a2 >=s 2 then
                    // 2. GP <-> XMM conversions: map=1, pp=2|3, op=2A/2C/2D
                    if a3 == 0x2a then
                        t0 = mem64[s_ctx + XDC_IS_VEX]
                        t1 = mem64[s_ctx + XDC_PFX]
                        if t0 ~= 0 then
                            t1 >>= 37
                        else
                            t1 >>= 11
                        end
                        t1 &= 1
                        a1 = 4
                        if t1 ~= 0 then
                            a1 = 8
                        end
                        a0 = s_dc
                        a2 = 1
                        a3 = 0
                        invoke x86_dis.decode_modrm_str
                        if r0 == 0 then
                            r0 = 2
                            goto .done
                        else
                            s_reg = a1
                            s_rm = a2
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                a0 = 'v'
                                invoke sys.out_push_byte
                            end
                            t0 = mem64[s_ctx + XDC_PP]
                            if t0 == 3 then
                                addr.near @a0, s_cvtsi2sd
                            else
                                addr.near @a0, s_cvtsi2ss
                            end
                            invoke sys.out_cstr
                            a0 = ' '
                            invoke sys.out_push_byte
                            a0 = 0
                            a1 = s_reg
                            invoke out_vreg
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                a0 = 0
                                a1 = mem64[s_ctx + XDC_VVVV]
                                invoke out_vreg
                                addr.near @a0, s_cm
                                invoke sys.out_cstr
                            end
                            a0 = s_rm
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        end
                        a0 = 0
                    elseif a3 == 0x2c then
                        a0 = 1 // cvt2si
                    elseif a3 == 0x2d then
                        a0 = 1 // cvt2si
                    else
                        a0 = 0
                    end
                    if a0 == 1 then
                        t0 = mem64[s_ctx + XDC_IS_VEX]
                        a1 = 1 // ok
                        t1 = mem64[s_ctx + XDC_PFX]
                        if t0 ~= 0 then
                            a2 = mem64[s_ctx + XDC_VVVV]
                            if a2 ~= 0 then
                                a1 = 0
                            end
                            t1 >>= 37
                        else
                            t1 >>= 11
                        end
                        if a1 == 0 then
                            r0 = 2
                            goto .done
                        else
                            t1 &= 1
                            s_aux = 4
                            if t1 ~= 0 then
                                s_aux = 8
                            end
                            a0 = s_dc
                            a1 = 16
                            a2 = 2
                            a3 = 0
                            invoke x86_dis.decode_modrm_str
                            if r0 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_reg = a1
                                s_rm = a2
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 ~= 0 then
                                    a0 = 'v'
                                    invoke sys.out_push_byte
                                end
                                t0 = mem64[s_ctx + XDC_OP]
                                t1 = mem64[s_ctx + XDC_PP]
                                if t0 == 0x2c then
                                    if t1 == 3 then
                                        addr.near @a0, s_cvttsd2si
                                    else
                                        addr.near @a0, s_cvttss2si
                                    end
                                else
                                    if t1 == 3 then
                                        addr.near @a0, s_cvtsd2si
                                    else
                                        addr.near @a0, s_cvtss2si
                                    end
                                end
                                invoke sys.out_cstr
                                a0 = ' '
                                invoke sys.out_push_byte
                                a0 = s_aux
                                a1 = s_reg
                                a2 = 1
                                invoke x86_dis.gp_name
                                a0 := r0
                                invoke sys.out_cstr
                                addr.near @a0, s_cm
                                invoke sys.out_cstr
                                a0 = s_rm
                                invoke sys.out_cstr
                                r0 = 1
                                goto .done
                            end
                        end
                    elseif r0 == 0 then
                        // F3 0F 7E: [v]movq xmm, xmm/m64; F3/F2 0F D6: movq2dq / movdq2q
                        a2 = mem64[s_ctx + XDC_PP]
                        a3 = mem64[s_ctx + XDC_OP]
                        if a3 == 0xd6 then
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 == 0 then
                                t0 = mem64[s_dc + x86_dis.DC_POS]
                                t1 = mem64[s_dc + x86_dis.DC_LEN]
                                if t0 >=s t1 then
                                    r0 = 2
                                    goto .done
                                else
                                    a0 = mem64[s_dc + x86_dis.DC_CODE]
                                    t0 = mem8[a0 + t0]
                                    t0 &= 0xc0
                                    if t0 ~= 0xc0 then
                                        r0 = 2
                                        goto .done
                                    elseif a2 == 2 then
                                        // F3 0F D6: movq2dq xmm, mm
                                        a0 = s_dc
                                        a1 = 8
                                        a2 = 4
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            addr.near @a0, s_movq2dq
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            a0 = 0
                                            a1 = s_reg
                                            invoke out_vreg
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            r0 = 1
                                            goto .done
                                        end
                                    elseif a2 == 3 then
                                        // F2 0F D6: movdq2q mm, xmm
                                        a0 = s_dc
                                        a1 = 16
                                        a2 = 2
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            addr.near @a0, s_movdq2q
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            a0 = s_reg
                                            invoke out_mm
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            r0 = 1
                                            goto .done
                                        end
                                    end
                                end
                            end
                        elseif a2 == 2 then
                            if a3 == 0x7e then
                                a1 = 1
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 ~= 0 then
                                    t0 = mem64[s_ctx + XDC_VVVV]
                                    t1 = mem64[s_ctx + XDC_IS_YMM]
                                    if t0 ~= 0 then
                                        a1 = 0
                                    elseif t1 ~= 0 then
                                        a1 = 0
                                    end
                                end
                                if a1 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    a0 = s_dc
                                    a1 = 8
                                    a2 = 2
                                    a3 = 0
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_reg = a1
                                        s_rm = a2
                                        t0 = mem64[s_ctx + XDC_IS_VEX]
                                        if t0 ~= 0 then
                                            a0 = 'v'
                                            invoke sys.out_push_byte
                                        end
                                        addr.near @a0, s_movq
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = 0
                                        a1 = s_reg
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        r0 = 1
                                        goto .done
                                    end
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Disassembler Helper 5: MMX conv, pmovmskb/movmsk*, movd/movq, pextr*, pinsr* ----
// disasm_simd_msk_pextr(ctx: XSimdDisCtx*) -> status (0=next, 1=ok, 2=fail)
disasm_simd_msk_pextr:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_dc @ abi.s1, s_reg @ abi.s2, s_rm @ abi.s3, s_aux @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_imm: u64), align 16
            s_ctx = a0
            s_dc = mem64[s_ctx + XDC_DC]
            r0 = 0
            a1 = mem64[s_ctx + XDC_MAP]
            a2 = mem64[s_ctx + XDC_PP]
            a3 = mem64[s_ctx + XDC_OP]
            s_aux = 0 // used as flag for shared pinsr path (1 = do pinsr)

            if a1 == 1 then
                if a2 <=s 1 then
                    // Legacy MMX/SSE conversions: 0F/66 2A/2C/2D
                    t0 = mem64[s_ctx + XDC_IS_VEX]
                    if t0 == 0 then
                        if a3 == 0x2a then
                            a0 = s_dc
                            a1 = 8
                            a2 = 4
                            a3 = 0
                            invoke x86_dis.decode_modrm_str
                            if r0 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_reg = a1
                                s_rm = a2
                                t0 = mem64[s_ctx + XDC_PP]
                                if t0 == 1 then
                                    addr.near @a0, s_cvtpi2pd
                                else
                                    addr.near @a0, s_cvtpi2ps
                                end
                                invoke sys.out_cstr
                                a0 = ' '
                                invoke sys.out_push_byte
                                a0 = 0
                                a1 = s_reg
                                invoke out_vreg
                                addr.near @a0, s_cm
                                invoke sys.out_cstr
                                a0 = s_rm
                                invoke sys.out_cstr
                                r0 = 1
                                goto .done
                            end
                        elseif a3 == 0x2c then
                            r0 = 3 // cvt2pi
                        elseif a3 == 0x2d then
                            r0 = 3 // cvt2pi
                        end
                    end
                    if r0 == 3 then
                        a0 = s_dc
                        a2 = mem64[s_ctx + XDC_PP]
                        a1 = 8
                        if a2 == 1 then
                            a1 = 16
                        end
                        a2 = 2
                        a3 = 0
                        invoke x86_dis.decode_modrm_str
                        if r0 == 0 then
                            r0 = 2
                            goto .done
                        else
                            s_reg = a1
                            s_rm = a2
                            t0 = mem64[s_ctx + XDC_OP]
                            t1 = mem64[s_ctx + XDC_PP]
                            if t0 == 0x2c then
                                if t1 == 1 then
                                    addr.near @a0, s_cvttpd2pi
                                else
                                    addr.near @a0, s_cvttps2pi
                                end
                            else
                                if t1 == 1 then
                                    addr.near @a0, s_cvtpd2pi
                                else
                                    addr.near @a0, s_cvtps2pi
                                end
                            end
                            invoke sys.out_cstr
                            a0 = ' '
                            invoke sys.out_push_byte
                            a0 = s_reg
                            invoke out_mm
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = s_rm
                            invoke sys.out_cstr
                            r0 = 1
                            goto .done
                        end
                    elseif r0 == 0 then
                        // pmovmskb (D7) / movmskps/pd (50)
                        a2 = mem64[s_ctx + XDC_PP]
                        a3 = mem64[s_ctx + XDC_OP]
                        a0 = 0
                        if a3 == 0xd7 then
                            if a2 == 1 then
                                addr.near @a0, s_pmovmskb
                            else
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 == 0 then
                                    addr.near @a0, s_pmovmskb
                                end
                            end
                        elseif a3 == 0x50 then
                            if a2 == 1 then
                                addr.near @a0, s_movmskpd
                            else
                                addr.near @a0, s_movmskps
                            end
                        end
                        if a0 ~= 0 then
                            s_aux = a0
                            a1 = 1
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                t0 = mem64[s_ctx + XDC_VVVV]
                                if t0 ~= 0 then
                                    a1 = 0
                                end
                            end
                            if a1 ~= 0 then
                                t0 = mem64[s_dc + x86_dis.DC_POS]
                                t1 = mem64[s_dc + x86_dis.DC_LEN]
                                if t0 >=s t1 then
                                    a1 = 0
                                else
                                    a0 = mem64[s_dc + x86_dis.DC_CODE]
                                    t0 = mem8[a0 + t0]
                                    t0 &= 0xc0
                                    if t0 ~= 0xc0 then
                                        a1 = 0
                                    end
                                end
                            end
                            if a1 == 0 then
                                r0 = 2
                                goto .done
                            else
                                a0 = s_dc
                                a1 = mem64[s_ctx + XDC_VSZ]
                                a2 = 2
                                t0 = mem64[s_ctx + XDC_PP]
                                if t0 == 0 then
                                    if a3 == 0xd7 then
                                        a1 = 8
                                        a2 = 4
                                    end
                                end
                                a3 = 0
                                invoke x86_dis.decode_modrm_str
                                if r0 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    s_reg = a1
                                    s_rm = a2
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 ~= 0 then
                                        a0 = 'v'
                                        invoke sys.out_push_byte
                                    end
                                    a0 = s_aux
                                    invoke sys.out_cstr
                                    a0 = ' '
                                    invoke sys.out_push_byte
                                    a0 = 4
                                    a1 = s_reg
                                    a2 = 1
                                    invoke x86_dis.gp_name
                                    a0 := r0
                                    invoke sys.out_cstr
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    a0 = s_rm
                                    invoke sys.out_cstr
                                    r0 = 1
                                    goto .done
                                end
                            end
                            s_aux = 0
                        else
                            // movd/movq/pextrw(C5)/pinsrw(C4)/MMX 6F/7F
                            a0 = 0
                            if a2 == 1 then
                                a0 = 1
                            else
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 == 0 then
                                    a0 = 1
                                end
                            end
                            if a0 ~= 0 then
                                if a2 == 0 then
                                    if a3 == 0x6f then
                                        r0 = 4
                                    elseif a3 == 0x7f then
                                        r0 = 4
                                    end
                                end
                                if r0 == 4 then
                                    a0 = s_dc
                                    a1 = 8
                                    a2 = 4
                                    a3 = 0
                                    invoke x86_dis.decode_modrm_str
                                    if r0 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        s_reg = a1
                                        s_rm = a2
                                        addr.near @a0, s_movq
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        t0 = mem64[s_ctx + XDC_OP]
                                        if t0 == 0x6f then
                                            a0 = s_reg
                                            invoke out_mm
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                        else
                                            a0 = s_rm
                                            invoke sys.out_cstr
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                            a0 = s_reg
                                            invoke out_mm
                                        end
                                        r0 = 1
                                        goto .done
                                    end
                                elseif a3 == 0x6e then
                                    r0 = 5
                                elseif a3 == 0x7e then
                                    r0 = 5
                                elseif a3 == 0xd6 then
                                    if a2 == 1 then
                                        a1 = 1
                                        t0 = mem64[s_ctx + XDC_IS_VEX]
                                        if t0 ~= 0 then
                                            t0 = mem64[s_ctx + XDC_VVVV]
                                            t1 = mem64[s_ctx + XDC_IS_YMM]
                                            if t0 ~= 0 then
                                                a1 = 0
                                            elseif t1 ~= 0 then
                                                a1 = 0
                                            end
                                        end
                                        if a1 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            a0 = s_dc
                                            a1 = 8
                                            a2 = 2
                                            a3 = 0
                                            invoke x86_dis.decode_modrm_str
                                            if r0 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                s_reg = a1
                                                s_rm = a2
                                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                                if t0 ~= 0 then
                                                    a0 = 'v'
                                                    invoke sys.out_push_byte
                                                end
                                                addr.near @a0, s_movq
                                                invoke sys.out_cstr
                                                a0 = ' '
                                                invoke sys.out_push_byte
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = 0
                                                a1 = s_reg
                                                invoke out_vreg
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                elseif a3 == 0xc5 then
                                    // [v]pextrw r32, xmm/mm, imm8 (mod == 3)
                                    a1 = 1
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 ~= 0 then
                                        t0 = mem64[s_ctx + XDC_VVVV]
                                        t1 = mem64[s_ctx + XDC_IS_YMM]
                                        if t0 ~= 0 then
                                            a1 = 0
                                        elseif t1 ~= 0 then
                                            a1 = 0
                                        end
                                    end
                                    if a1 ~= 0 then
                                        t0 = mem64[s_dc + x86_dis.DC_POS]
                                        t1 = mem64[s_dc + x86_dis.DC_LEN]
                                        if t0 >=s t1 then
                                            a1 = 0
                                        else
                                            a0 = mem64[s_dc + x86_dis.DC_CODE]
                                            t0 = mem8[a0 + t0]
                                            t0 &= 0xc0
                                            if t0 ~= 0xc0 then
                                                a1 = 0
                                            end
                                        end
                                    end
                                    if a1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        a0 = s_dc
                                        if a2 ~= 0 then
                                            a1 = 16
                                            a2 = 2
                                        else
                                            a1 = 8
                                            a2 = 4
                                        end
                                        a3 = 1
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            a0 = s_dc
                                            invoke x86_dis.dec_u8
                                            if r1 == 0 then
                                                r0 = 2
                                                goto .done
                                            else
                                                mem64[stack + frame.f_imm] = r0
                                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                                if t0 ~= 0 then
                                                    a0 = 'v'
                                                    invoke sys.out_push_byte
                                                end
                                                addr.near @a0, s_pextrw
                                                invoke sys.out_cstr
                                                a0 = ' '
                                                invoke sys.out_push_byte
                                                a0 = 4
                                                a1 = s_reg
                                                a2 = 1
                                                invoke x86_dis.gp_name
                                                a0 := r0
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = mem64[stack + frame.f_imm]
                                                invoke sys.out_hex
                                                r0 = 1
                                                goto .done
                                            end
                                        end
                                    end
                                elseif a3 == 0xc4 then
                                    s_aux = 1 // shared pinsr path
                                end

                                if r0 == 5 then
                                    // 6E / 7E: [v]movd / [v]movq
                                    a1 = 1
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    t1 = mem64[s_ctx + XDC_PFX]
                                    if t0 ~= 0 then
                                        a2 = mem64[s_ctx + XDC_VVVV]
                                        a3 = mem64[s_ctx + XDC_IS_YMM]
                                        if a2 ~= 0 then
                                            a1 = 0
                                        elseif a3 ~= 0 then
                                            a1 = 0
                                        end
                                        t1 >>= 37
                                    else
                                        t1 >>= 11
                                    end
                                    if a1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        t1 &= 1
                                        s_aux = 4
                                        if t1 ~= 0 then
                                            s_aux = 8
                                        end
                                        a0 = s_dc
                                        a1 = s_aux
                                        a2 = 0
                                        a3 = 0
                                        invoke x86_dis.decode_modrm_str
                                        if r0 == 0 then
                                            r0 = 2
                                            goto .done
                                        else
                                            s_reg = a1
                                            s_rm = a2
                                            t0 = mem64[s_ctx + XDC_IS_VEX]
                                            if t0 ~= 0 then
                                                a0 = 'v'
                                                invoke sys.out_push_byte
                                            end
                                            if s_aux == 8 then
                                                addr.near @a0, s_movq
                                            else
                                                addr.near @a0, s_movd
                                            end
                                            invoke sys.out_cstr
                                            a0 = ' '
                                            invoke sys.out_push_byte
                                            t0 = mem64[s_ctx + XDC_OP]
                                            t1 = mem64[s_ctx + XDC_PP]
                                            if t0 == 0x6e then
                                                if t1 == 0 then
                                                    a0 = s_reg
                                                    invoke out_mm
                                                else
                                                    a0 = 0
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                end
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                            else
                                                a0 = s_rm
                                                invoke sys.out_cstr
                                                addr.near @a0, s_cm
                                                invoke sys.out_cstr
                                                if t1 == 0 then
                                                    a0 = s_reg
                                                    invoke out_mm
                                                else
                                                    a0 = 0
                                                    a1 = s_reg
                                                    invoke out_vreg
                                                end
                                            end
                                            r0 = 1
                                            goto .done
                                        end
                                        s_aux = 0
                                    end
                                end
                            end
                        end
                    end
                end
            elseif a1 == 3 then
                if a2 == 1 then
                    // pextrb/w/d/q & extractps (14..17)
                    if a3 >=s 0x14 then
                        if a3 <=s 0x17 then
                            a1 = 1
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                t0 = mem64[s_ctx + XDC_VVVV]
                                t1 = mem64[s_ctx + XDC_IS_YMM]
                                if t0 ~= 0 then
                                    a1 = 0
                                elseif t1 ~= 0 then
                                    a1 = 0
                                end
                            end
                            if a1 == 0 then
                                r0 = 2
                                goto .done
                            else
                                s_aux = 0 // W
                                if a3 == 0x16 then
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    t1 = mem64[s_ctx + XDC_PFX]
                                    if t0 ~= 0 then
                                        t1 >>= 37
                                    else
                                        t1 >>= 11
                                    end
                                    t1 &= 1
                                    s_aux = t1
                                end
                                a0 = s_dc
                                a1 = 4
                                if s_aux ~= 0 then
                                    a1 = 8
                                end
                                a2 = 0
                                a3 = 1
                                invoke x86_dis.decode_modrm_str
                                if r0 == 0 then
                                    r0 = 2
                                    goto .done
                                else
                                    s_reg = a1
                                    s_rm = a2
                                    a0 = s_dc
                                    invoke x86_dis.dec_u8
                                    if r1 == 0 then
                                        r0 = 2
                                        goto .done
                                    else
                                        mem64[stack + frame.f_imm] = r0
                                        t0 = mem64[s_ctx + XDC_IS_VEX]
                                        if t0 ~= 0 then
                                            a0 = 'v'
                                            invoke sys.out_push_byte
                                        end
                                        t0 = mem64[s_ctx + XDC_OP]
                                        if t0 == 0x14 then
                                            addr.near @a0, s_pextrb
                                        elseif t0 == 0x15 then
                                            addr.near @a0, s_pextrw
                                        elseif t0 == 0x17 then
                                            addr.near @a0, s_extractps
                                        elseif s_aux ~= 0 then
                                            addr.near @a0, s_pextrq
                                        else
                                            addr.near @a0, s_pextrd
                                        end
                                        invoke sys.out_cstr
                                        a0 = ' '
                                        invoke sys.out_push_byte
                                        a0 = s_rm
                                        invoke sys.out_cstr
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = 0
                                        a1 = s_reg
                                        invoke out_vreg
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.f_imm]
                                        invoke sys.out_hex
                                        r0 = 1
                                        goto .done
                                    end
                                end
                                s_aux = 0
                            end
                        end
                    end
                    if r0 == 0 then
                        a3 = mem64[s_ctx + XDC_OP]
                        if a3 == 0x20 then
                            s_aux = 1
                        elseif a3 == 0x22 then
                            s_aux = 1
                        end
                    end
                end
            end

            // Shared pinsrb/w/d/q path (s_aux == 1)
            if s_aux == 1 then
                a1 = 1
                t0 = mem64[s_ctx + XDC_IS_VEX]
                if t0 ~= 0 then
                    t1 = mem64[s_ctx + XDC_IS_YMM]
                    if t1 ~= 0 then
                        a1 = 0
                    end
                end
                if a1 == 0 then
                    r0 = 2
                    goto .done
                else
                    s_aux = 0 // W
                    a3 = mem64[s_ctx + XDC_OP]
                    if a3 == 0x22 then
                        t0 = mem64[s_ctx + XDC_IS_VEX]
                        t1 = mem64[s_ctx + XDC_PFX]
                        if t0 ~= 0 then
                            t1 >>= 37
                        else
                            t1 >>= 11
                        end
                        t1 &= 1
                        s_aux = t1
                    end
                    a0 = s_dc
                    a1 = 4
                    if s_aux ~= 0 then
                        a1 = 8
                    end
                    a2 = 0
                    a3 = 1
                    invoke x86_dis.decode_modrm_str
                    if r0 == 0 then
                        r0 = 2
                        goto .done
                    else
                        s_reg = a1
                        s_rm = a2
                        a0 = s_dc
                        invoke x86_dis.dec_u8
                        if r1 == 0 then
                            r0 = 2
                            goto .done
                        else
                            mem64[stack + frame.f_imm] = r0
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                a0 = 'v'
                                invoke sys.out_push_byte
                            end
                            t0 = mem64[s_ctx + XDC_OP]
                            if t0 == 0xc4 then
                                addr.near @a0, s_pinsrw
                            elseif t0 == 0x20 then
                                addr.near @a0, s_pinsrb
                            elseif s_aux ~= 0 then
                                addr.near @a0, s_pinsrq
                            else
                                addr.near @a0, s_pinsrd
                            end
                            invoke sys.out_cstr
                            a0 = ' '
                            invoke sys.out_push_byte
                            t0 = mem64[s_ctx + XDC_PP]
                            if t0 == 0 then
                                a0 = s_reg
                                invoke out_mm
                            else
                                a0 = 0
                                a1 = s_reg
                                invoke out_vreg
                            end
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            t0 = mem64[s_ctx + XDC_IS_VEX]
                            if t0 ~= 0 then
                                a0 = 0
                                a1 = mem64[s_ctx + XDC_VVVV]
                                invoke out_vreg
                                addr.near @a0, s_cm
                                invoke sys.out_cstr
                            end
                            a0 = s_rm
                            invoke sys.out_cstr
                            addr.near @a0, s_cm
                            invoke sys.out_cstr
                            a0 = mem64[stack + frame.f_imm]
                            invoke sys.out_hex
                            r0 = 1
                            goto .done
                        end
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Disassembler Helper 6: General SSE / VEX / MMX table scan ----
// disasm_simd_tbl(ctx: XSimdDisCtx*) -> ok (1/0)
disasm_simd_tbl:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4, a5 @ abi.arg5
        let r0 @ abi.ret0, r1 @ abi.ret1
        let t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0, s_nm @ abi.s1, s_pk @ abi.s2, s_st @ abi.s3, s_mreg @ abi.s4
        frame save abi.lr, abi.s0, abi.s1, abi.s2, abi.s3, abi.s4, locals(f_reg: u64, f_rm: u64, f_imm: u64), align 16
            s_ctx = a0
            addr.near @a0, simd_tbl
            a1 = mem64[s_ctx + XDC_MAP]
            a2 = mem64[s_ctx + XDC_PP]
            a3 = mem64[s_ctx + XDC_OP]
            a4 = mem64[s_ctx + XDC_IS_VEX]
            s_nm = 0
            s_pk = 0
            s_st = 0
            a5 = 0 // 0=searching, 1=found, -1=eof
            while a5 == 0 do
                t0 = mem64[a0]
                if t0 == 0 then
                    a5 = -1
                else
                    s_pk = mem64[a0 + 8]
                    t1 = s_pk
                    t1 >>= 16
                    t1 &= 7
                    if t1 == a1 then
                        // Check pp (or legacy MMX pp==0 && SF_MMX)
                        t1 = s_pk
                        t1 >>= 20
                        t1 &= 3
                        s_mreg = 0
                        if t1 == a2 then
                            s_mreg = 1
                        elseif a4 == 0 then
                            if a2 == 0 then
                                t1 = s_pk
                                t1 >>= 38
                                t1 &= 1
                                if t1 ~= 0 then
                                    s_mreg = 1
                                end
                            end
                        end
                        if s_mreg ~= 0 then
                            // VEXONLY / NOVEX / MMXONLY filters
                            if a4 == 0 then
                                t1 = s_pk
                                t1 >>= 36
                                t1 &= 1
                                if t1 ~= 0 then
                                    s_mreg = 0
                                end
                            else
                                t1 = s_pk
                                t1 >>= 30
                                t1 &= 1
                                if t1 ~= 0 then
                                    s_mreg = 0
                                else
                                    t1 = s_pk
                                    t1 >>= 39
                                    t1 &= 1
                                    if t1 ~= 0 then
                                        s_mreg = 0
                                    end
                                end
                            end
                        end
                        if s_mreg ~= 0 then
                            // Disambiguate W=0 vs W=1 for AVX2 var shifts (m=2,pp=1,op=45..47) & vpblendd (m=3,pp=1,op=02)
                            if a4 ~= 0 then
                                if a2 == 1 then
                                    s_st = 0
                                    if a1 == 2 then
                                        if a3 >=s 0x45 then
                                            if a3 <=s 0x47 then
                                                s_st = 1
                                            end
                                        end
                                    elseif a1 == 3 then
                                        if a3 == 0x02 then
                                            s_st = 1
                                        end
                                    end
                                    if s_st ~= 0 then
                                        t1 = mem64[s_ctx + XDC_PFX]
                                        t1 >>= 37
                                        t1 &= 1
                                        s_st = s_pk
                                        s_st >>= 27
                                        s_st &= 1
                                        if t1 ~= s_st then
                                            s_mreg = 0
                                        end
                                    end
                                end
                            end
                        end
                        if s_mreg ~= 0 then
                            // Skip movhlps / movlhps duplicates
                            addr.near @t1, s_movhlps
                            if t0 == t1 then
                                s_mreg = 0
                            else
                                addr.near @t1, s_movlhps
                                if t0 == t1 then
                                    s_mreg = 0
                                end
                            end
                        end
                        if s_mreg ~= 0 then
                            // Match load op or store_op
                            t1 = s_pk
                            t1 >>= 37
                            t1 &= 1 // SF_STONLY
                            if t1 == 0 then
                                t1 = s_pk
                                t1 &= 255
                                if t1 == a3 then
                                    s_nm = t0
                                    s_st = 0
                                    a5 = 1
                                end
                            end
                            if a5 == 0 then
                                t1 = s_pk
                                t1 >>= 8
                                t1 &= 255
                                if t1 ~= 0 then
                                    if t1 == a3 then
                                        s_nm = t0
                                        s_st = 1
                                        a5 = 1
                                    end
                                end
                            end
                        end
                    end
                    if a5 == 0 then
                        a0 += 16
                    end
                end
            end

            r0 = 0
            if a5 == 1 then
                // Peek mod_is_reg
                a0 = mem64[s_ctx + XDC_DC]
                t0 = mem64[a0 + x86_dis.DC_POS]
                t1 = mem64[a0 + x86_dis.DC_LEN]
                if t0 <s t1 then
                    a5 = 1 // valid
                    a1 = mem64[a0 + x86_dis.DC_CODE]
                    t0 = mem8[a1 + t0]
                    t0 >>= 6
                    s_mreg = 0
                    if t0 == 3 then
                        s_mreg = 1
                    end
                    // Enforce mod==3 / mod!=3 constraints
                    if s_mreg ~= 0 then
                        t0 = s_pk
                        t0 >>= 37
                        t0 &= 1 // SF_STONLY
                        if t0 ~= 0 then
                            a5 = 0
                        elseif s_st ~= 0 then
                            a3 = mem64[s_ctx + XDC_OP]
                            if a3 == 0x13 then
                                a5 = 0
                            elseif a3 == 0x17 then
                                a5 = 0
                            end
                        else
                            t0 = s_pk
                            t0 >>= 31
                            t0 &= 1 // SF_MEMONLY
                            if t0 ~= 0 then
                                // Allow movlps/movhps (map=1, pp=0, op=12/16) with mod==3 -> movhlps/movlhps
                                a1 = mem64[s_ctx + XDC_MAP]
                                a2 = mem64[s_ctx + XDC_PP]
                                a3 = mem64[s_ctx + XDC_OP]
                                if a1 ~= 1 then
                                    a5 = 0
                                elseif a2 ~= 0 then
                                    a5 = 0
                                elseif a3 ~= 0x12 then
                                    if a3 ~= 0x16 then
                                        a5 = 0
                                    end
                                end
                            end
                        end
                    else
                        t0 = s_pk
                        t0 >>= 32
                        t0 &= 1 // SF_REGONLY
                        if t0 ~= 0 then
                            a5 = 0
                        end
                    end

                    // VEX constraints
                    if a5 ~= 0 then
                        t0 = mem64[s_ctx + XDC_IS_VEX]
                        if t0 ~= 0 then
                            t1 = s_pk
                            t1 >>= 25
                            t1 &= 1 // SF_2OP
                            if t1 ~= 0 then
                                t0 = mem64[s_ctx + XDC_VVVV]
                                if t0 ~= 0 then
                                    // Legal only for vmovss/vmovsd (map=1, pp>=2, op=10/11) with mod==3
                                    a1 = mem64[s_ctx + XDC_MAP]
                                    a2 = mem64[s_ctx + XDC_PP]
                                    a3 = mem64[s_ctx + XDC_OP]
                                    if s_mreg == 0 then
                                        a5 = 0
                                    elseif a1 ~= 1 then
                                        a5 = 0
                                    elseif a2 <s 2 then
                                        a5 = 0
                                    elseif a3 ~= 0x10 then
                                        if a3 ~= 0x11 then
                                            a5 = 0
                                        end
                                    end
                                end
                            elseif s_st ~= 0 then
                                // 3-op store_op requires vvvv==0
                                t0 = mem64[s_ctx + XDC_VVVV]
                                if t0 ~= 0 then
                                    a5 = 0
                                end
                            end
                            // VEX.L == 1 on non-SF_256 -> VEX.LIG for scalars, #UD for packed 128-only
                            if a5 ~= 0 then
                                t0 = mem64[s_ctx + XDC_IS_YMM]
                                if t0 ~= 0 then
                                    t1 = s_pk
                                    t1 >>= 26
                                    t1 &= 1 // SF_256
                                    if t1 == 0 then
                                        t0 = s_pk
                                        t0 >>= 33
                                        t0 &= 7 // SF_MSZ
                                        if t0 == 3 then
                                            a1 = mem64[s_ctx + XDC_MAP]
                                            a3 = mem64[s_ctx + XDC_OP]
                                            if a1 == 3 then
                                                if a3 == 0x21 then
                                                    a5 = 0 // vinsertps
                                                end
                                            end
                                        elseif t0 == 4 then
                                            t1 = s_pk
                                            t1 >>= 31
                                            t1 &= 1 // SF_MEMONLY
                                            if t1 ~= 0 then
                                                a5 = 0
                                            end
                                        else
                                            a5 = 0
                                        end
                                        if a5 ~= 0 then
                                            t0 = 0
                                            mem64[s_ctx + XDC_IS_YMM] = t0
                                            t0 = 16
                                            mem64[s_ctx + XDC_VSZ] = t0
                                        end
                                    end
                                end
                            end
                        end
                    end

                    if a5 ~= 0 then
                        // Decode ModRM
                        a1 = mem64[s_ctx + XDC_VSZ]
                        t0 = s_pk
                        t0 >>= 29
                        t0 &= 1 // half_src
                        if t0 ~= 0 then
                            a1 = 16
                        end
                        a3 = s_pk
                        a3 >>= 24
                        a3 &= 1 // trail = has_imm8
                        a2 = 2  // is_xmm_rm=1
                        t0 = mem64[s_ctx + XDC_IS_VEX]
                        if t0 == 0 then
                            t1 = mem64[s_ctx + XDC_PP]
                            if t1 == 0 then
                                t1 = s_pk
                                t1 >>= 38
                                t1 &= 1 // SF_MMX
                                if t1 ~= 0 then
                                    a1 = 8
                                    a2 = 4
                                end
                            end
                        else
                            t1 = s_pk
                            t1 >>= 28
                            t1 &= 1 // SF_HDST
                            if t1 ~= 0 then
                                if s_mreg == 0 then
                                    a2 = 3 // is_xmm_rm | show_sz
                                end
                            end
                        end
                        a0 = mem64[s_ctx + XDC_DC]
                        invoke x86_dis.decode_modrm_str
                        if r0 ~= 0 then
                            mem64[stack + frame.f_reg] = a1
                            mem64[stack + frame.f_rm] = a2
                            t0 = 0
                            mem64[stack + frame.f_imm] = t0
                            a5 = 1
                            t0 = s_pk
                            t0 >>= 24
                            t0 &= 1
                            if t0 ~= 0 then
                                a0 = mem64[s_ctx + XDC_DC]
                                invoke x86_dis.dec_u8
                                if r1 == 0 then
                                    a5 = 0
                                else
                                    mem64[stack + frame.f_imm] = r0
                                    a5 = 1
                                end
                            end
                            if a5 == 0 then
                                r0 = 0
                            else
                                // Disambiguate movlps/movhps with mod==3 -> movhlps/movlhps
                                if s_mreg ~= 0 then
                                    t0 = mem64[s_ctx + XDC_MAP]
                                    t1 = mem64[s_ctx + XDC_PP]
                                    if t0 == 1 then
                                        if t1 == 0 then
                                            a3 = mem64[s_ctx + XDC_OP]
                                            if a3 == 0x12 then
                                                addr.near @s_nm, s_movhlps
                                            elseif a3 == 0x16 then
                                                addr.near @s_nm, s_movlhps
                                            end
                                        end
                                    end
                                end
                                t0 = mem64[s_ctx + XDC_IS_VEX]
                                if t0 ~= 0 then
                                    a0 = 'v'
                                    invoke sys.out_push_byte
                                end
                                a0 = s_nm
                                invoke sys.out_cstr
                                a0 = ' '
                                invoke sys.out_push_byte
                                if s_st == 0 then
                                    // Load form
                                    a4 = 0 // is_mmx
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 == 0 then
                                        t1 = mem64[s_ctx + XDC_PP]
                                        if t1 == 0 then
                                            t1 = s_pk
                                            t1 >>= 38
                                            t1 &= 1
                                            if t1 ~= 0 then
                                                a4 = 1
                                            end
                                        end
                                    end
                                    if a4 ~= 0 then
                                        a0 = mem64[stack + frame.f_reg]
                                        invoke out_mm
                                    else
                                        a0 = mem64[s_ctx + XDC_IS_YMM]
                                        t0 = s_pk
                                        t0 >>= 28
                                        t0 &= 1 // half_dst
                                        if t0 ~= 0 then
                                            a0 = 0
                                        end
                                        a1 = mem64[stack + frame.f_reg]
                                        invoke out_vreg
                                    end
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    // Emit vvvv if (is_vex && !is_2op) OR (is_vex && op==10 && pp>=2 && mod_is_reg)
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 ~= 0 then
                                        t1 = s_pk
                                        t1 >>= 25
                                        t1 &= 1
                                        if t1 == 0 then
                                            a0 = mem64[s_ctx + XDC_IS_YMM]
                                            a1 = mem64[s_ctx + XDC_VVVV]
                                            invoke out_vreg
                                            addr.near @a0, s_cm
                                            invoke sys.out_cstr
                                        else
                                            a3 = mem64[s_ctx + XDC_OP]
                                            a2 = mem64[s_ctx + XDC_PP]
                                            if a3 == 0x10 then
                                                if a2 >=s 2 then
                                                    if s_mreg ~= 0 then
                                                        a0 = 0
                                                        a1 = mem64[s_ctx + XDC_VVVV]
                                                        invoke out_vreg
                                                        addr.near @a0, s_cm
                                                        invoke sys.out_cstr
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    a0 = mem64[stack + frame.f_rm]
                                    invoke sys.out_cstr
                                    // Print implicit ", xmm0" for legacy pblendvb(10)/blendvps(14)/blendvpd(15)/sha256rnds2(cb)
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 == 0 then
                                        t1 = s_pk
                                        t1 >>= 30
                                        t1 &= 1 // SF_NOVEX
                                        if t1 ~= 0 then
                                            t0 = mem64[s_ctx + XDC_MAP]
                                            if t0 == 2 then
                                                a3 = mem64[s_ctx + XDC_OP]
                                                a4 = 0
                                                if a3 == 0x10 then
                                                    a4 = 1
                                                elseif a3 == 0x14 then
                                                    a4 = 1
                                                elseif a3 == 0x15 then
                                                    a4 = 1
                                                elseif a3 == 0xcb then
                                                    a4 = 1
                                                end
                                                if a4 ~= 0 then
                                                    addr.near @a0, s_cm_xmm0
                                                    invoke sys.out_cstr
                                                end
                                            end
                                        end
                                    end
                                    t0 = s_pk
                                    t0 >>= 24
                                    t0 &= 1
                                    if t0 ~= 0 then
                                        addr.near @a0, s_cm
                                        invoke sys.out_cstr
                                        a0 = mem64[stack + frame.f_imm]
                                        invoke sys.out_hex
                                    end
                                    r0 = 1
                                    goto .done
                                else
                                    // Store form
                                    a0 = mem64[stack + frame.f_rm]
                                    invoke sys.out_cstr
                                    addr.near @a0, s_cm
                                    invoke sys.out_cstr
                                    // Special: VEX vmovss/vmovsd store op 0x11 with mod==3 -> 3-op!
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 ~= 0 then
                                        t1 = mem64[s_ctx + XDC_MAP]
                                        if t1 == 1 then
                                            a3 = mem64[s_ctx + XDC_OP]
                                            a2 = mem64[s_ctx + XDC_PP]
                                            if a3 == 0x11 then
                                                if a2 >=s 2 then
                                                    if s_mreg ~= 0 then
                                                        a0 = 0
                                                        a1 = mem64[s_ctx + XDC_VVVV]
                                                        invoke out_vreg
                                                        addr.near @a0, s_cm
                                                        invoke sys.out_cstr
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    a4 = 0
                                    t0 = mem64[s_ctx + XDC_IS_VEX]
                                    if t0 == 0 then
                                        t1 = mem64[s_ctx + XDC_PP]
                                        if t1 == 0 then
                                            t1 = s_pk
                                            t1 >>= 38
                                            t1 &= 1
                                            if t1 ~= 0 then
                                                a4 = 1
                                            end
                                        end
                                    end
                                    if a4 ~= 0 then
                                        a0 = mem64[stack + frame.f_reg]
                                        invoke out_mm
                                    else
                                        a0 = mem64[s_ctx + XDC_IS_YMM]
                                        a1 = mem64[stack + frame.f_reg]
                                        invoke out_vreg
                                    end
                                    r0 = 1
                                    goto .done
                                end
                            end
                        end
                    end
                end
            end
            r0 = 0
        .done:
        end
        ret
    end

// ---- Main SIMD Disassembler Entry ----
// disasm_simd_op(dc*, map, pp, op, is_vex) -> ok(1/0)
disasm_simd_op:
    do portable
        let a0 @ abi.arg0, a1 @ abi.arg1, a2 @ abi.arg2, a3 @ abi.arg3, a4 @ abi.arg4
        let r0 @ abi.ret0, t0 @ abi.t0, t1 @ abi.t1
        let s_ctx @ abi.s0
        frame save abi.lr, abi.s0, locals(f_ctx: u8[72]), align 16
            addr_stack @s_ctx, frame.f_ctx
            mem64[s_ctx + XDC_DC] = a0
            mem64[s_ctx + XDC_MAP] = a1
            mem64[s_ctx + XDC_PP] = a2
            mem64[s_ctx + XDC_OP] = a3
            mem64[s_ctx + XDC_IS_VEX] = a4

            t0 = mem64[a0 + x86_dis.DC_PFX]
            mem64[s_ctx + XDC_PFX] = t0
            t1 = 0
            if a4 ~= 0 then
                t1 = t0
                t1 >>= 36
                t1 &= 1
            end
            mem64[s_ctx + XDC_IS_YMM] = t1
            a1 = 16
            if t1 ~= 0 then
                a1 = 32
            end
            mem64[s_ctx + XDC_VSZ] = a1
            t1 = t0
            t1 >>= 40
            t1 &= 15
            mem64[s_ctx + XDC_VVVV] = t1

            a0 = s_ctx
            invoke disasm_simd_1op
            if r0 == 0 then
                t0 = mem64[s_ctx + XDC_IS_VEX]
                if t0 ~= 0 then
                    a0 = s_ctx
                    invoke disasm_simd_vex_m2
                    if r0 == 0 then
                        a0 = s_ctx
                        invoke disasm_simd_vex_m3
                    end
                end
            end
            if r0 == 0 then
                a0 = s_ctx
                invoke disasm_simd_shifts_cvt
            end
            if r0 == 0 then
                a0 = s_ctx
                invoke disasm_simd_msk_pextr
            end
            if r0 == 2 then
                r0 = 0
            elseif r0 == 0 then
                a0 = s_ctx
                invoke disasm_simd_tbl
            end
        end
        ret
    end

// ============================================================================
// Tables & Strings
// ============================================================================
t_pp_pfx:    byte 0x00, 0x66, 0xf3, 0xf2
t_msz_bytes: byte 0, 1, 2, 4, 8, 16, 32, 0

s_cm:           byte ", ",0
s_cm_xmm0:      byte ", xmm0",0
s_plus:         byte " + ",0
s_minus:        byte " - ",0
s_vpgatherdd:   byte "vpgatherdd",0
s_vpgatherdq:   byte "vpgatherdq",0
s_vpgatherqd:   byte "vpgatherqd",0
s_vpgatherqq:   byte "vpgatherqq",0
s_vgatherdps:   byte "vgatherdps",0
s_vgatherdpd:   byte "vgatherdpd",0
s_vgatherqps:   byte "vgatherqps",0
s_vgatherqpd:   byte "vgatherqpd",0
s_mm:           byte "mm",0
s_vf:           byte "vf",0
s_add:          byte "add",0
s_sub:          byte "sub",0
s_132:          byte "132",0
s_213:          byte "213",0
s_231:          byte "231",0
s_vzeroupper:   byte "vzeroupper",0
s_vzeroall:     byte "vzeroall",0
s_vbroadcastss: byte "vbroadcastss",0
s_vbroadcastsd: byte "vbroadcastsd",0
s_vpbroadcastb: byte "vpbroadcastb",0
s_vpbroadcastw: byte "vpbroadcastw",0
s_vpbroadcastd: byte "vpbroadcastd",0
s_vpbroadcastq: byte "vpbroadcastq",0
s_vpermq:       byte "vpermq",0
s_vpermd:       byte "vpermd",0
s_vperm2i128:   byte "vperm2i128",0
s_vperm2f128:   byte "vperm2f128",0
s_vinserti128:  byte "vinserti128",0
s_vextracti128: byte "vextracti128",0
s_vextractf128: byte "vextractf128",0
s_vinsertf128:  byte "vinsertf128",0
s_vbroadcastf128: byte "vbroadcastf128",0
s_vbroadcasti128: byte "vbroadcasti128",0
s_vpermpd:      byte "vpermpd",0
s_vpermps:      byte "vpermps",0
s_vpermilps:    byte "vpermilps",0
s_vpermilpd:    byte "vpermilpd",0
s_vfmaddsub:    byte "vfmaddsub",0
s_vfmsubadd:    byte "vfmsubadd",0
s_ldmxcsr:      byte "ldmxcsr",0
s_stmxcsr:      byte "stmxcsr",0
s_prefetchnta:  byte "prefetchnta",0
s_prefetcht0:   byte "prefetcht0",0
s_prefetcht1:   byte "prefetcht1",0
s_prefetcht2:   byte "prefetcht2",0
s_extractps:    byte "extractps",0
s_emms:         byte "emms",0
s_clflush:      byte "clflush",0
s_movnti:       byte "movnti",0
s_vcvtps2ph:    byte "vcvtps2ph",0
s_vblendvps:    byte "vblendvps",0
s_vblendvpd:    byte "vblendvpd",0
s_vpblendvb:    byte "vpblendvb",0
s_vmaskmovps:   byte "vmaskmovps",0
s_vmaskmovpd:   byte "vmaskmovpd",0
s_vpmaskmovd:   byte "vpmaskmovd",0
s_vpmaskmovq:   byte "vpmaskmovq",0
s_pclmullqlqdq: byte "pclmullqlqdq",0
s_pclmulhqlqdq: byte "pclmulhqlqdq",0
s_pclmullqhqdq: byte "pclmullqhqdq",0
s_pclmulhqhqdq: byte "pclmulhqhqdq",0
s_movq2dq:      byte "movq2dq",0
s_movdq2q:      byte "movdq2q",0
s_cvtpi2ps:     byte "cvtpi2ps",0
s_cvtpi2pd:     byte "cvtpi2pd",0
s_cvttps2pi:    byte "cvttps2pi",0
s_cvtps2pi:     byte "cvtps2pi",0
s_cvttpd2pi:    byte "cvttpd2pi",0
s_cvtpd2pi:     byte "cvtpd2pi",0
s_cvtsi2ss:     byte "cvtsi2ss",0
s_cvtsi2sd:     byte "cvtsi2sd",0
s_cvttss2si:    byte "cvttss2si",0
s_cvttsd2si:    byte "cvttsd2si",0
s_cvtss2si:     byte "cvtss2si",0
s_cvtsd2si:     byte "cvtsd2si",0
s_pmovmskb:     byte "pmovmskb",0
s_movmskps:     byte "movmskps",0
s_movmskpd:     byte "movmskpd",0
s_movd:         byte "movd",0
s_movq:         byte "movq",0
s_pextrb:       byte "pextrb",0
s_pextrw:       byte "pextrw",0
s_pextrd:       byte "pextrd",0
s_pextrq:       byte "pextrq",0
s_pinsrb:       byte "pinsrb",0
s_pinsrw:       byte "pinsrw",0
s_pinsrd:       byte "pinsrd",0
s_pinsrq:       byte "pinsrq",0

s_psllw:  byte "psllw",0
s_pslld:  byte "pslld",0
s_psllq:  byte "psllq",0
s_psrlw:  byte "psrlw",0
s_psrld:  byte "psrld",0
s_psrlq:  byte "psrlq",0
s_psraw:  byte "psraw",0
s_psrad:  byte "psrad",0
s_pslldq: byte "pslldq",0
s_psrldq: byte "psrldq",0

s_movaps:    byte "movaps",0
s_movapd:    byte "movapd",0
s_movups:    byte "movups",0
s_movupd:    byte "movupd",0
s_movdqa:    byte "movdqa",0
s_movdqu:    byte "movdqu",0
s_movss:     byte "movss",0
s_movsd:     byte "movsd",0
s_movhlps:   byte "movhlps",0
s_movlhps:   byte "movlhps",0
s_movlps:    byte "movlps",0
s_movlpd:    byte "movlpd",0
s_movhps:    byte "movhps",0
s_movhpd:    byte "movhpd",0
s_addps:     byte "addps",0
s_addpd:     byte "addpd",0
s_addss:     byte "addss",0
s_addsd:     byte "addsd",0
s_subps:     byte "subps",0
s_subpd:     byte "subpd",0
s_subss:     byte "subss",0
s_subsd:     byte "subsd",0
s_mulps:     byte "mulps",0
s_mulpd:     byte "mulpd",0
s_mulss:     byte "mulss",0
s_mulsd:     byte "mulsd",0
s_divps:     byte "divps",0
s_divpd:     byte "divpd",0
s_divss:     byte "divss",0
s_divsd:     byte "divsd",0
s_minps:     byte "minps",0
s_minpd:     byte "minpd",0
s_minss:     byte "minss",0
s_minsd:     byte "minsd",0
s_maxps:     byte "maxps",0
s_maxpd:     byte "maxpd",0
s_maxss:     byte "maxss",0
s_maxsd:     byte "maxsd",0
s_sqrtps:    byte "sqrtps",0
s_sqrtpd:    byte "sqrtpd",0
s_sqrtss:    byte "sqrtss",0
s_sqrtsd:    byte "sqrtsd",0
s_rsqrtps:   byte "rsqrtps",0
s_rsqrtss:   byte "rsqrtss",0
s_rcpps:     byte "rcpps",0
s_rcpss:     byte "rcpss",0
s_andps:     byte "andps",0
s_andpd:     byte "andpd",0
s_andnps:    byte "andnps",0
s_andnpd:    byte "andnpd",0
s_orps:      byte "orps",0
s_orpd:      byte "orpd",0
s_xorps:     byte "xorps",0
s_xorpd:     byte "xorpd",0
s_ucomiss:   byte "ucomiss",0
s_ucomisd:   byte "ucomisd",0
s_comiss:    byte "comiss",0
s_comisd:    byte "comisd",0
s_cmpps:     byte "cmpps",0
s_cmppd:     byte "cmppd",0
s_cmpss:     byte "cmpss",0
s_cmpsd:     byte "cmpsd",0
s_shufps:    byte "shufps",0
s_shufpd:    byte "shufpd",0
s_unpcklps:  byte "unpcklps",0
s_unpcklpd:  byte "unpcklpd",0
s_unpckhps:  byte "unpckhps",0
s_unpckhpd:  byte "unpckhpd",0
s_haddps:    byte "haddps",0
s_haddpd:    byte "haddpd",0
s_hsubps:    byte "hsubps",0
s_hsubpd:    byte "hsubpd",0
s_roundps:   byte "roundps",0
s_roundpd:   byte "roundpd",0
s_roundss:   byte "roundss",0
s_roundsd:   byte "roundsd",0
s_blendps:   byte "blendps",0
s_blendpd:   byte "blendpd",0
s_dpps:      byte "dpps",0
s_dppd:      byte "dppd",0
s_cvtss2sd:  byte "cvtss2sd",0
s_cvtsd2ss:  byte "cvtsd2ss",0
s_cvtps2pd:  byte "cvtps2pd",0
s_cvtpd2ps:  byte "cvtpd2ps",0
s_cvtdq2ps:  byte "cvtdq2ps",0
s_cvtps2dq:  byte "cvtps2dq",0
s_cvttps2dq: byte "cvttps2dq",0
s_cvtdq2pd:  byte "cvtdq2pd",0
s_cvtpd2dq:  byte "cvtpd2dq",0
s_cvttpd2dq: byte "cvttpd2dq",0
s_paddb:     byte "paddb",0
s_paddw:     byte "paddw",0
s_paddd:     byte "paddd",0
s_paddq:     byte "paddq",0
s_psubb:     byte "psubb",0
s_psubw:     byte "psubw",0
s_psubd:     byte "psubd",0
s_psubq:     byte "psubq",0
s_paddsb:    byte "paddsb",0
s_paddsw:    byte "paddsw",0
s_paddusb:   byte "paddusb",0
s_paddusw:   byte "paddusw",0
s_psubsb:    byte "psubsb",0
s_psubsw:    byte "psubsw",0
s_psubusb:   byte "psubusb",0
s_psubusw:   byte "psubusw",0
s_pmullw:    byte "pmullw",0
s_pmulhw:    byte "pmulhw",0
s_pmulhuw:   byte "pmulhuw",0
s_pmuludq:   byte "pmuludq",0
s_pmaddwd:   byte "pmaddwd",0
s_pmulld:    byte "pmulld",0
s_pand:      byte "pand",0
s_pandn:     byte "pandn",0
s_por:       byte "por",0
s_pxor:      byte "pxor",0
s_pcmpeqb:   byte "pcmpeqb",0
s_pcmpeqw:   byte "pcmpeqw",0
s_pcmpeqd:   byte "pcmpeqd",0
s_pcmpeqq:   byte "pcmpeqq",0
s_pcmpgtb:   byte "pcmpgtb",0
s_pcmpgtw:   byte "pcmpgtw",0
s_pcmpgtd:   byte "pcmpgtd",0
s_pcmpgtq:   byte "pcmpgtq",0
s_pminub:    byte "pminub",0
s_pmaxub:    byte "pmaxub",0
s_pminsw:    byte "pminsw",0
s_pmaxsw:    byte "pmaxsw",0
s_pminsb:    byte "pminsb",0
s_pminsd:    byte "pminsd",0
s_pminuw:    byte "pminuw",0
s_pminud:    byte "pminud",0
s_pmaxsb:    byte "pmaxsb",0
s_pmaxsd:    byte "pmaxsd",0
s_pmaxuw:    byte "pmaxuw",0
s_pmaxud:    byte "pmaxud",0
s_pabsb:     byte "pabsb",0
s_pabsw:     byte "pabsw",0
s_pabsd:     byte "pabsd",0
s_pshufb:    byte "pshufb",0
s_ptest:     byte "ptest",0
s_punpcklbw: byte "punpcklbw",0
s_punpcklwd: byte "punpcklwd",0
s_punpckldq: byte "punpckldq",0
s_punpcklqdq: byte "punpcklqdq",0
s_punpckhbw: byte "punpckhbw",0
s_punpckhwd: byte "punpckhwd",0
s_punpckhdq: byte "punpckhdq",0
s_punpckhqdq: byte "punpckhqdq",0
s_packsswb:  byte "packsswb",0
s_packuswb:  byte "packuswb",0
s_packssdw:  byte "packssdw",0
s_packusdw:  byte "packusdw",0
s_pshufd:    byte "pshufd",0
s_pshuflw:   byte "pshuflw",0
s_pshufhw:   byte "pshufhw",0
s_palignr:   byte "palignr",0
s_pblendw:   byte "pblendw",0
s_psadbw:    byte "psadbw",0
s_sha256rnds2: byte "sha256rnds2",0
s_sha256msg1:  byte "sha256msg1",0
s_sha256msg2:  byte "sha256msg2",0
s_movntps:     byte "movntps",0
s_movntpd:     byte "movntpd",0
s_movntdq:     byte "movntdq",0
s_movntdqa:    byte "movntdqa",0
s_movddup:     byte "movddup",0
s_movsldup:    byte "movsldup",0
s_movshdup:    byte "movshdup",0
s_addsubps:    byte "addsubps",0
s_addsubpd:    byte "addsubpd",0
s_pavgb:       byte "pavgb",0
s_pavgw:       byte "pavgw",0
s_pmuldq:      byte "pmuldq",0
s_pmulhrsw:    byte "pmulhrsw",0
s_pmaddubsw:   byte "pmaddubsw",0
s_phaddw:      byte "phaddw",0
s_phaddd:      byte "phaddd",0
s_phaddsw:     byte "phaddsw",0
s_phsubw:      byte "phsubw",0
s_phsubd:      byte "phsubd",0
s_phsubsw:     byte "phsubsw",0
s_psignb:      byte "psignb",0
s_psignw:      byte "psignw",0
s_psignd:      byte "psignd",0
s_phminposuw:  byte "phminposuw",0
s_mpsadbw:     byte "mpsadbw",0
s_insertps:    byte "insertps",0
s_pmovsxbw:    byte "pmovsxbw",0
s_pmovsxbd:    byte "pmovsxbd",0
s_pmovsxbq:    byte "pmovsxbq",0
s_pmovsxwd:    byte "pmovsxwd",0
s_pmovsxwq:    byte "pmovsxwq",0
s_pmovsxdq:    byte "pmovsxdq",0
s_pmovzxbw:    byte "pmovzxbw",0
s_pmovzxbd:    byte "pmovzxbd",0
s_pmovzxbq:    byte "pmovzxbq",0
s_pmovzxwd:    byte "pmovzxwd",0
s_pmovzxwq:    byte "pmovzxwq",0
s_pmovzxdq:    byte "pmovzxdq",0
s_pcmpestrm:   byte "pcmpestrm",0
s_pcmpestri:   byte "pcmpestri",0
s_pcmpistrm:   byte "pcmpistrm",0
s_pcmpistri:   byte "pcmpistri",0
s_pblendd:     byte "pblendd",0
s_psrlvd:      byte "psrlvd",0
s_psrlvq:      byte "psrlvq",0
s_psravd:      byte "psravd",0
s_psllvd:      byte "psllvd",0
s_psllvq:      byte "psllvq",0
s_pblendvb:    byte "pblendvb",0
s_blendvps:    byte "blendvps",0
s_blendvpd:    byte "blendvpd",0
s_cvtph2ps:    byte "cvtph2ps",0
s_aesimc:      byte "aesimc",0
s_aesenc:      byte "aesenc",0
s_aesenclast:  byte "aesenclast",0
s_aesdec:      byte "aesdec",0
s_aesdeclast:  byte "aesdeclast",0
s_aeskeygenassist: byte "aeskeygenassist",0
s_pclmulqdq:   byte "pclmulqdq",0
s_lddqu:       byte "lddqu",0
s_maskmovdqu:  byte "maskmovdqu",0
s_testps:      byte "testps",0
s_testpd:      byte "testpd",0
s_pshufw:      byte "pshufw",0
s_movntq:      byte "movntq",0
s_maskmovq:    byte "maskmovq",0

// Flags helper constants for simd_tbl
SF_IMM8     = 1 << 24
SF_2OP      = 1 << 25
SF_256      = 1 << 26
SF_W        = 1 << 27
SF_HDST     = 1 << 28
SF_HSRC     = 1 << 29
SF_NOVEX    = 1 << 30
SF_MEMONLY  = 1 << 31
SF_REGONLY  = 1 << 32
SF_MSZ_1    = 1 << 33
SF_MSZ_2    = 2 << 33
SF_MSZ_4    = 3 << 33
SF_MSZ_8    = 4 << 33
SF_MSZ_16   = 5 << 33
SF_MSZ_8_32 = 6 << 33
SF_VEXONLY  = 1 << 36
SF_STONLY   = 1 << 37
SF_MMX      = 1 << 38
SF_MMXONLY  = 1 << 39

align 8
mmx_br_tbl:
    // op(0..7) | pp(8..9) | dst_cls(16..23) | src_cls(24..31) | msz(32..39, 0xFF=reg-only)
    qword s_movq2dq,   0xd6 | (2<<8) | (x86_enc.XR_XMM<<16) | (x86_enc.XR_MM<<24)  | (0xff<<32)
    qword s_movdq2q,   0xd6 | (3<<8) | (x86_enc.XR_MM<<16)  | (x86_enc.XR_XMM<<24) | (0xff<<32)
    qword s_cvtpi2ps,  0x2a | (0<<8) | (x86_enc.XR_XMM<<16) | (x86_enc.XR_MM<<24)  | (8<<32)
    qword s_cvtpi2pd,  0x2a | (1<<8) | (x86_enc.XR_XMM<<16) | (x86_enc.XR_MM<<24)  | (8<<32)
    qword s_cvttps2pi, 0x2c | (0<<8) | (x86_enc.XR_MM<<16)  | (x86_enc.XR_XMM<<24) | (8<<32)
    qword s_cvtps2pi,  0x2d | (0<<8) | (x86_enc.XR_MM<<16)  | (x86_enc.XR_XMM<<24) | (8<<32)
    qword s_cvttpd2pi, 0x2c | (1<<8) | (x86_enc.XR_MM<<16)  | (x86_enc.XR_XMM<<24) | (16<<32)
    qword s_cvtpd2pi,  0x2d | (1<<8) | (x86_enc.XR_MM<<16)  | (x86_enc.XR_XMM<<24) | (16<<32)
    qword 0, 0

align 8
gather_tbl:
    qword s_vpgatherdd, 0x90 | (0<<8)
    qword s_vpgatherdq, 0x90 | (1<<8)
    qword s_vpgatherqd, 0x91 | (0<<8)
    qword s_vpgatherqq, 0x91 | (1<<8)
    qword s_vgatherdps, 0x92 | (0<<8)
    qword s_vgatherdpd, 0x92 | (1<<8)
    qword s_vgatherqps, 0x93 | (0<<8)
    qword s_vgatherqpd, 0x93 | (1<<8)
    qword 0, 0

shift_tbl:
    qword s_psllw,  0xf1 | (0x71<<8) | (6<<16)
    qword s_pslld,  0xf2 | (0x72<<8) | (6<<16)
    qword s_psllq,  0xf3 | (0x73<<8) | (6<<16)
    qword s_psrlw,  0xd1 | (0x71<<8) | (2<<16)
    qword s_psrld,  0xd2 | (0x72<<8) | (2<<16)
    qword s_psrlq,  0xd3 | (0x73<<8) | (2<<16)
    qword s_psraw,  0xe1 | (0x71<<8) | (4<<16)
    qword s_psrad,  0xe2 | (0x72<<8) | (4<<16)
    qword s_pslldq, (0x73<<8) | (7<<16) | (1<<24)
    qword s_psrldq, (0x73<<8) | (3<<16) | (1<<24)
    qword 0, 0

simd_tbl:
    // Moves
    qword s_movaps,    0x28 | (0x29<<8) | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_movapd,    0x28 | (0x29<<8) | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_movups,    0x10 | (0x11<<8) | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_movupd,    0x10 | (0x11<<8) | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_movdqa,    0x6f | (0x7f<<8) | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_movdqu,    0x6f | (0x7f<<8) | (1<<16) | (2<<20) | SF_2OP | SF_256
    qword s_movss,     0x10 | (0x11<<8) | (1<<16) | (2<<20) | SF_2OP | SF_MSZ_4
    qword s_movsd,     0x10 | (0x11<<8) | (1<<16) | (3<<20) | SF_2OP | SF_MSZ_8
    qword s_movhlps,   0x12 | (1<<16) | (0<<20) | SF_REGONLY
    qword s_movlhps,   0x16 | (1<<16) | (0<<20) | SF_REGONLY
    qword s_movlps,    0x12 | (0x13<<8) | (1<<16) | (0<<20) | SF_MEMONLY | SF_MSZ_8
    qword s_movlpd,    0x12 | (0x13<<8) | (1<<16) | (1<<20) | SF_MEMONLY | SF_MSZ_8
    qword s_movhps,    0x16 | (0x17<<8) | (1<<16) | (0<<20) | SF_MEMONLY | SF_MSZ_8
    qword s_movhpd,    0x16 | (0x17<<8) | (1<<16) | (1<<20) | SF_MEMONLY | SF_MSZ_8
    // Packed & Scalar FP ALU
    qword s_addps,     0x58 | (1<<16) | (0<<20) | SF_256
    qword s_addpd,     0x58 | (1<<16) | (1<<20) | SF_256
    qword s_addss,     0x58 | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_addsd,     0x58 | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_subps,     0x5c | (1<<16) | (0<<20) | SF_256
    qword s_subpd,     0x5c | (1<<16) | (1<<20) | SF_256
    qword s_subss,     0x5c | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_subsd,     0x5c | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_mulps,     0x59 | (1<<16) | (0<<20) | SF_256
    qword s_mulpd,     0x59 | (1<<16) | (1<<20) | SF_256
    qword s_mulss,     0x59 | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_mulsd,     0x59 | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_divps,     0x5e | (1<<16) | (0<<20) | SF_256
    qword s_divpd,     0x5e | (1<<16) | (1<<20) | SF_256
    qword s_divss,     0x5e | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_divsd,     0x5e | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_minps,     0x5d | (1<<16) | (0<<20) | SF_256
    qword s_minpd,     0x5d | (1<<16) | (1<<20) | SF_256
    qword s_minss,     0x5d | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_minsd,     0x5d | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_maxps,     0x5f | (1<<16) | (0<<20) | SF_256
    qword s_maxpd,     0x5f | (1<<16) | (1<<20) | SF_256
    qword s_maxss,     0x5f | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_maxsd,     0x5f | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_sqrtps,    0x51 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_sqrtpd,    0x51 | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_sqrtss,    0x51 | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_sqrtsd,    0x51 | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_rsqrtps,   0x52 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_rsqrtss,   0x52 | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_rcpps,     0x53 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_rcpss,     0x53 | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_andps,     0x54 | (1<<16) | (0<<20) | SF_256
    qword s_andpd,     0x54 | (1<<16) | (1<<20) | SF_256
    qword s_andnps,    0x55 | (1<<16) | (0<<20) | SF_256
    qword s_andnpd,    0x55 | (1<<16) | (1<<20) | SF_256
    qword s_orps,      0x56 | (1<<16) | (0<<20) | SF_256
    qword s_orpd,      0x56 | (1<<16) | (1<<20) | SF_256
    qword s_xorps,     0x57 | (1<<16) | (0<<20) | SF_256
    qword s_xorpd,     0x57 | (1<<16) | (1<<20) | SF_256
    qword s_ucomiss,   0x2e | (1<<16) | (0<<20) | SF_2OP | SF_MSZ_4
    qword s_ucomisd,   0x2e | (1<<16) | (1<<20) | SF_2OP | SF_MSZ_8
    qword s_comiss,    0x2f | (1<<16) | (0<<20) | SF_2OP | SF_MSZ_4
    qword s_comisd,    0x2f | (1<<16) | (1<<20) | SF_2OP | SF_MSZ_8
    qword s_cmpps,     0xc2 | (1<<16) | (0<<20) | SF_IMM8 | SF_256
    qword s_cmppd,     0xc2 | (1<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_cmpss,     0xc2 | (1<<16) | (2<<20) | SF_IMM8 | SF_MSZ_4
    qword s_cmpsd,     0xc2 | (1<<16) | (3<<20) | SF_IMM8 | SF_MSZ_8
    qword s_shufps,    0xc6 | (1<<16) | (0<<20) | SF_IMM8 | SF_256
    qword s_shufpd,    0xc6 | (1<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_unpcklps,  0x14 | (1<<16) | (0<<20) | SF_256
    qword s_unpcklpd,  0x14 | (1<<16) | (1<<20) | SF_256
    qword s_unpckhps,  0x15 | (1<<16) | (0<<20) | SF_256
    qword s_unpckhpd,  0x15 | (1<<16) | (1<<20) | SF_256
    qword s_haddps,    0x7c | (1<<16) | (3<<20) | SF_256
    qword s_haddpd,    0x7c | (1<<16) | (1<<20) | SF_256
    qword s_hsubps,    0x7d | (1<<16) | (3<<20) | SF_256
    qword s_hsubpd,    0x7d | (1<<16) | (1<<20) | SF_256
    qword s_roundps,   0x08 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_roundpd,   0x09 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_roundss,   0x0a | (3<<16) | (1<<20) | SF_IMM8 | SF_MSZ_4
    qword s_roundsd,   0x0b | (3<<16) | (1<<20) | SF_IMM8 | SF_MSZ_8
    qword s_blendps,   0x0c | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_blendpd,   0x0d | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_dpps,      0x40 | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_dppd,      0x41 | (3<<16) | (1<<20) | SF_IMM8
    // Conversions
    qword s_cvtss2sd,  0x5a | (1<<16) | (2<<20) | SF_MSZ_4
    qword s_cvtsd2ss,  0x5a | (1<<16) | (3<<20) | SF_MSZ_8
    qword s_cvtps2pd,  0x5a | (1<<16) | (0<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_cvtpd2ps,  0x5a | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_HDST
    qword s_cvtdq2ps,  0x5b | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_cvtps2dq,  0x5b | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_cvttps2dq, 0x5b | (1<<16) | (2<<20) | SF_2OP | SF_256
    qword s_cvtdq2pd,  0xe6 | (1<<16) | (2<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_cvtpd2dq,  0xe6 | (1<<16) | (3<<20) | SF_2OP | SF_256 | SF_HDST
    qword s_cvttpd2dq, 0xe6 | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_HDST
    // Packed Integer ALU, Compare, Min/Max, Shuffle, Blend, Pack/Unpack
    qword s_paddb,     0xfc | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddw,     0xfd | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddd,     0xfe | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddq,     0xd4 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubb,     0xf8 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubw,     0xf9 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubd,     0xfa | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubq,     0xfb | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddsb,    0xec | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddsw,    0xed | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddusb,   0xdc | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_paddusw,   0xdd | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubsb,    0xe8 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubsw,    0xe9 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubusb,   0xd8 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psubusw,   0xd9 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmullw,    0xd5 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmulhw,    0xe5 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmulhuw,   0xe4 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmuludq,   0xf4 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmaddwd,   0xf5 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmulld,    0x40 | (2<<16) | (1<<20) | SF_256
    qword s_pand,      0xdb | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pandn,     0xdf | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_por,       0xeb | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pxor,      0xef | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpeqb,   0x74 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpeqw,   0x75 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpeqd,   0x76 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpeqq,   0x29 | (2<<16) | (1<<20) | SF_256
    qword s_pcmpgtb,   0x64 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpgtw,   0x65 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpgtd,   0x66 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pcmpgtq,   0x37 | (2<<16) | (1<<20) | SF_256
    qword s_pminub,    0xda | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmaxub,    0xde | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pminsw,    0xea | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmaxsw,    0xee | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pminsb,    0x38 | (2<<16) | (1<<20) | SF_256
    qword s_pminsd,    0x39 | (2<<16) | (1<<20) | SF_256
    qword s_pminuw,    0x3a | (2<<16) | (1<<20) | SF_256
    qword s_pminud,    0x3b | (2<<16) | (1<<20) | SF_256
    qword s_pmaxsb,    0x3c | (2<<16) | (1<<20) | SF_256
    qword s_pmaxsd,    0x3d | (2<<16) | (1<<20) | SF_256
    qword s_pmaxuw,    0x3e | (2<<16) | (1<<20) | SF_256
    qword s_pmaxud,    0x3f | (2<<16) | (1<<20) | SF_256
    qword s_pabsb,     0x1c | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_MMX
    qword s_pabsw,     0x1d | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_MMX
    qword s_pabsd,     0x1e | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_MMX
    qword s_pshufb,    0x00 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_ptest,     0x17 | (2<<16) | (1<<20) | SF_2OP | SF_256
    qword s_punpcklbw, 0x60 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpcklwd, 0x61 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpckldq, 0x62 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpcklqdq,0x6c | (1<<16) | (1<<20) | SF_256
    qword s_punpckhbw, 0x68 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpckhwd, 0x69 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpckhdq, 0x6a | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_punpckhqdq,0x6d | (1<<16) | (1<<20) | SF_256
    qword s_packsswb,  0x63 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_packuswb,  0x67 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_packssdw,  0x6b | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_packusdw,  0x2b | (2<<16) | (1<<20) | SF_256
    qword s_pshufd,    0x70 | (1<<16) | (1<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_pshuflw,   0x70 | (1<<16) | (3<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_pshufhw,   0x70 | (1<<16) | (2<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_palignr,   0x0f | (3<<16) | (1<<20) | SF_IMM8 | SF_256 | SF_MMX
    qword s_pblendw,   0x0e | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_psadbw,    0xf6 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_sha256rnds2, 0xcb | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    qword s_sha256msg1,  0xcc | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    qword s_sha256msg2,  0xcd | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    // Non-temporal stores & loads
    qword s_movntps,    (0x2b<<8) | (1<<16) | (0<<20) | SF_2OP | SF_256 | SF_STONLY
    qword s_movntpd,    (0x2b<<8) | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_STONLY
    qword s_movntdq,    (0xe7<<8) | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_STONLY
    qword s_movntdqa,   0x2a | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_MEMONLY
    // SSE3 FP
    qword s_movddup,    0x12 | (1<<16) | (3<<20) | SF_2OP | SF_256 | SF_MSZ_8_32
    qword s_movsldup,   0x12 | (1<<16) | (2<<20) | SF_2OP | SF_256
    qword s_movshdup,   0x16 | (1<<16) | (2<<20) | SF_2OP | SF_256
    qword s_addsubps,   0xd0 | (1<<16) | (3<<20) | SF_256
    qword s_addsubpd,   0xd0 | (1<<16) | (1<<20) | SF_256
    // SSE2 / SSSE3 / SSE4.1 / SSE4.2 integer & misc
    qword s_pavgb,      0xe0 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pavgw,      0xe3 | (1<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmuldq,     0x28 | (2<<16) | (1<<20) | SF_256
    qword s_pmulhrsw,   0x0b | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_pmaddubsw,  0x04 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phaddw,     0x01 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phaddd,     0x02 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phaddsw,    0x03 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phsubw,     0x05 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phsubd,     0x06 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phsubsw,    0x07 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psignb,     0x08 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psignw,     0x09 | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_psignd,     0x0a | (2<<16) | (1<<20) | SF_256 | SF_MMX
    qword s_phminposuw, 0x41 | (2<<16) | (1<<20) | SF_2OP
    qword s_mpsadbw,    0x42 | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_insertps,   0x21 | (3<<16) | (1<<20) | SF_IMM8 | SF_MSZ_4
    qword s_pmovsxbw,   0x20 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pmovsxbd,   0x21 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_4
    qword s_pmovsxbq,   0x22 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_2
    qword s_pmovsxwd,   0x23 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pmovsxwq,   0x24 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_4
    qword s_pmovsxdq,   0x25 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pmovzxbw,   0x30 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pmovzxbd,   0x31 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_4
    qword s_pmovzxbq,   0x32 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_2
    qword s_pmovzxwd,   0x33 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pmovzxwq,   0x34 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_MSZ_4
    qword s_pmovzxdq,   0x35 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_pcmpestrm,  0x60 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP
    qword s_pcmpestri,  0x61 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP
    qword s_pcmpistrm,  0x62 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP
    qword s_pcmpistri,  0x63 | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP
    // SSE4.1 legacy variable blends (implicit xmm0; VEX 4-op handled in .vex_p4)
    qword s_pblendvb,   0x10 | (2<<16) | (1<<20) | SF_2OP | SF_NOVEX
    qword s_blendvps,   0x14 | (2<<16) | (1<<20) | SF_2OP | SF_NOVEX
    qword s_blendvpd,   0x15 | (2<<16) | (1<<20) | SF_2OP | SF_NOVEX
    // F16C, AES-NI, PCLMULQDQ, misc SSE/AVX
    qword s_cvtph2ps,   0x13 | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_HSRC | SF_VEXONLY
    qword s_aesimc,     0xdb | (2<<16) | (1<<20) | SF_2OP
    qword s_aesenc,     0xdc | (2<<16) | (1<<20)
    qword s_aesenclast, 0xdd | (2<<16) | (1<<20)
    qword s_aesdec,     0xde | (2<<16) | (1<<20)
    qword s_aesdeclast, 0xdf | (2<<16) | (1<<20)
    qword s_aeskeygenassist, 0xdf | (3<<16) | (1<<20) | SF_IMM8 | SF_2OP
    qword s_pclmulqdq,  0x44 | (3<<16) | (1<<20) | SF_IMM8
    qword s_lddqu,      0xf0 | (1<<16) | (3<<20) | SF_2OP | SF_256 | SF_MEMONLY
    qword s_maskmovdqu, 0xf7 | (1<<16) | (1<<20) | SF_2OP | SF_REGONLY
    qword s_testps,     0x0e | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_VEXONLY
    qword s_testpd,     0x0f | (2<<16) | (1<<20) | SF_2OP | SF_256 | SF_VEXONLY
    // MMX-only table ops
    qword s_pshufw,     0x70 | (1<<16) | (0<<20) | SF_IMM8 | SF_2OP | SF_NOVEX | SF_MMX | SF_MMXONLY
    qword s_movntq,     (0xe7<<8) | (1<<16) | (0<<20) | SF_2OP | SF_NOVEX | SF_STONLY | SF_MMX | SF_MMXONLY
    qword s_maskmovq,   0xf7 | (1<<16) | (0<<20) | SF_2OP | SF_NOVEX | SF_REGONLY | SF_MMX | SF_MMXONLY
    // AVX2 VEX-only
    qword s_pblendd,    0x02 | (3<<16) | (1<<20) | SF_IMM8 | SF_256 | SF_VEXONLY
    qword s_psrlvd,     0x45 | (2<<16) | (1<<20) | SF_256 | SF_VEXONLY
    qword s_psrlvq,     0x45 | (2<<16) | (1<<20) | SF_256 | SF_W | SF_VEXONLY
    qword s_psravd,     0x46 | (2<<16) | (1<<20) | SF_256 | SF_VEXONLY
    qword s_psllvd,     0x47 | (2<<16) | (1<<20) | SF_256 | SF_VEXONLY
    qword s_psllvq,     0x47 | (2<<16) | (1<<20) | SF_256 | SF_W | SF_VEXONLY
    qword 0, 0
