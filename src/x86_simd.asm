// x86-64 SSE2..SSE4.1 & VEX AVX/AVX2/FMA3 Encoder & Disassembler (written in AArch64 assembly)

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

align 4
// Helper: set_vex(x0=es, x1=map, x2=pp, x3=L, x4=W, x5=vvvv)
set_vex:
    ldr x6, [x0, x86_enc.ES_REX]
    orr x6, x6, 0x100           // use_vex
    and x1, x1, 31
    orr x6, x6, x1, lsl 12
    and x2, x2, 3
    orr x6, x6, x2, lsl 18
    and x3, x3, 1
    orr x6, x6, x3, lsl 20
    and x4, x4, 1
    orr x6, x6, x4, lsl 21
    and x5, x5, 15
    orr x6, x6, x5, lsl 24
    str x6, [x0, x86_enc.ES_REX]
    ret

// Helper: set_mand_pp(x0=es, x1=pp)
set_mand_pp:
    adr x2, t_pp_pfx
    ldrb w3, [x2, x1]
    cbz w3, .smp_done
    ldr x4, [x0, x86_enc.ES_PFX]
    orr x4, x4, x3, lsl 8
    str x4, [x0, x86_enc.ES_PFX]
.smp_done:
    ret

// Helper: set_legacy_op(x0=es, x1=map, x2=op)
set_legacy_op:
    cmp x1, 1
    b.ne .slo_3
    mov x3, 2
    str x3, [x0, x86_enc.ES_OPLEN]
    lsl x4, x2, 8
    orr x4, x4, 0x0f
    str x4, [x0, x86_enc.ES_OP0]
    ret
.slo_3:
    mov x3, 3
    str x3, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x38
    mov x5, 0x3a
    cmp x1, 3
    csel x4, x5, x4, eq
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    orr x4, x4, x2, lsl 16
    str x4, [x0, x86_enc.ES_OP0]
    ret

// Helper: finish_cand(x0=es, x1=best) -> x0=1(handled), x1=1(ok)
finish_cand:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    mov x19, x1                 // best*
    sub sp, sp, 32
    mov x20, sp                 // cand*
    mov x1, x20
    bl x86_enc.build_cand
    mov x0, x19
    mov x1, x20
    bl x86_enc.cand_consider
    add sp, sp, 32
    mov x0, 1
    mov x1, 1
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// Helper: apply_rm_op(x0=insn, x1=op*, x2=mode_bits, x3=es, x4=mem, x5=expect_rcls) -> x0=status (0=unmatched, 1=ok, 2=err)
// expect_rcls: >0 exact reg class, -1 any GP reg, -2 XMM or YMM
apply_rm_op:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1                 // op*
    mov x20, x3                 // es*
    mov x21, x4                 // mem*
    ldr x6, [x19, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .aro_mem
    ldr x7, [x19, x86_enc.XO_RCLS]
    cmn x5, 1
    b.eq .aro_gp
    cmn x5, 2
    b.eq .aro_xy
    cmp x7, x5
    b.ne .aro_unm
    b .aro_reg_ok
.aro_gp:
    mov x0, x7
    bl x86_enc.is_gp
    cbz x0, .aro_unm
    b .aro_reg_ok
.aro_xy:
    cmp x7, x86_enc.XR_XMM
    b.eq .aro_reg_ok
    cmp x7, x86_enc.XR_YMM
    b.ne .aro_unm
.aro_reg_ok:
    mov x0, x20
    ldr x1, [x19, x86_enc.XO_RCLS]
    ldr x2, [x19, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    mov x0, 1
    b .aro_ret
.aro_mem:
    cmp x6, x86_enc.XOP_MEM
    b.ne .aro_unm
    // resolve_mem(insn, op, mode_bits, mem)
    mov x3, x21
    bl x86_enc.resolve_mem
    cbz x0, .aro_err
    ldr x6, [x21, x86_enc.EM_VALID]
    cbz x6, .aro_err
    mov x0, x20
    mov x1, x21
    bl x86_enc.es_apply_rm_mem
    mov x0, 1
    b .aro_ret
.aro_unm:
    mov x0, 0
    b .aro_ret
.aro_err:
    mov x0, 2
.aro_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ---- Main SIMD Encoder Entry ----
// try_encode(x0=insn, x1=mode_bits, x2=best*, x3=es*, x4=mem*) -> x0=handled(1/0), x1=ok(1/0)
try_encode:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x4,  [sp, 80]      // [sp,88] = mem*
    stp x2,  x3,  [sp, 96]      // [sp,96] = best*, [sp,104] = es*

    mov x19, x0                 // insn*
    mov x20, x1                 // mode_bits
    ldr x21, [x19, x86_enc.XI_MNEM] // mn
    ldr x22, [x19, x86_enc.XI_NOPS] // nops
    add x23, x19, x86_enc.XI_OPS    // o0
    add x24, x23, x86_enc.XO_SIZE   // o1
    add x25, x24, x86_enc.XO_SIZE   // o2
    add x26, x25, x86_enc.XO_SIZE   // o3

    ldrb w4, [x21]
    cmp w4, 'v'
    cset x27, eq                // is_vex_mn
    add x5, x21, x27            // base_mn
    // Save base_mn in a local slot? Better: recompute add x?, x21, x27 whenever needed!

    // ==== 1. VEX-only specials: FMA3, broadcasts, permutes, insert/extract128 ====
    cbz x27, .general_tbl

    // 1a. FMA3: vfm{add,sub} / vfnm{add,sub} + {132,213,231} + {ps,pd,ss,sd}
    cmp x22, 3
    b.ne .vex_bcast
    ldrb w4, [x21, 1]
    cmp w4, 'f'
    b.ne .vex_bcast
    ldrb w4, [x21, 2]
    mov x8, 0                   // is_n
    add x9, x21, 3              // p
    cmp w4, 'm'
    b.eq .fma_as
    cmp w4, 'n'
    b.ne .vex_bcast
    ldrb w4, [x21, 3]
    cmp w4, 'm'
    b.ne .vex_bcast
    mov x8, 1
    add x9, x21, 4
.fma_as:
    // Match "add" or "sub"
    ldrb w4, [x9]
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    mov x10, 0                  // is_sub
    cmp w4, 'a'
    b.ne .fma_sub
    cmp w5, 'd'
    b.ne .vex_bcast
    cmp w6, 'd'
    b.ne .vex_bcast
    b .fma_ord
.fma_sub:
    cmp w4, 's'
    b.ne .vex_bcast
    cmp w5, 'u'
    b.ne .vex_bcast
    cmp w6, 'b'
    b.ne .vex_bcast
    mov x10, 1
.fma_ord:
    add x9, x9, 3
    // Match "132" (0x98), "213" (0xA8), "231" (0xB8)
    ldrb w4, [x9]
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    mov x11, 0
    cmp w4, '1'
    b.ne .fma_o2
    cmp w5, '3'
    b.ne .vex_bcast
    cmp w6, '2'
    b.ne .vex_bcast
    mov x11, 0x98
    b .fma_suf
.fma_o2:
    cmp w4, '2'
    b.ne .vex_bcast
    cmp w5, '1'
    b.ne .fma_o3
    cmp w6, '3'
    b.ne .vex_bcast
    mov x11, 0xa8
    b .fma_suf
.fma_o3:
    cmp w5, '3'
    b.ne .vex_bcast
    cmp w6, '1'
    b.ne .vex_bcast
    mov x11, 0xb8
.fma_suf:
    add x9, x9, 3
    ldrb w4, [x9]
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    cbnz w6, .vex_bcast
    mov x12, 0                  // is_d
    mov x13, 0                  // is_sc
    cmp w4, 'p'
    b.eq .fma_sd
    cmp w4, 's'
    b.ne .vex_bcast
    mov x13, 1
.fma_sd:
    cmp w5, 's'
    b.eq .fma_chk
    cmp w5, 'd'
    b.ne .vex_bcast
    mov x12, 1
.fma_chk:
    // Validate o0=reg(XMM/YMM), o1=reg(same), not (is_sc && YMM)
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .vex_bcast
    cmp x5, x86_enc.XOP_REG
    b.ne .vex_bcast
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .vex_bcast
    cmp x4, x86_enc.XR_XMM
    b.eq .fma_go
    cmp x4, x86_enc.XR_YMM
    b.ne .vex_bcast
    cbnz x13, .vex_bcast        // scalar cannot use YMM
.fma_go:
    // fop = ord + (is_n?4:0) + (is_sub?2:0) + (is_sc?1:0)
    add x11, x11, x8, lsl 2
    add x11, x11, x10, lsl 1
    add x11, x11, x13
    // Encode FMA3: map=2, pp=1, W=is_d, L=(rcls==YMM), vvvv=o1.rnum, op=fop
    stp x11, x12, [sp, -16]!
    ldr x0, [sp, 16 + 104]      // es*
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp], 16
    ldr x0, [sp, 104]
    mov x1, 2
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq                 // L
    mov x4, x12                 // W
    ldr x5, [x24, x86_enc.XO_RNUM]
    str x11, [sp, -16]!
    bl set_vex
    ldr x11, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    ldr x5, [x23, x86_enc.XO_RCLS]
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_bcast:
    // 1b. Broadcasts: vbroadcastss/sd, vpbroadcastb/w/d/q (2 ops)
    cmp x22, 2
    b.ne .vex_perm
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .vex_perm
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .bc_chk
    cmp x4, x86_enc.XR_YMM
    b.ne .vex_perm
.bc_chk:
    mov x0, x21
    adr x1, s_vbroadcastss
    bl sys.streq
    cbnz x0, .bc_18
    mov x0, x21
    adr x1, s_vbroadcastsd
    bl sys.streq
    cbnz x0, .bc_19
    mov x0, x21
    adr x1, s_vpbroadcastb
    bl sys.streq
    cbnz x0, .bc_78
    mov x0, x21
    adr x1, s_vpbroadcastw
    bl sys.streq
    cbnz x0, .bc_79
    mov x0, x21
    adr x1, s_vpbroadcastd
    bl sys.streq
    cbnz x0, .bc_58
    mov x0, x21
    adr x1, s_vpbroadcastq
    bl sys.streq
    cbnz x0, .bc_59
    b .vex_perm
.bc_18: mov x11, 0x18
    b .bc_go
.bc_19:
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    mov x11, 0x19
    b .bc_go
.bc_78: mov x11, 0x78
    b .bc_go
.bc_79: mov x11, 0x79
    b .bc_go
.bc_58: mov x11, 0x58
    b .bc_go
.bc_59: mov x11, 0x59
.bc_go:
    str x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 2
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x11, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_perm:
    // 1c. vpermq ymm, ymm/m, imm8
    cmp x22, 3
    b.ne .vex_p4
    mov x0, x21
    adr x1, s_vpermq
    bl sys.streq
    cbz x0, .vex_permd
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    ldr x4, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_IMM
    b.ne .unhandled
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .err_ret
    and x0, x0, 255
    str x0, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 1
    mov x3, 1
    mov x4, 1
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str xzr, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_YMM
    bl apply_rm_op
    ldr x6, [sp], 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_permd:
    mov x0, x21
    adr x1, s_vpermd
    bl sys.streq
    cbz x0, .vex_extr
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
    ldr x0, [sp, 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 104]
    mov x1, 2
    mov x2, 1
    mov x3, 1
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x36
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_YMM
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_extr:
    // vextracti128 (0x39) / vextractf128 (0x19) xmm/m, ymm, imm8
    mov x11, 0x39
    mov x0, x21
    adr x1, s_vextracti128
    bl sys.streq
    cbnz x0, .vex_extr_go
    mov x11, 0x19
    mov x0, x21
    adr x1, s_vextractf128
    bl sys.streq
    cbz x0, .general_tbl
.vex_extr_go:
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    ldr x4, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_IMM
    b.ne .unhandled
    str x11, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .extr_err
    and x0, x0, 255
    ldr x11, [sp]
    str x0, [sp, 8]
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 1
    mov x3, 1
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x11, [sp]
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    ldr x6, [sp, 8]
    add sp, sp, 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.extr_err:
    add sp, sp, 16
    b .err_ret

.vex_p4:
    // 1d. 4-op vperm2i128 (0x46), vperm2f128 (0x06), vinserti128 (0x38)
    cmp x22, 4
    b.ne .general_tbl
    mov x11, 0x46
    mov x12, x86_enc.XR_YMM
    mov x0, x21
    adr x1, s_vperm2i128
    bl sys.streq
    cbnz x0, .vp4_go
    mov x11, 0x06
    mov x0, x21
    adr x1, s_vperm2f128
    bl sys.streq
    cbnz x0, .vp4_go
    mov x11, 0x38
    mov x12, x86_enc.XR_XMM
    mov x0, x21
    adr x1, s_vinserti128
    bl sys.streq
    cbz x0, .general_tbl
.vp4_go:
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    ldr x6, [x26, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x6, x86_enc.XOP_IMM
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
    stp x11, x12, [sp, -32]!
    ldr x0, [x26, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .vp4_err
    and x0, x0, 255
    str x0, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 32 + 104]
    mov x1, 3
    mov x2, 1
    mov x3, 1
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    ldr x5, [sp, 8]
    bl apply_rm_op
    ldr x6, [sp, 16]
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.vp4_err:
    add sp, sp, 32
    b .err_ret

    // ==== 2. General SSE + VEX table lookup ====
.general_tbl:
    adr x9, simd_tbl
.gt_loop:
    ldr x1, [x9]
    cbz x1, .try_shifts
    add x0, x21, x27            // base_mn
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .gt_found
    add x9, x9, 16
    b .gt_loop

.gt_found:
    ldr x10, [x9, 8]            // packed entry
    // Unpack: op=x10&255, store_op=(x10>>8)&255, map=(x10>>16)&7, pp=(x10>>20)&3
    // bit24=has_imm8, bit25=is_2op_vex, bit26=allow_256, bit27=vex_w, bit28=half_dst, bit29=half_src
    cbnz x27, .gt_vex

    // ---- 2a. Legacy SSE ----
    lsr x4, x10, 24
    and x4, x4, 1               // has_imm8
    add x5, x4, 2               // expect_n = has_imm8 ? 3 : 2
    cmp x22, x5
    b.ne .unhandled
    mov x11, 0                  // imm8
    cbz x4, .sse_noimm
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .unhandled
    str x10, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    and x11, x0, 255
.sse_noimm:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .sse_store
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x11, [sp]
    ldr x0, [sp, 16 + 104]
    lsr x1, x10, 20
    and x1, x1, 3
    bl set_mand_pp
    ldp x10, x11, [sp]
    ldr x0, [sp, 16 + 104]
    lsr x1, x10, 16
    and x1, x1, 7
    and x2, x10, 255
    bl set_legacy_op
    ldr x0, [sp, 16 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    ldp x10, x11, [sp], 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    tbz x10, 24, .sse_fin
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
.sse_fin:
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.sse_store:
    lsr x12, x10, 8
    and x12, x12, 255           // store_op
    cbz x12, .unhandled
    tbnz x10, 24, .unhandled
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_XMM
    b.ne .unhandled
    stp x10, x12, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x12, [sp]
    ldr x0, [sp, 16 + 104]
    lsr x1, x10, 20
    and x1, x1, 3
    bl set_mand_pp
    ldp x10, x12, [sp]
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    mov x2, x12
    bl set_legacy_op
    ldr x0, [sp, 16 + 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, 0
    bl apply_rm_op
    add sp, sp, 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

    // ---- 2b. VEX table encoding ----
.gt_vex:
    tbnz x10, 30, .unhandled    // SF_NOVEX: legacy-only (e.g. SHA-NI)
    // Special: 3-op vmovss / vmovsd xmm, xmm, xmm (op=0x10, pp=2|3, map=1)
    and x4, x10, 255
    cmp x4, 0x10
    b.ne .gt_v2
    lsr x5, x10, 20
    and x5, x5, 3
    cmp x5, 2
    b.lt .gt_v2
    cmp x22, 3
    b.ne .gt_v2
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x6, [x24, x86_enc.XO_KIND]
    ldr x7, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .gt_v2
    cmp x6, x86_enc.XOP_REG
    b.ne .gt_v2
    cmp x7, x86_enc.XOP_REG
    b.ne .gt_v2
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x6, [x24, x86_enc.XO_RCLS]
    ldr x7, [x25, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .gt_v2
    cmp x6, x86_enc.XR_XMM
    b.ne .gt_v2
    cmp x7, x86_enc.XR_XMM
    b.ne .gt_v2
    str x5, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x2, [sp], 16
    ldr x0, [sp, 104]
    mov x1, 1
    mov x3, 0
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x10
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x25, x86_enc.XO_RCLS]
    ldr x2, [x25, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.gt_v2:
    tbz x10, 25, .gt_v3         // is_2op_vex?
    // 2-op VEX (or 3-op with imm8)
    lsr x4, x10, 24
    and x4, x4, 1
    add x5, x4, 2
    cmp x22, x5
    b.ne .unhandled
    mov x11, 0                  // imm8
    cbz x4, .v2_noimm
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .unhandled
    str x10, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    and x11, x0, 255
.v2_noimm:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .v2_store
    ldr x5, [x23, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_XMM
    b.eq .v2_r_ok
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
.v2_r_ok:
    cmp x5, x86_enc.XR_YMM
    cset x12, eq                // is256
    // half_dst: if o1 is YMM and bit28 set -> is256 = 1
    tbz x10, 28, .v2_chk256
    ldr x6, [x24, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .v2_chk256
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_YMM
    b.ne .v2_chk256
    mov x12, 1
.v2_chk256:
    cbz x12, .v2_emit
    tbz x10, 26, .unhandled     // allow_256
.v2_emit:
    // expect_src = half_src ? XMM : (is256 ? YMM : XMM)
    mov x13, x86_enc.XR_XMM
    mov x14, x86_enc.XR_YMM
    cbz x12, .v2_esrc
    tbnz x10, 29, .v2_esrc      // half_src -> XMM
    mov x13, x14
.v2_esrc:
    stp x10, x11, [sp, -32]!
    stp x12, x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x11, [sp]
    ldp x12, x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    lsr x1, x10, 16
    and x1, x1, 7               // map
    lsr x2, x10, 20
    and x2, x2, 3               // pp
    mov x3, x12                 // L
    lsr x4, x10, 27
    and x4, x4, 1               // W
    mov x5, 0                   // vvvv
    bl set_vex
    ldp x10, x11, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    and x4, x10, 255
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    ldr x5, [sp, 24]            // expect_src
    bl apply_rm_op
    ldp x10, x11, [sp]
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    tbz x10, 24, .v2_fin
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
.v2_fin:
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.v2_store:
    lsr x12, x10, 8
    and x12, x12, 255
    cbz x12, .unhandled
    tbnz x10, 24, .unhandled
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_XMM
    b.eq .v2s_ok
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
    tbz x10, 26, .unhandled
.v2s_ok:
    cmp x5, x86_enc.XR_YMM
    cset x13, eq                // is256
    stp x10, x12, [sp, -32]!
    str x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x12, [sp]
    ldr x3, [sp, 16]
    ldr x0, [sp, 32 + 104]
    lsr x1, x10, 16
    and x1, x1, 7
    lsr x2, x10, 20
    and x2, x2, 3
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldp x10, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x12, [x0, x86_enc.ES_OP0]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, 0
    bl apply_rm_op
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.gt_v3:
    // 3-op VEX (or 4-op with imm8)
    lsr x4, x10, 24
    and x4, x4, 1
    add x5, x4, 3
    cmp x22, x5
    b.ne .unhandled
    ldr x5, [x23, x86_enc.XO_KIND]
    ldr x6, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x6, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x5, [x23, x86_enc.XO_RCLS]
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x5, x6
    b.ne .unhandled
    cmp x5, x86_enc.XR_XMM
    b.eq .v3_rok
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
    tbz x10, 26, .unhandled
.v3_rok:
    mov x11, 0
    cbz x4, .v3_emit
    ldr x6, [x26, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_IMM
    b.ne .unhandled
    str x10, [sp, -16]!
    ldr x0, [x26, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    and x11, x0, 255
.v3_emit:
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x11, [sp]
    ldr x0, [sp, 16 + 104]
    lsr x1, x10, 16
    and x1, x1, 7
    lsr x2, x10, 20
    and x2, x2, 3
    ldr x6, [x23, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_YMM
    cset x3, eq
    lsr x4, x10, 27
    and x4, x4, 1
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x10, x11, [sp]
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    and x4, x10, 255
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    ldr x5, [x23, x86_enc.XO_RCLS]
    bl apply_rm_op
    ldp x10, x11, [sp], 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    tbz x10, 24, .v3_fin
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
.v3_fin:
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

    // ==== 3. Packed Integer Shifts (SSE + VEX) ====
.try_shifts:
    adr x9, shift_tbl
.sh_loop:
    ldr x1, [x9]
    cbz x1, .try_gp_xmm
    add x0, x21, x27
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .sh_found
    add x9, x9, 16
    b .sh_loop

.sh_found:
    // [x9+8] = sh_reg_op(0..7) | sh_imm_op(8..15) | sh_imm_ext(16..18) | imm_only(24)
    ldr x10, [x9, 8]
    cbnz x27, .sh_vex
    // Legacy SSE shift: 2 ops, o0 = XMM
    cmp x22, 2
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .sh_sse_rm
    str x10, [sp, -16]!
    ldr x0, [x24, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    and x11, x0, 255
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    bl set_mand_pp
    ldp x10, x11, [sp]
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    lsr x2, x10, 8
    and x2, x2, 255
    bl set_legacy_op
    ldp x10, x11, [sp], 16
    ldr x0, [sp, 104]
    lsr x4, x10, 16
    and x4, x4, 7
    lsl x4, x4, 16
    str x4, [x0, x86_enc.ES_MODRM]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    str x11, [sp, -16]!
    bl x86_enc.es_apply_rm_reg
    ldr x11, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.sh_sse_rm:
    tbnz x10, 24, .unhandled    // imm_only
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    bl set_mand_pp
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    mov x1, 1
    and x2, x10, 255
    bl set_legacy_op
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.sh_vex:
    cmp x22, 3
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .unhandled
    cmp x4, x86_enc.XR_XMM
    b.eq .shv_ok
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
.shv_ok:
    ldr x6, [x25, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_IMM
    b.ne .sh_vex_rm
    str x10, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    and x11, x0, 255
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    ldr x5, [x23, x86_enc.XO_RNUM] // vvvv = o0!
    bl set_vex
    ldp x10, x11, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    lsr x4, x10, 8
    and x4, x4, 255
    str x4, [x0, x86_enc.ES_OP0]
    lsr x4, x10, 16
    and x4, x4, 7
    lsl x4, x4, 16
    str x4, [x0, x86_enc.ES_MODRM]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    str x11, [sp, -16]!
    bl x86_enc.es_apply_rm_reg
    ldr x11, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.sh_vex_rm:
    tbnz x10, 24, .unhandled
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    and x4, x10, 255
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

    // ==== 4. GP <-> XMM Conversions, Masks, Extract/Insert, movd/movq ====
.try_gp_xmm:
    // 4a. cvtsi2ss (pp=2) / cvtsi2sd (pp=3)
    add x0, x21, x27
    adr x1, s_cvtsi2ss
    bl sys.streq
    mov x11, 2
    cbnz x0, .do_cvtsi
    add x0, x21, x27
    adr x1, s_cvtsi2sd
    bl sys.streq
    mov x11, 3
    cbz x0, .try_cvt2si
.do_cvtsi:
    add x4, x27, 2              // expect 2 (SSE) or 3 (VEX)
    cmp x22, x4
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x12, x24                // src = o1 (SSE) or o2 (VEX)
    cbz x27, .cvtsi_src
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x12, x25
.cvtsi_src:
    // gsz = reg_size or mem size_hint (default 4)
    ldr x4, [x12, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .cvtsi_m
    ldr x0, [x12, x86_enc.XO_RCLS]
    stp x11, x12, [sp, -16]!
    bl x86_enc.is_gp
    cbz x0, .cvtsi_unh_pop
    ldr x12, [sp, 8]
    ldr x0, [x12, x86_enc.XO_RCLS]
    bl x86_enc.reg_size
    ldp x11, x12, [sp], 16
    mov x13, x0
    b .cvtsi_sz
.cvtsi_unh_pop:
    add sp, sp, 16
    b .unhandled
.cvtsi_m:
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    ldr x13, [x12, x86_enc.XO_SZHINT]
    mov x4, 4
    cmp x13, 0
    csel x13, x4, x13, eq
.cvtsi_sz:
    cmp x13, 4
    b.eq .cvtsi_emit
    cmp x13, 8
    b.ne .unhandled
    cmp x20, 64
    b.ne .unhandled
.cvtsi_emit:
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    cbz x27, .cvtsi_leg
    mov x1, 1
    mov x2, x11
    mov x3, 0
    cmp x13, 8
    cset x4, eq
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x2a
    str x4, [x0, x86_enc.ES_OP0]
    b .cvtsi_op
.cvtsi_leg:
    mov x1, x11
    bl set_mand_pp
    ldr x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    cmp x13, 8
    b.ne .cvtsi_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.cvtsi_nw:
    mov x1, 1
    mov x2, 0x2a
    bl set_legacy_op
.cvtsi_op:
    ldr x0, [sp, 32 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    ldr x1, [sp, 8]             // src
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, -1                  // any GP
    bl apply_rm_op
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.try_cvt2si:
    // 4b. cvttss2si (pp=2,op=2c), cvttsd2si (pp=3,op=2c), cvtss2si (pp=2,op=2d), cvtsd2si (pp=3,op=2d)
    cmp x22, 2
    b.ne .try_pextr
    add x0, x21, x27
    adr x1, s_cvttss2si
    bl sys.streq
    mov x11, 2
    mov x12, 0x2c
    cbnz x0, .do_cvt2si
    add x0, x21, x27
    adr x1, s_cvttsd2si
    bl sys.streq
    mov x11, 3
    mov x12, 0x2c
    cbnz x0, .do_cvt2si
    add x0, x21, x27
    adr x1, s_cvtss2si
    bl sys.streq
    mov x11, 2
    mov x12, 0x2d
    cbnz x0, .do_cvt2si
    add x0, x21, x27
    adr x1, s_cvtsd2si
    bl sys.streq
    mov x11, 3
    mov x12, 0x2d
    cbz x0, .try_msk
.do_cvt2si:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    stp x11, x12, [sp, -32]!
    ldr x0, [x23, x86_enc.XO_RCLS]
    bl x86_enc.is_gp
    cbz x0, .c2s_unh
    ldr x0, [x23, x86_enc.XO_RCLS]
    bl x86_enc.reg_size
    cmp x0, 4
    b.eq .c2s_ok
    cmp x0, 8
    b.ne .c2s_unh
    cmp x20, 64
    b.ne .c2s_unh
.c2s_ok:
    str x0, [sp, 16]            // gsz
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    cbz x27, .c2s_leg
    mov x1, 1
    mov x2, x11
    mov x3, 0
    cmp x13, 8
    cset x4, eq
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x12, [x0, x86_enc.ES_OP0]
    b .c2s_op
.c2s_leg:
    mov x1, x11
    bl set_mand_pp
    ldp x11, x12, [sp]
    ldr x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    cmp x13, 8
    b.ne .c2s_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.c2s_nw:
    mov x1, 1
    mov x2, x12
    bl set_legacy_op
.c2s_op:
    ldr x0, [sp, 32 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, x86_enc.XR_XMM
    bl apply_rm_op
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.c2s_unh:
    add sp, sp, 32
    b .unhandled

.try_msk:
    // 4c. pmovmskb (pp=1,op=D7), movmskps (pp=0,op=50), movmskpd (pp=1,op=50)
    add x0, x21, x27
    adr x1, s_pmovmskb
    bl sys.streq
    mov x11, 1
    mov x12, 0xd7
    cbnz x0, .do_msk
    add x0, x21, x27
    adr x1, s_movmskps
    bl sys.streq
    mov x11, 0
    mov x12, 0x50
    cbnz x0, .do_msk
    add x0, x21, x27
    adr x1, s_movmskpd
    bl sys.streq
    mov x11, 1
    mov x12, 0x50
    cbz x0, .try_movdq
.do_msk:
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.eq .msk_rok
    cbz x27, .unhandled
    cmp x6, x86_enc.XR_YMM
    b.ne .unhandled
.msk_rok:
    stp x11, x12, [sp, -16]!
    ldr x0, [x23, x86_enc.XO_RCLS]
    bl x86_enc.is_gp
    cbz x0, .msk_unh
    ldr x0, [x23, x86_enc.XO_RCLS]
    bl x86_enc.reg_size
    cmp x0, 4
    b.eq .msk_go
    cmp x0, 8
    b.ne .msk_unh
    cmp x20, 64
    b.ne .msk_unh
.msk_go:
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 16 + 104]
    cbz x27, .msk_leg
    mov x1, 1
    mov x2, x11
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x12, [x0, x86_enc.ES_OP0]
    b .msk_op
.msk_leg:
    mov x1, x11
    bl set_mand_pp
    ldp x11, x12, [sp]
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    mov x2, x12
    bl set_legacy_op
.msk_op:
    add sp, sp, 16
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.msk_unh:
    add sp, sp, 16
    b .unhandled

.try_movdq:
    // 4d. movd / movq / vmovd / vmovq (2 ops)
    mov x11, 0                  // is_q
    add x0, x21, x27
    adr x1, s_movd
    bl sys.streq
    cbnz x0, .do_movdq
    mov x11, 1
    add x0, x21, x27
    adr x1, s_movq
    bl sys.streq
    cbz x0, .try_pextr
.do_movdq:
    // Case 1: movq xmm, xmm -> F3 0F 7E / VEX.128.F3.0F 7E
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cbz x11, .mdq_c2
    cmp x4, x86_enc.XOP_REG
    b.ne .mdq_c2
    cmp x5, x86_enc.XOP_REG
    b.ne .mdq_c2
    ldr x6, [x23, x86_enc.XO_RCLS]
    ldr x7, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.ne .mdq_c2
    cmp x7, x86_enc.XR_XMM
    b.ne .mdq_c2
    ldr x0, [sp, 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 104]
    cbz x27, .mdq1_leg
    mov x1, 1
    mov x2, 2
    mov x3, 0
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x7e
    str x4, [x0, x86_enc.ES_OP0]
    b .mdq1_op
.mdq1_leg:
    mov x1, 2
    bl set_mand_pp
    ldr x0, [sp, 104]
    mov x1, 1
    mov x2, 0x7e
    bl set_legacy_op
.mdq1_op:
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.mdq_c2:
    // Case 2: movd/q xmm, r/m32|64 (op=0x6E), Case 3: movd/q r/m32|64, xmm (op=0x7E)
    mov x12, 0x6e               // op
    mov x13, x23                // xmm_op
    mov x14, x24                // rm_op
    cmp x4, x86_enc.XOP_REG
    b.ne .mdq_c3
    ldr x6, [x23, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.eq .mdq_chk_rm
.mdq_c3:
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.ne .unhandled
    mov x12, 0x7e
    mov x13, x24
    mov x14, x23
.mdq_chk_rm:
    mov x15, x86_enc.XR_GP32
    mov x6, x86_enc.XR_GP64
    cbz x11, .mdq_es
    mov x15, x6
.mdq_es:
    stp x11, x12, [sp, -32]!
    stp x13, x14, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x27, .mdq_leg
    mov x1, 1
    mov x2, 1
    mov x3, 0
    mov x4, x11
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x12, [x0, x86_enc.ES_OP0]
    b .mdq_app
.mdq_leg:
    mov x1, 1
    bl set_mand_pp
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x11, .mdq_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.mdq_nw:
    mov x1, 1
    mov x2, x12
    bl set_legacy_op
.mdq_app:
    ldp x13, x14, [sp, 16]
    ldr x0, [sp, 32 + 104]
    ldr x1, [x13, x86_enc.XO_RCLS]
    ldr x2, [x13, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x11, x12, [sp]
    ldp x13, x14, [sp, 16]
    mov x5, x86_enc.XR_GP32
    mov x6, x86_enc.XR_GP64
    cmp x11, 0
    csel x5, x6, x5, ne
    mov x0, x19
    mov x1, x14
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    bl apply_rm_op
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.try_pextr:
    // 4e. pextrb(0x14)/pextrw(0x15)/pextrd(0x16,w=0)/pextrq(0x16,w=1) (3 ops)
    cmp x22, 3
    b.ne .try_pinsr
    add x0, x21, x27
    adr x1, s_pextrb
    bl sys.streq
    mov x11, 0x14
    mov x12, 0
    cbnz x0, .do_pextr
    add x0, x21, x27
    adr x1, s_pextrw
    bl sys.streq
    mov x11, 0x15
    mov x12, 0
    cbnz x0, .do_pextr
    add x0, x21, x27
    adr x1, s_pextrd
    bl sys.streq
    mov x11, 0x16
    mov x12, 0
    cbnz x0, .do_pextr
    add x0, x21, x27
    adr x1, s_pextrq
    bl sys.streq
    mov x11, 0x16
    mov x12, 1
    cbz x0, .try_pinsr
.do_pextr:
    ldr x4, [x24, x86_enc.XO_KIND]
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_IMM
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    stp x11, x12, [sp, -32]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .px_err
    and x0, x0, 255
    str x0, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x27, .px_leg
    mov x1, 3
    mov x2, 1
    mov x3, 0
    mov x4, x12
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    b .px_app
.px_leg:
    mov x1, 1
    bl set_mand_pp
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x12, .px_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.px_nw:
    mov x1, 3
    mov x2, x11
    bl set_legacy_op
.px_app:
    ldr x0, [sp, 32 + 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, -1
    bl apply_rm_op
    ldr x6, [sp, 16]
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.px_err:
    add sp, sp, 32
    b .err_ret

.try_pinsr:
    // 4f. pinsrb(map=3,op=0x20), pinsrw(map=1,op=0xC4), pinsrd(map=3,op=0x22,w=0), pinsrq(map=3,op=0x22,w=1)
    add x4, x27, 3              // expect 3 (SSE) or 4 (VEX)
    cmp x22, x4
    b.ne .unhandled
    add x0, x21, x27
    adr x1, s_pinsrb
    bl sys.streq
    mov x11, 0x20
    mov x12, 3                  // map | (is_q<<8)
    cbnz x0, .do_pinsr
    add x0, x21, x27
    adr x1, s_pinsrw
    bl sys.streq
    mov x11, 0xc4
    mov x12, 1
    cbnz x0, .do_pinsr
    add x0, x21, x27
    adr x1, s_pinsrd
    bl sys.streq
    mov x11, 0x22
    mov x12, 3
    cbnz x0, .do_pinsr
    add x0, x21, x27
    adr x1, s_pinsrq
    bl sys.streq
    mov x11, 0x22
    mov x12, 0x103
    cbz x0, .unhandled
.do_pinsr:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x13, x24                // src = o1 (SSE) or o2 (VEX)
    mov x14, x25                // iop = o2 (SSE) or o3 (VEX)
    cbz x27, .pi_chk
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x13, x25
    mov x14, x26
.pi_chk:
    ldr x4, [x14, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_IMM
    b.ne .unhandled
    stp x11, x12, [sp, -32]!
    stp x13, x14, [sp, 16]
    ldr x0, [x14, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .pi_err
    and x0, x0, 255
    str x0, [sp, 24]            // reuse iop slot for imm8
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x27, .pi_leg
    and x1, x12, 7              // map
    mov x2, 1
    mov x3, 0
    lsr x4, x12, 8              // is_q
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    b .pi_app
.pi_leg:
    mov x1, 1
    bl set_mand_pp
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    tbz x12, 8, .pi_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.pi_nw:
    and x1, x12, 7
    mov x2, x11
    bl set_legacy_op
.pi_app:
    ldr x0, [sp, 32 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    ldr x1, [sp, 16]            // src
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, -1
    bl apply_rm_op
    ldr x6, [sp, 24]            // imm8
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.pi_err:
    add sp, sp, 32
    b .err_ret

.unhandled:
    mov x0, 0
    mov x1, 0
    b .ret
.err_ret:
    mov x0, 1
    mov x1, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// ============================================================================
// x86-64 SSE2..SSE4.1 & VEX AVX/AVX2/FMA3 Disassembler
// ============================================================================
// Helper: out_vreg(x0=is_ymm[0|1], x1=idx)
out_vreg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    mov w2, 'x'
    mov w3, 'y'
    cmp x0, 0
    csel w0, w3, w2, ne
    bl sys.out_push_byte
    adr x0, s_mm
    bl sys.out_cstr
    mov x0, x19
    bl sys.out_dec
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// disasm_simd_op(x0=Dec*, x1=map, x2=pp, x3=op, x4=is_vex) -> x0=ok(1/0)
disasm_simd_op:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // Dec*
    mov x20, x1                 // map
    mov x21, x2                 // pp
    mov x22, x3                 // op
    mov x23, x4                 // is_vex

    ldr x24, [x19, x86_dis.DC_PFX]
    // vex_l = is_vex && ((DC_PFX>>36)&1)
    mov x25, 0
    cbz x23, .d_nl
    lsr x25, x24, 36
    and x25, x25, 1             // is_ymm (0 or 1)
.d_nl:
    mov x26, 16
    mov x5, 32
    cmp x25, 0
    csel x26, x5, x26, ne       // vsz (16 or 32)
    lsr x27, x24, 40
    and x27, x27, 15            // vvvv

    // ---- VEX-only specials ----
    cbz x23, .d_shifts
    // vzeroupper / vzeroall: map=1, pp=0, op=0x77
    cmp x20, 1
    b.ne .d_fma
    cbnz x21, .d_fma
    cmp x22, 0x77
    b.ne .d_fma
    adr x0, s_vzeroupper
    adr x1, s_vzeroall
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .d_ok

.d_fma:
    // FMA3: map=2, pp=1, op in 98..9F / A8..AF / B8..BF
    cmp x20, 2
    b.ne .d_vpermq
    cmp x21, 1
    b.ne .d_vpermq
    and x4, x22, 0xf8
    cmp x4, 0x98
    b.eq .d_fma_go
    cmp x4, 0xa8
    b.eq .d_fma_go
    cmp x4, 0xb8
    b.ne .d_bcast
.d_fma_go:
    and x5, x22, 1              // is_sc
    mov x1, x26
    mov x6, 16
    cmp x5, 0
    csel x1, x6, x1, ne
    mov x0, x19
    mov x2, 2                   // is_xmm_rm=1
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!      // reg, rm_str
    adr x0, s_vf
    bl sys.out_cstr
    and x4, x22, 7
    cmp x4, 4
    b.lt .df_nn
    mov w0, 'n'
    bl sys.out_push_byte
.df_nn:
    mov w0, 'm'
    bl sys.out_push_byte
    adr x0, s_add
    adr x1, s_sub
    tst x22, 2
    csel x0, x1, x0, ne
    bl sys.out_cstr
    adr x0, s_132
    cmp x22, 0xa0
    b.lt .df_o
    adr x0, s_213
    cmp x22, 0xb0
    b.lt .df_o
    adr x0, s_231
.df_o:
    bl sys.out_cstr
    lsr x4, x24, 37
    and x4, x4, 1               // vex_w
    and x5, x22, 1              // is_sc
    mov w0, 'p'
    mov w1, 's'
    cmp x5, 0
    csel w0, w1, w0, ne
    bl sys.out_push_byte
    mov w0, 's'
    mov w1, 'd'
    cmp x4, 0
    csel w0, w1, w0, ne
    bl sys.out_push_byte
    mov w0, ' '
    bl sys.out_push_byte
    and x5, x22, 1
    mov x4, x25
    cmp x5, 0
    csel x4, xzr, x4, ne        // vr = is_sc ? 0(xmm) : is_ymm
    str x4, [sp, -16]!
    ldr x1, [sp, 16]            // reg
    mov x0, x4
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    mov x1, x27                 // vvvv
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .d_ok

.d_bcast:
    // Broadcasts: map=2, pp=1, op=18/19/78/79/58/59
    adr x4, s_vbroadcastss
    cmp x22, 0x18
    b.eq .dbc_go
    adr x4, s_vbroadcastsd
    cmp x22, 0x19
    b.eq .dbc_go
    adr x4, s_vpbroadcastb
    cmp x22, 0x78
    b.eq .dbc_go
    adr x4, s_vpbroadcastw
    cmp x22, 0x79
    b.eq .dbc_go
    adr x4, s_vpbroadcastd
    cmp x22, 0x58
    b.eq .dbc_go
    adr x4, s_vpbroadcastq
    cmp x22, 0x59
    b.eq .dbc_go
    // vpermd: map=2, pp=1, op=0x36, L=1
    cmp x22, 0x36
    b.ne .d_shifts
    cbz x25, .d_shifts
    mov x0, x19
    mov x1, 32
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_vpermd
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 1
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, 1
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .d_ok
.dbc_go:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    mov x0, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .d_ok

.d_vpermq:
    cmp x20, 3
    b.ne .d_shifts
    cmp x21, 1
    b.ne .d_shifts
    cbz x25, .d_shifts
    // vpermq: op=0x00, W=1
    cbnz x22, .d_vp2
    tbz x24, 37, .d_shifts
    mov x0, x19
    mov x1, 32
    mov x2, 2
    mov x3, 1
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop2_fail
    str x0, [sp, -16]!
    adr x0, s_vpermq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 1
    ldr x1, [sp, 16]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_hex
    add sp, sp, 16
    b .d_ok
.d_vp2:
    // vperm2f128(06), vperm2i128(46), vinserti128(38)
    adr x4, s_vperm2f128
    mov x5, 32
    cmp x22, 0x06
    b.eq .dvp2_go
    adr x4, s_vperm2i128
    cmp x22, 0x46
    b.eq .dvp2_go
    adr x4, s_vinserti128
    mov x5, 16
    cmp x22, 0x38
    b.eq .dvp2_go
    // vextractf128(19), vextracti128(39)
    adr x4, s_vextractf128
    cmp x22, 0x19
    b.eq .dvex_go
    adr x4, s_vextracti128
    cmp x22, 0x39
    b.ne .d_shifts
.dvex_go:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 1
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop4_fail
    str x0, [sp, 24]
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, 1
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok
.dvp2_go:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x5
    mov x2, 2
    mov x3, 1
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop4_fail
    str x0, [sp, 24]
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 1
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, 1
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok

    // ---- Packed Shifts imm8 (map=1, pp=1, op=71/72/73) ----
.d_shifts:
    cmp x20, 1
    b.ne .d_pextr
    cmp x21, 1
    b.ne .d_cvt
    cmp x22, 0x71
    b.lt .d_sh_rm
    cmp x22, 0x73
    b.gt .d_sh_rm
    mov x0, x19
    mov x1, x26
    mov x2, 2
    mov x3, 1
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop2_fail
    ldr x4, [sp]
    and x4, x4, 7               // ext
    mov x5, 0
    cmp x22, 0x71
    b.ne .dsh_72
    adr x5, s_psrlw
    cmp x4, 2
    b.eq .dsh_got
    adr x5, s_psraw
    cmp x4, 4
    b.eq .dsh_got
    adr x5, s_psllw
    cmp x4, 6
    b.eq .dsh_got
    b .d_pop2_fail
.dsh_72:
    cmp x22, 0x72
    b.ne .dsh_73
    adr x5, s_psrld
    cmp x4, 2
    b.eq .dsh_got
    adr x5, s_psrad
    cmp x4, 4
    b.eq .dsh_got
    adr x5, s_pslld
    cmp x4, 6
    b.eq .dsh_got
    b .d_pop2_fail
.dsh_73:
    adr x5, s_psrlq
    cmp x4, 2
    b.eq .dsh_got
    adr x5, s_psrldq
    cmp x4, 3
    b.eq .dsh_got
    adr x5, s_psllq
    cmp x4, 6
    b.eq .dsh_got
    adr x5, s_pslldq
    cmp x4, 7
    b.ne .d_pop2_fail
.dsh_got:
    stp x0, x5, [sp, -16]!
    cbz x23, .dsh_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dsh_nv:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    cbz x23, .dsh_rm
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dsh_rm:
    ldr x0, [sp, 24]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_hex
    add sp, sp, 16
    b .d_ok

.d_sh_rm:
    // Packed shifts by xmm/m count: map=1, pp=1, op=D1/D2/D3/E1/E2/F1/F2/F3
    adr x4, s_psrlw
    cmp x22, 0xd1
    b.eq .dshr_go
    adr x4, s_psrld
    cmp x22, 0xd2
    b.eq .dshr_go
    adr x4, s_psrlq
    cmp x22, 0xd3
    b.eq .dshr_go
    adr x4, s_psraw
    cmp x22, 0xe1
    b.eq .dshr_go
    adr x4, s_psrad
    cmp x22, 0xe2
    b.eq .dshr_go
    adr x4, s_psllw
    cmp x22, 0xf1
    b.eq .dshr_go
    adr x4, s_pslld
    cmp x22, 0xf2
    b.eq .dshr_go
    adr x4, s_psllq
    cmp x22, 0xf3
    b.ne .d_msk
.dshr_go:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    cbz x23, .dshr_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dshr_nv:
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    cbz x23, .dshr_rm
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dshr_rm:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok

    // ---- GP <-> XMM conversions: map=1, pp=2|3, op=2A/2C/2D ----
.d_cvt:
    cmp x21, 2
    b.lt .d_msk
    cmp x22, 0x2a
    b.eq .d_cvtsi
    cmp x22, 0x2c
    b.eq .d_cvt2si
    cmp x22, 0x2d
    b.ne .d_movq_f3
.d_cvt2si:
    mov x4, 0
    cbz x23, .dc2_rw
    lsr x4, x24, 37
    and x4, x4, 1
    b .dc2_sz
.dc2_rw:
    lsr x4, x24, 11
    and x4, x4, 1
.dc2_sz:
    mov x5, 4
    mov x6, 8
    cmp x4, 0
    csel x5, x6, x5, ne         // gsz
    str x5, [sp, -16]!
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x5, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x5, [sp, 16]
    cbz x23, .dc2_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dc2_nv:
    cmp x22, 0x2c
    b.ne .dc2_nt
    adr x0, s_cvttss2si
    adr x1, s_cvttsd2si
    b .dc2_sel
.dc2_nt:
    adr x0, s_cvtss2si
    adr x1, s_cvtsd2si
.dc2_sel:
    cmp x21, 3
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 16]            // gsz
    ldr x1, [sp]                // reg
    mov x2, 1
    bl x86_dis.gp_name
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok

.d_cvtsi:
    mov x4, 0
    cbz x23, .dcs_rw
    lsr x4, x24, 37
    and x4, x4, 1
    b .dcs_sz
.dcs_rw:
    lsr x4, x24, 11
    and x4, x4, 1
.dcs_sz:
    mov x5, 4
    mov x6, 8
    cmp x4, 0
    csel x5, x6, x5, ne
    mov x0, x19
    mov x1, x5
    mov x2, 1                   // show_sz=1, is_xmm_rm=0
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    cbz x23, .dcs_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dcs_nv:
    adr x0, s_cvtsi2ss
    adr x1, s_cvtsi2sd
    cmp x21, 3
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    cbz x23, .dcs_rm
    mov x0, 0
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dcs_rm:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok

.d_movq_f3:
    // F3 0F 7E: movq xmm, xmm/m64
    cmp x21, 2
    b.ne .d_tbl
    cmp x22, 0x7e
    b.ne .d_tbl
    mov x0, x19
    mov x1, 8
    mov x2, 2                   // is_xmm_rm=1
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    cbz x23, .dmqf_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dmqf_nv:
    adr x0, s_movq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok

    // ---- pmovmskb / movmskps / movmskpd / movd / movq / pinsrw (map=1, pp=0|1) ----
.d_msk:
    cmp x21, 1
    b.gt .d_tbl
    adr x4, s_pmovmskb
    cmp x21, 1
    b.ne .d_msk50
    cmp x22, 0xd7
    b.eq .d_msk_go
.d_msk50:
    cmp x22, 0x50
    b.ne .d_movdq
    adr x4, s_movmskps
    adr x5, s_movmskpd
    cmp x21, 1
    csel x4, x5, x4, eq
.d_msk_go:
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x26
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    cbz x23, .dmsk_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dmsk_nv:
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 4
    ldr x1, [sp]
    mov x2, 1
    bl x86_dis.gp_name
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok

.d_movdq:
    cmp x21, 1
    b.ne .d_tbl
    cmp x22, 0x6e
    b.eq .d_mdq_go
    cmp x22, 0x7e
    b.eq .d_mdq_go
    cmp x22, 0xc4
    b.eq .d_pinsr_go
    b .d_tbl
.d_mdq_go:
    mov x4, 0
    cbz x23, .dmd_rw
    lsr x4, x24, 37
    and x4, x4, 1
    b .dmd_sz
.dmd_rw:
    lsr x4, x24, 11
    and x4, x4, 1
.dmd_sz:
    mov x5, 4
    mov x6, 8
    cmp x4, 0
    csel x5, x6, x5, ne
    str x5, [sp, -16]!
    mov x0, x19
    mov x1, x5
    mov x2, 0                   // GP r/m
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x5, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x5, [sp, 16]
    cbz x23, .dmd_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dmd_nv:
    adr x0, s_movd
    adr x1, s_movq
    ldr x5, [sp, 16]
    cmp x5, 8
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    cmp x22, 0x6e
    b.ne .dmd_st
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok
.dmd_st:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    add sp, sp, 32
    b .d_ok

    // ---- pextrb/w/d/q & pinsrb/w/d/q (map=3, pp=1) ----
.d_pextr:
    cmp x20, 3
    b.ne .d_tbl
    cmp x21, 1
    b.ne .d_tbl
    cmp x22, 0x14
    b.lt .d_pinsr_chk
    cmp x22, 0x16
    b.gt .d_pinsr_chk
    mov x4, 0
    cmp x22, 0x16
    b.ne .dpx_sz
    cbz x23, .dpx_rw
    lsr x4, x24, 37
    and x4, x4, 1
    b .dpx_sz
.dpx_rw:
    lsr x4, x24, 11
    and x4, x4, 1
.dpx_sz:
    mov x5, 4
    mov x6, 8
    cmp x4, 0
    csel x5, x6, x5, ne
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x5
    mov x2, 0
    mov x3, 1
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop4_fail
    str x0, [sp, 24]
    cbz x23, .dpx_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dpx_nv:
    adr x0, s_pextrb
    cmp x22, 0x14
    b.eq .dpx_nm
    adr x0, s_pextrw
    cmp x22, 0x15
    b.eq .dpx_nm
    adr x0, s_pextrd
    adr x1, s_pextrq
    ldr x4, [sp, 16]
    cmp x4, 0
    csel x0, x1, x0, ne
.dpx_nm:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok

.d_pinsr_chk:
    cmp x22, 0x20
    b.eq .d_pinsr_go
    cmp x22, 0x22
    b.ne .d_tbl
.d_pinsr_go:
    mov x4, 0
    cmp x22, 0x22
    b.ne .dpi_sz
    cbz x23, .dpi_rw
    lsr x4, x24, 37
    and x4, x4, 1
    b .dpi_sz
.dpi_rw:
    lsr x4, x24, 11
    and x4, x4, 1
.dpi_sz:
    mov x5, 4
    mov x6, 8
    cmp x4, 0
    csel x5, x6, x5, ne
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x5
    mov x2, 0
    mov x3, 1
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop4_fail
    str x0, [sp, 24]
    cbz x23, .dpi_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dpi_nv:
    adr x0, s_pinsrw
    cmp x22, 0xc4
    b.eq .dpi_nm
    adr x0, s_pinsrb
    cmp x22, 0x20
    b.eq .dpi_nm
    adr x0, s_pinsrd
    adr x1, s_pinsrq
    ldr x4, [sp, 16]
    cmp x4, 0
    csel x0, x1, x0, ne
.dpi_nm:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    cbz x23, .dpi_rm
    mov x0, 0
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dpi_rm:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok

    // ---- General SSE / VEX Disassembly Table Scan (reuses simd_tbl!) ----
.d_tbl:
    adr x9, simd_tbl
.dt_loop:
    ldr x1, [x9]
    cbz x1, .d_fail
    ldr x10, [x9, 8]
    // Check map & pp
    lsr x4, x10, 16
    and x4, x4, 7
    cmp x4, x20
    b.ne .dt_nx
    lsr x4, x10, 20
    and x4, x4, 3
    cmp x4, x21
    b.ne .dt_nx
    // Skip movhlps / movlhps duplicates during scan (disambiguated via mod==3 on movlps/movhps)
    adr x5, s_movhlps
    cmp x1, x5
    b.eq .dt_nx
    adr x5, s_movlhps
    cmp x1, x5
    b.eq .dt_nx
    // Check load op or store_op
    and x4, x10, 255
    mov x11, 0                  // is_store
    cmp x4, x22
    b.eq .dt_hit
    lsr x4, x10, 8
    and x4, x4, 255
    cbz x4, .dt_nx
    cmp x4, x22
    b.ne .dt_nx
    mov x11, 1
    b .dt_hit
.dt_nx:
    add x9, x9, 16
    b .dt_loop

.dt_hit:
    // x1 = name, x10 = packed, x11 = is_store
    // Peek mod_is_reg before decode_modrm_str
    mov x12, 0                  // mod_is_reg
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .dt_dec
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    lsr w6, w6, 6
    cmp w6, 3
    cset x12, eq
.dt_dec:
    // rm_sz = half_src ? 16 : vsz
    mov x4, x26
    mov x5, 16
    tbz x10, 29, .dt_rsz
    mov x4, x5
.dt_rsz:
    // trail = has_imm8 ? 1 : 0
    lsr x3, x10, 24
    and x3, x3, 1
    stp x1, x10, [sp, -48]!
    stp x11, x12, [sp, 16]
    mov x0, x19
    mov x1, x4
    mov x2, 2                   // is_xmm_rm=1
    bl x86_dis.decode_modrm_str
    cbz x0, .dt_fail
    stp x1, x2, [sp, 32]        // reg, rm_str
    ldr x10, [sp, 8]
    mov x6, 0                   // imm
    tbz x10, 24, .dt_fmt
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .dt_fail
    mov x6, x0
.dt_fmt:
    str x6, [sp, -16]!          // [sp]=imm, +16=name, +24=packed, +32=is_store, +40=mod_is_reg, +48=reg, +56=rm_str
    // Disambiguate movlps/movhps with mod==3 -> movhlps/movlhps
    ldr x4, [sp, 16]            // name
    ldr x12, [sp, 40]           // mod_is_reg
    cbz x12, .dt_nm_ok
    cmp x20, 1
    b.ne .dt_nm_ok
    cbnz x21, .dt_nm_ok
    adr x5, s_movhlps
    cmp x22, 0x12
    csel x4, x5, x4, eq
    adr x5, s_movlhps
    cmp x22, 0x16
    csel x4, x5, x4, eq
.dt_nm_ok:
    str x4, [sp, 16]
    cbz x23, .dt_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dt_nv:
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x10, [sp, 24]
    ldr x11, [sp, 32]           // is_store
    cbnz x11, .dt_out_store
    // dst_is_ymm = half_dst ? 0 : is_ymm
    mov x0, x25
    tbz x10, 28, .dt_dv
    mov x0, 0
.dt_dv:
    ldr x1, [sp, 48]            // reg
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    // Emit vvvv if: (is_vex && !is_2op) OR (is_vex && op==0x10 && pp>=2 && mod_is_reg)
    cbz x23, .dt_out_rm
    ldr x10, [sp, 24]
    tbz x10, 25, .dt_out_vv
    cmp x22, 0x10
    b.ne .dt_out_rm
    cmp x21, 2
    b.lt .dt_out_rm
    ldr x12, [sp, 40]
    cbz x12, .dt_out_rm
    mov x0, 0                   // xmm
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    b .dt_out_rm
.dt_out_vv:
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dt_out_rm:
    ldr x0, [sp, 56]
    bl sys.out_cstr
    ldr x10, [sp, 24]
    tbz x10, 24, .dt_done
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp]
    bl sys.out_hex
.dt_done:
    add sp, sp, 64
    b .d_ok
.dt_out_store:
    ldr x0, [sp, 56]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    ldr x1, [sp, 48]
    bl out_vreg
    add sp, sp, 64
    b .d_ok
.dt_fail:
    add sp, sp, 48
    b .d_fail

.d_pop4_fail:
    add sp, sp, 32
    b .d_fail
.d_pop2_fail:
    add sp, sp, 16
.d_fail:
    mov x0, 0
    b .d_ret
.d_ok:
    mov x0, 1
.d_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// ============================================================================
// Tables & Strings
// ============================================================================
t_pp_pfx: byte 0x00, 0x66, 0xf3, 0xf2

s_cm:           byte ", ",0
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

// Flags helper constants for simd_tbl
SF_IMM8  = 1 << 24
SF_2OP   = 1 << 25
SF_256   = 1 << 26
SF_W     = 1 << 27
SF_HDST  = 1 << 28
SF_HSRC  = 1 << 29
SF_NOVEX = 1 << 30

align 8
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
    qword s_movss,     0x10 | (0x11<<8) | (1<<16) | (2<<20) | SF_2OP
    qword s_movsd,     0x10 | (0x11<<8) | (1<<16) | (3<<20) | SF_2OP
    qword s_movhlps,   0x12 | (1<<16) | (0<<20)
    qword s_movlhps,   0x16 | (1<<16) | (0<<20)
    qword s_movlps,    0x12 | (0x13<<8) | (1<<16) | (0<<20)
    qword s_movlpd,    0x12 | (0x13<<8) | (1<<16) | (1<<20)
    qword s_movhps,    0x16 | (0x17<<8) | (1<<16) | (0<<20)
    qword s_movhpd,    0x16 | (0x17<<8) | (1<<16) | (1<<20)
    // Packed & Scalar FP ALU
    qword s_addps,     0x58 | (1<<16) | (0<<20) | SF_256
    qword s_addpd,     0x58 | (1<<16) | (1<<20) | SF_256
    qword s_addss,     0x58 | (1<<16) | (2<<20)
    qword s_addsd,     0x58 | (1<<16) | (3<<20)
    qword s_subps,     0x5c | (1<<16) | (0<<20) | SF_256
    qword s_subpd,     0x5c | (1<<16) | (1<<20) | SF_256
    qword s_subss,     0x5c | (1<<16) | (2<<20)
    qword s_subsd,     0x5c | (1<<16) | (3<<20)
    qword s_mulps,     0x59 | (1<<16) | (0<<20) | SF_256
    qword s_mulpd,     0x59 | (1<<16) | (1<<20) | SF_256
    qword s_mulss,     0x59 | (1<<16) | (2<<20)
    qword s_mulsd,     0x59 | (1<<16) | (3<<20)
    qword s_divps,     0x5e | (1<<16) | (0<<20) | SF_256
    qword s_divpd,     0x5e | (1<<16) | (1<<20) | SF_256
    qword s_divss,     0x5e | (1<<16) | (2<<20)
    qword s_divsd,     0x5e | (1<<16) | (3<<20)
    qword s_minps,     0x5d | (1<<16) | (0<<20) | SF_256
    qword s_minpd,     0x5d | (1<<16) | (1<<20) | SF_256
    qword s_minss,     0x5d | (1<<16) | (2<<20)
    qword s_minsd,     0x5d | (1<<16) | (3<<20)
    qword s_maxps,     0x5f | (1<<16) | (0<<20) | SF_256
    qword s_maxpd,     0x5f | (1<<16) | (1<<20) | SF_256
    qword s_maxss,     0x5f | (1<<16) | (2<<20)
    qword s_maxsd,     0x5f | (1<<16) | (3<<20)
    qword s_sqrtps,    0x51 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_sqrtpd,    0x51 | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_sqrtss,    0x51 | (1<<16) | (2<<20)
    qword s_sqrtsd,    0x51 | (1<<16) | (3<<20)
    qword s_rsqrtps,   0x52 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_rsqrtss,   0x52 | (1<<16) | (2<<20)
    qword s_rcpps,     0x53 | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_rcpss,     0x53 | (1<<16) | (2<<20)
    qword s_andps,     0x54 | (1<<16) | (0<<20) | SF_256
    qword s_andpd,     0x54 | (1<<16) | (1<<20) | SF_256
    qword s_andnps,    0x55 | (1<<16) | (0<<20) | SF_256
    qword s_andnpd,    0x55 | (1<<16) | (1<<20) | SF_256
    qword s_orps,      0x56 | (1<<16) | (0<<20) | SF_256
    qword s_orpd,      0x56 | (1<<16) | (1<<20) | SF_256
    qword s_xorps,     0x57 | (1<<16) | (0<<20) | SF_256
    qword s_xorpd,     0x57 | (1<<16) | (1<<20) | SF_256
    qword s_ucomiss,   0x2e | (1<<16) | (0<<20) | SF_2OP
    qword s_ucomisd,   0x2e | (1<<16) | (1<<20) | SF_2OP
    qword s_comiss,    0x2f | (1<<16) | (0<<20) | SF_2OP
    qword s_comisd,    0x2f | (1<<16) | (1<<20) | SF_2OP
    qword s_cmpps,     0xc2 | (1<<16) | (0<<20) | SF_IMM8 | SF_256
    qword s_cmppd,     0xc2 | (1<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_cmpss,     0xc2 | (1<<16) | (2<<20) | SF_IMM8
    qword s_cmpsd,     0xc2 | (1<<16) | (3<<20) | SF_IMM8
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
    qword s_roundss,   0x0a | (3<<16) | (1<<20) | SF_IMM8
    qword s_roundsd,   0x0b | (3<<16) | (1<<20) | SF_IMM8
    qword s_blendps,   0x0c | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_blendpd,   0x0d | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_dpps,      0x40 | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_dppd,      0x41 | (3<<16) | (1<<20) | SF_IMM8
    // Conversions
    qword s_cvtss2sd,  0x5a | (1<<16) | (2<<20)
    qword s_cvtsd2ss,  0x5a | (1<<16) | (3<<20)
    qword s_cvtps2pd,  0x5a | (1<<16) | (0<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_cvtpd2ps,  0x5a | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_HDST
    qword s_cvtdq2ps,  0x5b | (1<<16) | (0<<20) | SF_2OP | SF_256
    qword s_cvtps2dq,  0x5b | (1<<16) | (1<<20) | SF_2OP | SF_256
    qword s_cvttps2dq, 0x5b | (1<<16) | (2<<20) | SF_2OP | SF_256
    qword s_cvtdq2pd,  0xe6 | (1<<16) | (2<<20) | SF_2OP | SF_256 | SF_HSRC
    qword s_cvtpd2dq,  0xe6 | (1<<16) | (3<<20) | SF_2OP | SF_256 | SF_HDST
    qword s_cvttpd2dq, 0xe6 | (1<<16) | (1<<20) | SF_2OP | SF_256 | SF_HDST
    // Packed Integer ALU, Compare, Min/Max, Shuffle, Blend, Pack/Unpack
    qword s_paddb,     0xfc | (1<<16) | (1<<20) | SF_256
    qword s_paddw,     0xfd | (1<<16) | (1<<20) | SF_256
    qword s_paddd,     0xfe | (1<<16) | (1<<20) | SF_256
    qword s_paddq,     0xd4 | (1<<16) | (1<<20) | SF_256
    qword s_psubb,     0xf8 | (1<<16) | (1<<20) | SF_256
    qword s_psubw,     0xf9 | (1<<16) | (1<<20) | SF_256
    qword s_psubd,     0xfa | (1<<16) | (1<<20) | SF_256
    qword s_psubq,     0xfb | (1<<16) | (1<<20) | SF_256
    qword s_paddsb,    0xec | (1<<16) | (1<<20) | SF_256
    qword s_paddsw,    0xed | (1<<16) | (1<<20) | SF_256
    qword s_paddusb,   0xdc | (1<<16) | (1<<20) | SF_256
    qword s_paddusw,   0xdd | (1<<16) | (1<<20) | SF_256
    qword s_psubsb,    0xe8 | (1<<16) | (1<<20) | SF_256
    qword s_psubsw,    0xe9 | (1<<16) | (1<<20) | SF_256
    qword s_psubusb,   0xd8 | (1<<16) | (1<<20) | SF_256
    qword s_psubusw,   0xd9 | (1<<16) | (1<<20) | SF_256
    qword s_pmullw,    0xd5 | (1<<16) | (1<<20) | SF_256
    qword s_pmulhw,    0xe5 | (1<<16) | (1<<20) | SF_256
    qword s_pmulhuw,   0xe4 | (1<<16) | (1<<20) | SF_256
    qword s_pmuludq,   0xf4 | (1<<16) | (1<<20) | SF_256
    qword s_pmaddwd,   0xf5 | (1<<16) | (1<<20) | SF_256
    qword s_pmulld,    0x40 | (2<<16) | (1<<20) | SF_256
    qword s_pand,      0xdb | (1<<16) | (1<<20) | SF_256
    qword s_pandn,     0xdf | (1<<16) | (1<<20) | SF_256
    qword s_por,       0xeb | (1<<16) | (1<<20) | SF_256
    qword s_pxor,      0xef | (1<<16) | (1<<20) | SF_256
    qword s_pcmpeqb,   0x74 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpeqw,   0x75 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpeqd,   0x76 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpeqq,   0x29 | (2<<16) | (1<<20) | SF_256
    qword s_pcmpgtb,   0x64 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpgtw,   0x65 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpgtd,   0x66 | (1<<16) | (1<<20) | SF_256
    qword s_pcmpgtq,   0x37 | (2<<16) | (1<<20) | SF_256
    qword s_pminub,    0xda | (1<<16) | (1<<20) | SF_256
    qword s_pmaxub,    0xde | (1<<16) | (1<<20) | SF_256
    qword s_pminsw,    0xea | (1<<16) | (1<<20) | SF_256
    qword s_pmaxsw,    0xee | (1<<16) | (1<<20) | SF_256
    qword s_pminsb,    0x38 | (2<<16) | (1<<20) | SF_256
    qword s_pminsd,    0x39 | (2<<16) | (1<<20) | SF_256
    qword s_pminuw,    0x3a | (2<<16) | (1<<20) | SF_256
    qword s_pminud,    0x3b | (2<<16) | (1<<20) | SF_256
    qword s_pmaxsb,    0x3c | (2<<16) | (1<<20) | SF_256
    qword s_pmaxsd,    0x3d | (2<<16) | (1<<20) | SF_256
    qword s_pmaxuw,    0x3e | (2<<16) | (1<<20) | SF_256
    qword s_pmaxud,    0x3f | (2<<16) | (1<<20) | SF_256
    qword s_pabsb,     0x1c | (2<<16) | (1<<20) | SF_2OP | SF_256
    qword s_pabsw,     0x1d | (2<<16) | (1<<20) | SF_2OP | SF_256
    qword s_pabsd,     0x1e | (2<<16) | (1<<20) | SF_2OP | SF_256
    qword s_pshufb,    0x00 | (2<<16) | (1<<20) | SF_256
    qword s_ptest,     0x17 | (2<<16) | (1<<20) | SF_2OP | SF_256
    qword s_punpcklbw, 0x60 | (1<<16) | (1<<20) | SF_256
    qword s_punpcklwd, 0x61 | (1<<16) | (1<<20) | SF_256
    qword s_punpckldq, 0x62 | (1<<16) | (1<<20) | SF_256
    qword s_punpcklqdq,0x6c | (1<<16) | (1<<20) | SF_256
    qword s_punpckhbw, 0x68 | (1<<16) | (1<<20) | SF_256
    qword s_punpckhwd, 0x69 | (1<<16) | (1<<20) | SF_256
    qword s_punpckhdq, 0x6a | (1<<16) | (1<<20) | SF_256
    qword s_punpckhqdq,0x6d | (1<<16) | (1<<20) | SF_256
    qword s_packsswb,  0x63 | (1<<16) | (1<<20) | SF_256
    qword s_packuswb,  0x67 | (1<<16) | (1<<20) | SF_256
    qword s_packssdw,  0x6b | (1<<16) | (1<<20) | SF_256
    qword s_packusdw,  0x2b | (2<<16) | (1<<20) | SF_256
    qword s_pshufd,    0x70 | (1<<16) | (1<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_pshuflw,   0x70 | (1<<16) | (3<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_pshufhw,   0x70 | (1<<16) | (2<<20) | SF_IMM8 | SF_2OP | SF_256
    qword s_palignr,   0x0f | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_pblendw,   0x0e | (3<<16) | (1<<20) | SF_IMM8 | SF_256
    qword s_psadbw,    0xf6 | (1<<16) | (1<<20) | SF_256
    qword s_sha256rnds2, 0xcb | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    qword s_sha256msg1,  0xcc | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    qword s_sha256msg2,  0xcd | (2<<16) | (0<<20) | SF_2OP | SF_NOVEX
    qword 0, 0
