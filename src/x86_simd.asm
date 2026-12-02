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

// Helper: check_imm8(x0=val) -> x0=u8, x1=ok(1/0)
check_imm8:
    cmn x0, 128
    b.lt .ci8_bad
    cmp x0, 255
    b.gt .ci8_bad
    and x0, x0, 255
    mov x1, 1
    ret
.ci8_bad:
    mov x1, 0
    ret

// Helper: tbl_expect_msz(x0=packed, x1=is256) -> x0=expect_msz
// Uses SF_MSZ (bits 33..35: 0=default, 1=1B, 2=2B, 3=4B, 4=8B, 5=16B, 6=8B/32B) and SF_HSRC.
tbl_expect_msz:
    lsr x2, x0, 33
    and x2, x2, 7
    cbz x2, .tem_def
    cmp x2, 6
    b.ne .tem_tbl
    mov x3, 8
    mov x4, 32
    cmp x1, 0
    csel x0, x4, x3, ne
    ret
.tem_tbl:
    adr x3, t_msz_bytes
    ldrb w2, [x3, x2]
    tbz x0, 29, .tem_ret        // if SF_HSRC && is256 -> double size
    cbz x1, .tem_ret
    lsl x2, x2, 1
.tem_ret:
    mov x0, x2
    ret
.tem_def:
    tbz x0, 29, .tem_nhsrc      // SF_HSRC
    mov x3, 8
    mov x4, 16
    cmp x1, 0
    csel x0, x4, x3, ne
    ret
.tem_nhsrc:
    mov x3, 16
    mov x4, 32
    cmp x1, 0
    csel x0, x4, x3, ne
    ret

// Helper: apply_rm_op(x0=insn, x1=op*, x2=mode_bits, x3=es, x4=mem, x5=expect_rcls, x6=expect_msz) -> x0=status (0=unmatched, 1=ok, 2=err)
// expect_rcls: >0 exact reg class, -1 any GP reg, -2 XMM or YMM, -3 MEM ONLY, -4 GP32 or GP64 (64-bit)
// expect_msz : >0 require XO_SZHINT==0 or ==expect_msz, 0 any mem size, -1 REG ONLY
apply_rm_op:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1                 // op*
    mov x20, x3                 // es*
    mov x21, x4                 // mem*
    mov x22, x6                 // expect_msz
    ldr x6, [x19, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .aro_mem
    cmn x5, 3
    b.eq .aro_unm               // -3 = MEM ONLY
    ldr x7, [x19, x86_enc.XO_RCLS]
    cmn x5, 1
    b.eq .aro_gp
    cmn x5, 2
    b.eq .aro_xy
    cmn x5, 4
    b.eq .aro_gp3264
    cmp x7, x5
    b.ne .aro_unm
    b .aro_reg_ok
.aro_gp3264:
    cmp x7, x86_enc.XR_GP32
    b.eq .aro_reg_ok
    cmp x7, x86_enc.XR_GP64
    b.ne .aro_unm
    cmp x2, 64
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
    cmn x22, 1
    b.eq .aro_unm               // -1 = REG ONLY
    cbz x22, .aro_mem_go
    ldr x6, [x19, x86_enc.XO_SZHINT]
    cbz x6, .aro_mem_go
    cmp x6, x22
    b.ne .aro_unm
.aro_mem_go:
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
    cmp w4, 'f'
    b.eq .try_x87
    cmp w4, 'w'
    b.ne .not_x87_enc
.try_x87:
    mov x0, x19
    mov x1, x20
    ldr x2, [sp, 96]
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    bl x86_x87.try_encode
    cbnz x0, .ret
    ldrb w4, [x21]
.not_x87_enc:
    cmp w4, 'v'
    cset x27, eq                // is_vex_mn
    add x5, x21, x27            // base_mn
    // Save base_mn in a local slot? Better: recompute add x?, x21, x27 whenever needed!

    // ==== 0. 0-op emms & 1-op memory-only: ldmxcsr, stmxcsr, vldmxcsr, vstmxcsr, prefetch*, clflush ====
    cbnz x22, .chk_1op_simd
    mov x0, x21
    adr x1, s_emms
    bl sys.streq
    cbz x0, .unhandled
    ldr x0, [sp, 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 104]
    mov x1, 1
    mov x2, 0x77
    bl set_legacy_op
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.chk_1op_simd:
    cmp x22, 1
    b.ne .try_vex_specials
    mov x11, 0xae               // op
    mov x12, 2                  // ext
    mov x13, 4                  // expect_msz (4 for mxcsr, 1 for prefetch/clflush)
    add x0, x21, x27
    adr x1, s_ldmxcsr
    bl sys.streq
    cbnz x0, .do_1op_mem
    mov x12, 3
    add x0, x21, x27
    adr x1, s_stmxcsr
    bl sys.streq
    cbnz x0, .do_1op_mem
    cbnz x27, .unhandled        // prefetch* and clflush have no VEX form
    mov x12, 7
    mov x13, 1
    mov x0, x21
    adr x1, s_clflush
    bl sys.streq
    cbnz x0, .do_1op_mem
    mov x11, 0x18
    mov x13, 1
    mov x12, 0
    mov x0, x21
    adr x1, s_prefetchnta
    bl sys.streq
    cbnz x0, .do_1op_mem
    mov x12, 1
    mov x0, x21
    adr x1, s_prefetcht0
    bl sys.streq
    cbnz x0, .do_1op_mem
    mov x12, 2
    mov x0, x21
    adr x1, s_prefetcht1
    bl sys.streq
    cbnz x0, .do_1op_mem
    mov x12, 3
    mov x0, x21
    adr x1, s_prefetcht2
    bl sys.streq
    cbz x0, .unhandled
.do_1op_mem:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    cbz x27, .m1_leg
    mov x1, 1
    mov x2, 0
    mov x3, 0
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    b .m1_modrm
.m1_leg:
    mov x1, 1
    mov x2, x11
    bl set_legacy_op
.m1_modrm:
    ldp x11, x12, [sp]
    ldr x13, [sp, 16]
    add sp, sp, 32
    ldr x0, [sp, 104]
    lsl x4, x12, 16
    str x4, [x0, x86_enc.ES_MODRM]
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, -3                  // MEM ONLY
    mov x6, x13
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.try_vex_specials:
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
    // Match "add", "sub", "addsub" (is_n==0), or "subadd" (is_n==0)
    // x10: 0=add, 1=sub, 2=addsub, 3=subadd
    ldrb w4, [x9]
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    mov x10, 0
    cmp w4, 'a'
    b.ne .fma_sub
    cmp w5, 'd'
    b.ne .vex_bcast
    cmp w6, 'd'
    b.ne .vex_bcast
    add x9, x9, 3
    cbnz x8, .fma_ord           // no vfnmaddsub
    ldrb w4, [x9]
    cmp w4, 's'
    b.ne .fma_ord
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    cmp w5, 'u'
    b.ne .vex_bcast
    cmp w6, 'b'
    b.ne .vex_bcast
    mov x10, 2                  // addsub
    add x9, x9, 3
    b .fma_ord
.fma_sub:
    cmp w4, 's'
    b.ne .vex_bcast
    cmp w5, 'u'
    b.ne .vex_bcast
    cmp w6, 'b'
    b.ne .vex_bcast
    mov x10, 1
    add x9, x9, 3
    cbnz x8, .fma_ord           // no vfnmsubadd
    ldrb w4, [x9]
    cmp w4, 'a'
    b.ne .fma_ord
    ldrb w5, [x9, 1]
    ldrb w6, [x9, 2]
    cmp w5, 'd'
    b.ne .vex_bcast
    cmp w6, 'd'
    b.ne .vex_bcast
    mov x10, 3                  // subadd
    add x9, x9, 3
.fma_ord:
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
    // For addsub(x10=2) / subadd(x10=3): packed only (is_sc must be 0), op = ord - 2 + (x10 - 2)
    cmp x10, 2
    b.lt .fma_std_op
    cbnz x13, .vex_bcast
    sub x11, x11, 2             // 0x96, 0xA6, 0xB6
    sub x4, x10, 2
    add x11, x11, x4            // +1 for subadd (0x97, 0xA7, 0xB7)
    b .fma_enc
.fma_std_op:
    // fop = ord + (is_n?4:0) + (is_sub?2:0) + (is_sc?1:0)
    add x11, x11, x8, lsl 2
    add x11, x11, x10, lsl 1
    add x11, x11, x13
.fma_enc:
    // Encode FMA3: map=2, pp=1, W=is_d, L=(rcls==YMM), vvvv=o1.rnum, op=fop
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]           // is_sc
    ldr x0, [sp, 32 + 104]      // es*
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x1, 2
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq                 // L
    mov x4, x12                 // W
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x11, x12, [sp]
    ldr x13, [sp, 16]
    add sp, sp, 32
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    stp x12, x13, [sp, -16]!
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x12, x13, [sp], 16
    // expect_msz = is_sc ? (is_d ? 8 : 4) : (rcls==YMM ? 32 : 16)
    ldr x5, [x23, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
    cbz x13, .fma_rm
    mov x6, 4
    mov x7, 8
    cmp x12, 0
    csel x6, x7, x6, ne
.fma_rm:
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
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
    mov x0, x21
    adr x1, s_vbroadcastf128
    bl sys.streq
    cbnz x0, .bc_1a
    mov x0, x21
    adr x1, s_vbroadcasti128
    bl sys.streq
    cbnz x0, .bc_5a
    b .vex_perm
.bc_18: mov x11, 0x18
    mov x12, 4
    mov x13, x86_enc.XR_XMM
    b .bc_go
.bc_19:
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    mov x11, 0x19
    mov x12, 8
    mov x13, x86_enc.XR_XMM
    b .bc_go
.bc_1a:
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    mov x11, 0x1a
    mov x12, 16
    mov x13, -3                 // MEM ONLY (m128)
    b .bc_go
.bc_5a:
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    mov x11, 0x5a
    mov x12, 16
    mov x13, -3                 // MEM ONLY (m128)
    b .bc_go
.bc_78: mov x11, 0x78
    mov x12, 1
    mov x13, x86_enc.XR_XMM
    b .bc_go
.bc_79: mov x11, 0x79
    mov x12, 2
    mov x13, x86_enc.XR_XMM
    b .bc_go
.bc_58: mov x11, 0x58
    mov x12, 4
    mov x13, x86_enc.XR_XMM
    b .bc_go
.bc_59: mov x11, 0x59
    mov x12, 8
    mov x13, x86_enc.XR_XMM
.bc_go:
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 32 + 104]
    mov x1, 2
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x11, x12, [sp]
    ldr x5, [sp, 16]
    add sp, sp, 32
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x6, x12
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_perm:
    // 1c. vpermq (0x00) / vpermpd (0x01) ymm, ymm/m, imm8
    cmp x22, 3
    b.ne .vex_p4
    mov x11, 0x00
    mov x0, x21
    adr x1, s_vpermq
    bl sys.streq
    cbnz x0, .vex_pq_go
    mov x11, 0x01
    mov x0, x21
    adr x1, s_vpermpd
    bl sys.streq
    cbz x0, .vex_permd
.vex_pq_go:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
    ldr x4, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_IMM
    b.ne .unhandled
    str x11, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .vpq_err
    bl check_imm8
    cbz x1, .vpq_unh
    str x0, [sp, 8]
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
    ldr x11, [sp]
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_YMM
    mov x6, 32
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
.vpq_unh:
    add sp, sp, 16
    b .unhandled
.vpq_err:
    add sp, sp, 16
    b .err_ret

.vex_permd:
    // vpermd (0x36) / vpermps (0x16) ymm, ymm, ymm/m256
    mov x11, 0x36
    mov x0, x21
    adr x1, s_vpermd
    bl sys.streq
    cbnz x0, .vex_pd_go
    mov x11, 0x16
    mov x0, x21
    adr x1, s_vpermps
    bl sys.streq
    cbz x0, .vex_permil
.vex_pd_go:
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
    str x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 2
    mov x2, 1
    mov x3, 1
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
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
    mov x5, x86_enc.XR_YMM
    mov x6, 32
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_permil:
    // vpermilps / vpermilpd:
    //   imm form: map=3, pp=1, op=0x04(ps)/0x05(pd), L=0|1, W=0, vvvv=0
    //   reg form: map=2, pp=1, op=0x0c(ps)/0x0d(pd), L=0|1, W=0, vvvv=o1
    mov x11, 0                  // 0=ps, 1=pd
    mov x0, x21
    adr x1, s_vpermilps
    bl sys.streq
    cbnz x0, .vpil_go
    mov x11, 1
    mov x0, x21
    adr x1, s_vpermilpd
    bl sys.streq
    cbz x0, .vex_gather
.vpil_go:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .vpil_rok
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
.vpil_rok:
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .vpil_reg
    // imm form: o0=reg, o1=rm, o2=imm8
    str x11, [sp, -16]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .vpil_err
    bl check_imm8
    cbz x1, .vpil_unh
    str x0, [sp, 8]
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x11, [sp]
    add x11, x11, 0x04
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x5, [x23, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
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
.vpil_unh:
    add sp, sp, 16
    b .unhandled
.vpil_err:
    add sp, sp, 16
    b .err_ret
.vpil_reg:
    // reg form: o0=reg, o1=reg(same), o2=rm
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .unhandled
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
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x11, [sp], 16
    add x11, x11, 0x0c
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x5, [x23, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.vex_gather:
    // AVX2 VSIB gathers: vpgatherdd(90,W0), vpgatherdq(90,W1), vpgatherqd(91,W0), vpgatherqq(91,W1),
    //                    vgatherdps(92,W0), vgatherdpd(92,W1), vgatherqps(93,W0), vgatherqpd(93,W1)
    // Syntax: v[p]gather* dst, [base + vidx*scale + disp], mask  (nops == 3)
    adr x9, gather_tbl
.vg_loop:
    ldr x1, [x9]
    cbz x1, .vex_extr
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .vg_found
    add x9, x9, 16
    b .vg_loop
.vg_found:
    // x10 = op(0..7) | (W<<8)
    ldr x10, [x9, 8]
    and x11, x10, 255           // op (0x90..0x93)
    lsr x12, x10, 8             // W (0 or 1)
    // Check operand kinds: o0=REG, o1=MEM, o2=REG
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    ldr x6, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_MEM
    b.ne .unhandled
    cmp x6, x86_enc.XOP_REG
    b.ne .unhandled
    // Validate dst & mask reg classes (must match each other, XMM or YMM)
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x25, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .unhandled
    cmp x4, x86_enc.XR_XMM
    b.eq .vg_dm_ok
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
.vg_dm_ok:
    // Extract base & index from o1 (handle [vidx] or [vidx + base] too)
    ldr x6, [x24, x86_enc.XO_BASE_CLS]
    ldr x7, [x24, x86_enc.XO_BASE_NUM]
    ldr x8, [x24, x86_enc.XO_IDX_CLS]
    ldr x9, [x24, x86_enc.XO_IDX_NUM]
    ldr x13, [x24, x86_enc.XO_SCALE]
    cbnz x8, .vg_chk_swap
    // No idx: if base is XMM/YMM, move base -> idx with scale=1
    cmp x6, x86_enc.XR_XMM
    b.eq .vg_mv_bi
    cmp x6, x86_enc.XR_YMM
    b.ne .unhandled             // VSIB requires vector index!
.vg_mv_bi:
    mov x8, x6
    mov x9, x7
    mov x6, 0
    mov x7, 0
    mov x13, 1
    b .vg_chk_idx
.vg_chk_swap:
    // If base is XMM/YMM and idx is GP with scale==1, swap
    cmp x6, x86_enc.XR_XMM
    b.eq .vg_do_swap
    cmp x6, x86_enc.XR_YMM
    b.ne .vg_chk_idx
.vg_do_swap:
    cmp x13, 1
    b.ne .unhandled
    mov x14, x6
    mov x15, x7
    mov x6, x8
    mov x7, x9
    mov x8, x14
    mov x9, x15
.vg_chk_idx:
    // Validate idx class and determine L (x14)
    // Case A (op&1)==0 && W==0 (dd/dps): idx_cls == dst_cls, L = (dst==YMM)
    // Case B (op&1)==0 && W==1 (dq/dpd): idx_cls == XMM,     L = (dst==YMM)
    // Case C (op&1)==1 && W==0 (qd/qps): dst_cls == XMM, idx_cls in {XMM,YMM}, L = (idx==YMM)
    // Case D (op&1)==1 && W==1 (qq/qpd): idx_cls == dst_cls, L = (dst==YMM)
    tst x11, 1
    b.ne .vg_qidx
    cbnz x12, .vg_d_w1
    cmp x8, x4                  // dd/dps: idx == dst
    b.ne .unhandled
    cmp x4, x86_enc.XR_YMM
    cset x14, eq
    b .vg_chk_ovl
.vg_d_w1:
    cmp x8, x86_enc.XR_XMM      // dq/dpd: idx == XMM
    b.ne .unhandled
    cmp x4, x86_enc.XR_YMM
    cset x14, eq
    b .vg_chk_ovl
.vg_qidx:
    cbnz x12, .vg_q_w1
    cmp x4, x86_enc.XR_XMM      // qd/qps: dst == XMM
    b.ne .unhandled
    cmp x8, x86_enc.XR_XMM
    b.eq .vg_q0_l
    cmp x8, x86_enc.XR_YMM
    b.ne .unhandled
.vg_q0_l:
    cmp x8, x86_enc.XR_YMM
    cset x14, eq
    b .vg_chk_ovl
.vg_q_w1:
    cmp x8, x4                  // qq/qpd: idx == dst
    b.ne .unhandled
    cmp x4, x86_enc.XR_YMM
    cset x14, eq
.vg_chk_ovl:
    // Architectural overlap check: dst, mask, idx must all be distinct!
    ldr x4, [x23, x86_enc.XO_RNUM] // dst_num
    ldr x5, [x25, x86_enc.XO_RNUM] // mask_num
    cmp x4, x5
    b.eq .unhandled
    cmp x4, x9
    b.eq .unhandled
    cmp x5, x9
    b.eq .unhandled
    // Check memory size hint (if given): 4 for W==0, 8 for W==1
    ldr x4, [x24, x86_enc.XO_SZHINT]
    cbz x4, .vg_chk_base
    mov x5, 4
    mov x15, 8
    cmp x12, 0
    csel x5, x15, x5, ne
    cmp x4, x5
    b.ne .unhandled
.vg_chk_base:
    // Base must be 0, GP64 (in 64-bit), or GP32 (in 64-bit -> 0x67, or 32-bit)
    mov x15, 0                  // need_67
    cbz x6, .vg_base_ok
    cmp x6, x86_enc.XR_GP64
    b.ne .vg_b32
    cmp x20, 64
    b.ne .unhandled
    b .vg_base_ok
.vg_b32:
    cmp x6, x86_enc.XR_GP32
    b.ne .unhandled
    cmp x20, 16
    b.eq .unhandled
    cmp x20, 64
    cset x15, eq                // 67 prefix if 32-bit base in 64-bit mode
.vg_base_ok:
    // Save state on stack: [sp+0]=op, +8=W, +16=L, +24=need_67, +32=base_cls, +40=base_num, +48=idx_num, +56=scale
    stp x11, x12, [sp, -80]!
    stp x14, x15, [sp, 16]
    stp x6,  x7,  [sp, 32]
    stp x9,  x13, [sp, 48]
    // Evaluate disp if present -> [sp, 64]
    str xzr, [sp, 64]
    ldr x0, [x24, x86_enc.XO_DISP]
    cbz x0, .vg_es
    bl expr.eval
    cbz x3, .vg_err
    str x0, [sp, 64]
    // Validate disp32 range (signed i32 in 64-bit addressing, i32/u32 in 32-bit addressing)
    mov x3, 4
    mov x4, 0
    cmp x20, 64
    b.ne .vg_drng
    ldr x5, [sp, 24]            // need_67 (1 => 32-bit addressing in 64-bit mode)
    cbnz x5, .vg_drng
    mov x4, 2
.vg_drng:
    bl x86_enc.imm_fits_sz
    cbz x0, .vg_err
.vg_es:
    ldr x0, [sp, 80 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]          // op, W
    ldp x14, x15, [sp, 16]      // L, need_67
    ldr x0, [sp, 80 + 104]
    mov x1, 2                   // map=0F38
    mov x2, 1                   // pp=66
    mov x3, x14                 // L
    mov x4, x12                 // W
    ldr x5, [x25, x86_enc.XO_RNUM] // vvvv = mask
    bl set_vex
    // Apply segment override & 0x67
    ldr x0, [sp, 80 + 104]
    ldr x4, [x0, x86_enc.ES_PFX]
    ldr x15, [sp, 24]
    cbz x15, .vg_n67
    orr x4, x4, 16              // bit4 = 0x67
.vg_n67:
    ldr x5, [x24, x86_enc.XO_RCLS] // seg_override (-1 or 0..5)
    cmn x5, 1
    b.eq .vg_nseg
    add x5, x5, 1
    orr x4, x4, x5, lsl 16
.vg_nseg:
    str x4, [x0, x86_enc.ES_PFX]
    // Opcode
    ldr x11, [sp]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    // reg = dst
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    // Build VSIB ModRM + SIB + disp + REX.X + REX.B
    ldr x0, [sp, 80 + 104]
    ldp x6, x7, [sp, 32]        // base_cls, base_num
    ldp x9, x13, [sp, 48]       // idx_num, scale
    ldr x10, [sp, 64]           // disp
    // Scale bits: 1->0, 2->1, 4->2, 8->3
    mov x11, 0
    cmp x13, 2
    b.ne .vg_s4
    mov x11, 1
    b .vg_sdone
.vg_s4:
    cmp x13, 4
    b.ne .vg_s8
    mov x11, 2
    b .vg_sdone
.vg_s8:
    cmp x13, 8
    b.ne .vg_sdone
    mov x11, 3
.vg_sdone:
    // REX.X = idx_num >> 3, REX.B = (base_cls ? base_num >> 3 : 0)
    ldr x4, [x0, x86_enc.ES_REX]
    tst x9, 8
    b.eq .vg_nx
    orr x4, x4, 2               // X
.vg_nx:
    cbz x6, .vg_nb
    tst x7, 8
    b.eq .vg_nb
    orr x4, x4, 1               // B
.vg_nb:
    str x4, [x0, x86_enc.ES_REX]
    // SIB byte = (ss<<6) | ((idx&7)<<3) | (base_cls ? (base&7) : 5)
    mov x12, 5
    cbz x6, .vg_sib_b
    and x12, x7, 7
.vg_sib_b:
    and x14, x9, 7
    lsl x11, x11, 6
    orr x11, x11, x14, lsl 3
    orr x11, x11, x12           // sib byte
    // Mod & disp bytes
    cbz x6, .vg_nobase
    cbnz x10, .vg_hasdisp
    and x14, x7, 7
    cmp x14, 5                  // rbp/r13 needs disp8=0
    b.eq .vg_d8
    mov x14, 0                  // mod=0
    mov x15, 0                  // dbytes=0
    b .vg_set_mrm
.vg_hasdisp:
    cmn x10, 128
    b.lt .vg_d32
    cmp x10, 127
    b.gt .vg_d32
.vg_d8:
    mov x14, 1                  // mod=1
    mov x15, 1                  // dbytes=1
    b .vg_set_mrm
.vg_d32:
    mov x14, 2                  // mod=2
    mov x15, 4                  // dbytes=4
    b .vg_set_mrm
.vg_nobase:
    mov x14, 0                  // mod=0
    mov x15, 4                  // dbytes=4
.vg_set_mrm:
    ldr x4, [x0, x86_enc.ES_MODRM]
    orr x4, x4, 1               // has_modrm
    orr x4, x4, x14, lsl 8      // mod
    orr x4, x4, 4 << 24         // rm = 4 (SIB)
    orr x4, x4, 1 << 32         // has_sib
    orr x4, x4, x11, lsl 40     // sib
    str x4, [x0, x86_enc.ES_MODRM]
    str x15, [x0, x86_enc.ES_DBYTES]
    str x10, [x0, x86_enc.ES_DISPU32]
    add sp, sp, 80
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.vg_err:
    add sp, sp, 80
    b .err_ret

.vex_extr:
    // vcvtps2ph xmm/m64|m128, xmm|ymm, imm8 (map=3, pp=1, op=0x1D, W=0, L=(o1==YMM))
    mov x0, x21
    adr x1, s_vcvtps2ph
    bl sys.streq
    cbz x0, .vex_extr128
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .vph_rok
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
.vph_rok:
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .unhandled
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .err_ret
    bl check_imm8
    cbz x1, .unhandled
    str x0, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 1
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq                 // L
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x1d
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x4, [x24, x86_enc.XO_RCLS]
    mov x6, 8
    mov x7, 16
    cmp x4, x86_enc.XR_YMM
    csel x6, x7, x6, eq         // m64 for xmm, m128 for ymm
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_XMM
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

.vex_extr128:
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
    cbnz x0, .vex_extr_go
    // vmaskmovps(2C/2E), vmaskmovpd(2D/2F), vpmaskmovd(8C/8E,W=0), vpmaskmovq(8C/8E,W=1)
    mov x11, 0x2c
    mov x12, 0
    mov x0, x21
    adr x1, s_vmaskmovps
    bl sys.streq
    cbnz x0, .vmmov_go
    mov x11, 0x2d
    mov x0, x21
    adr x1, s_vmaskmovpd
    bl sys.streq
    cbnz x0, .vmmov_go
    mov x11, 0x8c
    mov x0, x21
    adr x1, s_vpmaskmovd
    bl sys.streq
    cbnz x0, .vmmov_go
    mov x11, 0x8c
    mov x12, 1
    mov x0, x21
    adr x1, s_vpmaskmovq
    bl sys.streq
    cbz x0, .general_tbl
.vmmov_go:
    // Load: reg, reg, mem (op=x11); Store: mem, reg, reg (op=x11+2)
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_XMM
    b.eq .vmm_m_ok
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
.vmm_m_ok:
    ldr x6, [x23, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .vmm_st
    ldr x7, [x23, x86_enc.XO_RCLS]
    cmp x7, x5
    b.ne .unhandled
    mov x13, x23                // reg_op
    mov x14, x25                // mem_op
    b .vmm_emit
.vmm_st:
    cmp x6, x86_enc.XOP_MEM
    b.ne .unhandled
    ldr x6, [x25, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x7, [x25, x86_enc.XO_RCLS]
    cmp x7, x5
    b.ne .unhandled
    add x11, x11, 2             // store op
    mov x13, x25                // reg_op
    mov x14, x23                // mem_op
.vmm_emit:
    stp x11, x12, [sp, -32]!
    stp x13, x14, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x11, x12, [sp]
    ldr x0, [sp, 32 + 104]
    mov x1, 2
    mov x2, 1
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_YMM
    cset x3, eq
    mov x4, x12
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x11, x12, [sp]
    ldp x13, x14, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x13, x86_enc.XO_RCLS]
    ldr x2, [x13, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x5, [x24, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
    mov x0, x19
    ldr x1, [sp, 24]            // mem_op
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, -3                  // MEM ONLY
    bl apply_rm_op
    add sp, sp, 32
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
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
    bl check_imm8
    cbz x1, .extr_unh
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
    mov x6, 16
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
.extr_unh:
    add sp, sp, 16
    b .unhandled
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
    cbnz x0, .vp4_go
    mov x11, 0x18
    mov x12, x86_enc.XR_XMM
    mov x0, x21
    adr x1, s_vinsertf128
    bl sys.streq
    cbnz x0, .vp4_go
    // VEX 4-op variable blends: vblendvps(0x4A), vblendvpd(0x4B), vpblendvb(0x4C)
    mov x11, 0x4a
    mov x0, x21
    adr x1, s_vblendvps
    bl sys.streq
    cbnz x0, .vbv_go
    mov x11, 0x4b
    mov x0, x21
    adr x1, s_vblendvpd
    bl sys.streq
    cbnz x0, .vbv_go
    mov x11, 0x4c
    mov x0, x21
    adr x1, s_vpblendvb
    bl sys.streq
    cbz x0, .general_tbl
.vbv_go:
    // o0=XMM/YMM, o1=same, o2=same/mem, o3=same (is4 = o3.rnum << 4)
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    ldr x6, [x26, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x6, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    ldr x6, [x26, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .unhandled
    cmp x4, x6
    b.ne .unhandled
    cmp x4, x86_enc.XR_XMM
    b.eq .vbv_cls_ok
    cmp x4, x86_enc.XR_YMM
    b.ne .unhandled
.vbv_cls_ok:
    ldr x7, [x26, x86_enc.XO_RNUM]
    cmp x20, 64
    b.eq .vbv_r_ok
    cmp x7, 8
    b.ge .unhandled             // xmm8-15/ymm8-15 illegal in 16/32-bit
.vbv_r_ok:
    lsl x7, x7, 4               // is4 byte
    stp x11, x7, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 1
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_YMM
    cset x3, eq
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldp x11, x7, [sp]
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    str x11, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x5, [x23, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    bl apply_rm_op
    ldp x11, x7, [sp], 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x7, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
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
    bl check_imm8
    cbz x1, .vp4_unh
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
    mov x6, 16
    mov x7, 32
    cmp x5, x86_enc.XR_YMM
    csel x6, x7, x6, eq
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
.vp4_unh:
    add sp, sp, 32
    b .unhandled
.vp4_err:
    add sp, sp, 32
    b .err_ret

    // ==== 2. General SSE + VEX + MMX table lookup ====
.general_tbl:
    // PCLMULQDQ pseudo-mnemonics: [v]pclmullqlqdq(00), [v]pclmulhqlqdq(01), [v]pclmullqhqdq(10), [v]pclmulhqhqdq(11)
    add x4, x27, 2              // 2 ops (SSE) or 3 ops (VEX)
    cmp x22, x4
    b.ne .gt_scan
    mov x11, 0x00
    add x0, x21, x27
    adr x1, s_pclmullqlqdq
    bl sys.streq
    cbnz x0, .pcl_pseudo
    mov x11, 0x01
    add x0, x21, x27
    adr x1, s_pclmulhqlqdq
    bl sys.streq
    cbnz x0, .pcl_pseudo
    mov x11, 0x10
    add x0, x21, x27
    adr x1, s_pclmullqhqdq
    bl sys.streq
    cbnz x0, .pcl_pseudo
    mov x11, 0x11
    add x0, x21, x27
    adr x1, s_pclmulhqhqdq
    bl sys.streq
    cbz x0, .gt_scan
.pcl_pseudo:
    // Encode as [v]pclmulqdq with fixed imm8=x11
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x12, x24
    cbz x27, .pcl_go
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.ne .unhandled
    mov x12, x25
.pcl_go:
    stp x11, x12, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 16 + 104]
    cbz x27, .pcl_leg
    mov x1, 3
    mov x2, 1
    mov x3, 0
    mov x4, 0
    ldr x5, [x24, x86_enc.XO_RNUM]
    bl set_vex
    ldr x0, [sp, 16 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0x44
    str x4, [x0, x86_enc.ES_OP0]
    b .pcl_app
.pcl_leg:
    mov x1, 1
    bl set_mand_pp
    ldr x0, [sp, 16 + 104]
    mov x1, 3
    mov x2, 0x44
    bl set_legacy_op
.pcl_app:
    ldr x0, [sp, 16 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    ldr x1, [sp, 8]
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, x86_enc.XR_XMM
    mov x6, 16
    bl apply_rm_op
    ldp x11, x12, [sp], 16
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x11, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.gt_scan:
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
    tbnz x10, 36, .unhandled    // SF_VEXONLY
    lsr x4, x10, 24
    and x4, x4, 1               // has_imm8
    add x5, x4, 2               // expect_n = has_imm8 ? 3 : 2
    cmp x22, x5
    b.eq .sse_nops_ok
    // Allow 3-op implicit xmm0 for sha256rnds2 (0xcb), pblendvb (0x10), blendvps (0x14), blendvpd (0x15)
    cmp x22, 3
    b.ne .unhandled
    tbz x10, 30, .unhandled     // SF_NOVEX
    and x6, x10, 255
    cmp x6, 0xcb
    b.eq .sse_ix0
    cmp x6, 0x10
    b.eq .sse_ix0
    cmp x6, 0x14
    b.eq .sse_ix0
    cmp x6, 0x15
    b.ne .unhandled
.sse_ix0:
    ldr x6, [x25, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x6, [x25, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.ne .unhandled
    ldr x6, [x25, x86_enc.XO_RNUM]
    cbnz x6, .unhandled
.sse_nops_ok:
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
    bl check_imm8
    cbz x1, .unhandled
    mov x11, x0
.sse_noimm:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .sse_store
    tbnz x10, 37, .unhandled    // SF_STONLY (movntps/pd/dq/q)
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .sse_r_xmm
    cmp x4, x86_enc.XR_MM
    b.ne .unhandled
    tbz x10, 38, .unhandled     // SF_MMX
    // MMX register form: pp = 0, expect_rcls = XR_MM, expect_msz = 4 (punpckl*) or 8
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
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
    ldp x10, x11, [sp]
    mov x5, x86_enc.XR_MM
    mov x6, 8
    // punpcklbw(60)/lwd(61)/ldq(62) in map=1 take m32 in MMX
    lsr x7, x10, 16
    and x7, x7, 7
    cmp x7, 1
    b.ne .mmx_sz_ok
    and x7, x10, 255
    cmp x7, 0x60
    b.lt .mmx_sz_ok
    cmp x7, 0x62
    b.gt .mmx_sz_ok
    mov x6, 4
.mmx_sz_ok:
    tbz x10, 32, .mmx_nro
    mov x6, -1                  // SF_REGONLY (maskmovq)
.mmx_nro:
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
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
    b .sse_fin
.sse_r_xmm:
    tbnz x10, 39, .unhandled    // SF_MMXONLY (pshufw/movntq/maskmovq)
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
    ldp x10, x11, [sp]
    mov x0, x10
    mov x1, 0
    bl tbl_expect_msz
    mov x6, x0                  // expect_msz
    mov x5, x86_enc.XR_XMM
    tbz x10, 31, .sse_nmo
    mov x5, -3                  // SF_MEMONLY
.sse_nmo:
    tbz x10, 32, .sse_nro
    mov x6, -1                  // SF_REGONLY
.sse_nro:
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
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
    b.eq .ss_xmm
    cmp x5, x86_enc.XR_MM
    b.ne .unhandled
    tbz x10, 38, .unhandled     // SF_MMX (movntq)
    b .ss_go
.ss_xmm:
    tbnz x10, 39, .unhandled    // SF_MMXONLY
.ss_go:
    stp x10, x12, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldp x10, x12, [sp]
    ldr x0, [sp, 16 + 104]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_MM
    b.eq .ss_npp
    lsr x1, x10, 20
    and x1, x1, 3
    bl set_mand_pp
.ss_npp:
    ldp x10, x12, [sp]
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    mov x2, x12
    bl set_legacy_op
    ldr x0, [sp, 16 + 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x10, x12, [sp]
    mov x6, 8
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_MM
    b.eq .ss_rm
    mov x0, x10
    mov x1, 0
    bl tbl_expect_msz
    mov x6, x0
.ss_rm:
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
    mov x5, -3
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
    // Canonical 2-byte VEX for 3-op vmovss/vmovsd when dst<8 && src2>=8 (use store_op 0x11)
    ldr x5, [x23, x86_enc.XO_RNUM]
    cmp x5, 8
    b.ge .vss3_load
    ldr x5, [x25, x86_enc.XO_RNUM]
    cmp x5, 8
    b.lt .vss3_load
    mov x4, 0x11
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x25, x86_enc.XO_RCLS]
    ldr x2, [x25, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    b .vss3_fin
.vss3_load:
    mov x4, 0x10
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x25, x86_enc.XO_RCLS]
    ldr x2, [x25, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
.vss3_fin:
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
    bl check_imm8
    cbz x1, .unhandled
    mov x11, x0
.v2_noimm:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .v2_store
    tbnz x10, 37, .unhandled    // SF_STONLY (vmovntps/pd/dq)
    ldr x5, [x23, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_XMM
    b.eq .v2_r_ok
    cmp x5, x86_enc.XR_YMM
    b.ne .unhandled
.v2_r_ok:
    cmp x5, x86_enc.XR_YMM
    cset x12, eq                // is256
    // half_dst: dst MUST be XMM; if o1 is YMM (or ymmword [mem]) -> is256 = 1; unsized mem is ambiguous
    tbz x10, 28, .v2_chk256
    cbnz x12, .unhandled        // SF_HDST destination cannot be YMM
    ldr x6, [x24, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .v2_hd_mem
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_YMM
    b.ne .v2_chk256
    mov x12, 1
    b .v2_chk256
.v2_hd_mem:
    cmp x6, x86_enc.XOP_MEM
    b.ne .v2_chk256
    ldr x6, [x24, x86_enc.XO_SZHINT]
    cbz x6, .unhandled          // ambiguous m128 vs m256
    cmp x6, 32
    b.ne .v2_chk256
    mov x12, 1
.v2_chk256:
    cbz x12, .v2_emit
    tbz x10, 26, .unhandled     // allow_256
.v2_emit:
    // expect_src = half_src ? XMM : (is256 ? YMM : XMM)
    // Special: 2-op vmovss/vmovsd (op=0x10, pp>=2, map=1) only allows MEM src!
    mov x13, x86_enc.XR_XMM
    mov x14, x86_enc.XR_YMM
    cbz x12, .v2_esrc
    tbnz x10, 29, .v2_esrc      // half_src -> XMM
    mov x13, x14
.v2_esrc:
    and x6, x10, 255
    cmp x6, 0x10
    b.ne .v2_esrc_mo
    lsr x6, x10, 16
    and x6, x6, 7
    cmp x6, 1
    b.ne .v2_esrc_mo
    lsr x6, x10, 20
    and x6, x6, 3
    cmp x6, 2
    b.lt .v2_esrc_mo
    mov x13, -3                 // vmovss/vmovsd 2-op load is MEM ONLY
.v2_esrc_mo:
    tbz x10, 31, .v2_save
    mov x13, -3                 // SF_MEMONLY
.v2_save:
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
    // Canonical 2-byte VEX for reg-reg moves with store_op when dst<8 && src>=8
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_REG
    b.ne .v2_load_op
    lsr x5, x10, 8
    and x5, x5, 255             // store_op
    cbz x5, .v2_load_op
    ldr x6, [x23, x86_enc.XO_RNUM]
    cmp x6, 8
    b.ge .v2_load_op
    ldr x6, [x24, x86_enc.XO_RNUM]
    cmp x6, 8
    b.lt .v2_load_op
    // Verify src reg class matches expect_src before emitting store_op (reg=o1, rm=o0)
    ldr x6, [x24, x86_enc.XO_RCLS]
    ldr x7, [sp, 24]            // expect_src
    cmp x6, x7
    b.ne .v2_load_op
    str x5, [x0, x86_enc.ES_OP0]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 32 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldp x10, x11, [sp]
    add sp, sp, 32
    ldr x0, [sp, 104]
    b .v2_fin
.v2_load_op:
    and x4, x10, 255
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x10, x11, [sp]
    ldr x1, [sp, 16]            // is256
    mov x0, x10
    bl tbl_expect_msz
    mov x6, x0
    tbz x10, 32, .v2_nro
    mov x6, -1                  // SF_REGONLY
.v2_nro:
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
    ldp x10, x12, [sp]
    ldr x1, [sp, 16]
    mov x0, x10
    bl tbl_expect_msz
    mov x6, x0
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
    mov x5, -3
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
    // 2-op store for 3-op VEX instructions with store_op (vmovlps/vmovlpd/vmovhps/vmovhpd)
    cmp x22, 2
    b.ne .v3_chk_n
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_MEM
    b.eq .v2_store
    b .unhandled
.v3_chk_n:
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
    bl check_imm8
    cbz x1, .unhandled
    mov x11, x0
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
    ldp x10, x11, [sp]
    ldr x5, [x23, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_YMM
    cset x1, eq
    mov x0, x10
    bl tbl_expect_msz
    mov x6, x0
    ldr x5, [x23, x86_enc.XO_RCLS]
    tbz x10, 31, .v3_nmo
    mov x5, -3                  // SF_MEMONLY
.v3_nmo:
    tbz x10, 32, .v3_nro
    mov x6, -1                  // SF_REGONLY
.v3_nro:
    mov x0, x19
    mov x1, x25
    mov x2, x20
    ldr x3, [sp, 16 + 104]
    ldr x4, [sp, 16 + 88]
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
    // Legacy SSE/MMX shift: 2 ops, o0 = XMM (or MM if not imm_only)
    cmp x22, 2
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .sh_leg_ok
    cmp x4, x86_enc.XR_MM
    b.ne .unhandled
    tbnz x10, 24, .unhandled    // pslldq/psrldq have no MMX form
.sh_leg_ok:
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x5, x86_enc.XOP_IMM
    b.ne .sh_sse_rm
    str x10, [sp, -16]!
    ldr x0, [x24, x86_enc.XO_BASE_CLS]
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .err_ret
    bl check_imm8
    cbz x1, .unhandled
    mov x11, x0
    stp x10, x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_MM
    b.eq .sh_imm_npp
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    bl set_mand_pp
.sh_imm_npp:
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
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_MM
    b.eq .sh_rm_npp
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    bl set_mand_pp
.sh_rm_npp:
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    mov x1, 1
    and x2, x10, 255
    bl set_legacy_op
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x5, [x23, x86_enc.XO_RCLS]
    mov x6, 16
    mov x7, 8
    cmp x5, x86_enc.XR_MM
    csel x6, x7, x6, eq
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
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
    bl check_imm8
    cbz x1, .unhandled
    mov x11, x0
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
    mov x6, 16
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
    cbnz x13, .cvtsi_sz
    cmp x20, 64
    b.eq .unhandled             // ambiguous m32 vs m64 in 64-bit mode
    mov x13, 4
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
    mov x5, -1                  // any GP (size already checked in x13)
    ldr x6, [sp, 16]            // expect_msz = 4 or 8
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
    ldp x11, x12, [sp]
    mov x6, 4
    mov x7, 8
    cmp x11, 3
    csel x6, x7, x6, eq         // expect_msz: 4 for ss, 8 for sd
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
    cmp x6, x86_enc.XR_MM
    b.ne .msk_chk_ymm
    // pmovmskb r, mm (legacy only, op=0xD7, pp=0)
    cbnz x27, .unhandled
    cmp x12, 0xd7
    b.ne .unhandled
    mov x11, 0                  // pp = 0 for MMX pmovmskb!
    b .msk_rok
.msk_chk_ymm:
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
    // First check MMX forms (legacy only, x27==0):
    //   movq mm, mm/m64 (0F 6F), movq m64, mm (0F 7F),
    //   movd mm, r/m32 (0F 6E), movd r/m32, mm (0F 7E),
    //   movq mm, r64 (REX.W 0F 6E), movq r64, mm (REX.W 0F 7E)
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cbnz x27, .mdq_xmm
    // Check if either operand is XR_MM
    mov x12, 0                  // 0=none, 1=o0 is mm, 2=o1 is mm
    cmp x4, x86_enc.XOP_REG
    b.ne .mdq_mm_o1
    ldr x6, [x23, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_MM
    b.ne .mdq_mm_o1
    mov x12, 1
    b .mdq_mm_go
.mdq_mm_o1:
    cmp x5, x86_enc.XOP_REG
    b.ne .mdq_xmm
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_MM
    b.ne .mdq_xmm
    mov x12, 2
.mdq_mm_go:
    // MMX movd (x11==0) or movq (x11==1)
    cbnz x11, .mdq_mm_q
    // movd mm, r/m32 (0F 6E) or movd r/m32, mm (0F 7E)
    mov x13, x23                // mm_op
    mov x14, x24                // rm_op
    mov x15, 0x6e
    cmp x12, 1
    b.eq .mdq_mm_em
    mov x13, x24
    mov x14, x23
    mov x15, 0x7e
.mdq_mm_em:
    stp x13, x14, [sp, -32]!
    str x15, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x15, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, 1
    mov x2, x15
    bl set_legacy_op
    ldp x13, x14, [sp]
    ldr x0, [sp, 32 + 104]
    ldr x1, [x13, x86_enc.XO_RCLS]
    ldr x2, [x13, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x13, x14, [sp]
    add sp, sp, 32
    mov x0, x19
    mov x1, x14
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_GP32
    mov x6, 4
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.mdq_mm_q:
    // movq with MMX: check if other operand is GP64 (REX.W 0F 6E/7E) or MM/MEM (0F 6F/7F)
    mov x13, x23                // mm_op
    mov x14, x24                // other_op
    mov x15, 0                  // is_store
    cmp x12, 1
    b.eq .mdq_mmq_chk
    mov x13, x24
    mov x14, x23
    mov x15, 1
.mdq_mmq_chk:
    ldr x6, [x14, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .mdq_mmq_6f
    ldr x7, [x14, x86_enc.XO_RCLS]
    cmp x7, x86_enc.XR_GP64
    b.ne .mdq_mmq_6f
    cmp x20, 64
    b.ne .unhandled
    // movq mm, r64 (REX.W 0F 6E) or movq r64, mm (REX.W 0F 7E)
    mov x6, 0x6e
    mov x7, 0x7e
    cmp x15, 0
    csel x15, x7, x6, ne
    stp x13, x14, [sp, -32]!
    str x15, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 32 + 104]
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8               // REX.W
    str x4, [x0, x86_enc.ES_REX]
    ldr x15, [sp, 16]
    mov x1, 1
    mov x2, x15
    bl set_legacy_op
    ldp x13, x14, [sp]
    ldr x0, [sp, 32 + 104]
    ldr x1, [x13, x86_enc.XO_RCLS]
    ldr x2, [x13, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x13, x14, [sp]
    add sp, sp, 32
    mov x0, x19
    mov x1, x14
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_GP64
    mov x6, -1
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.mdq_mmq_6f:
    // movq mm, mm/m64 (0F 6F) or movq m64, mm (0F 7F)
    mov x6, 0x6f
    mov x7, 0x7f
    cmp x15, 0
    csel x15, x7, x6, ne
    stp x13, x14, [sp, -32]!
    str x15, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x15, [sp, 16]
    ldr x0, [sp, 32 + 104]
    mov x1, 1
    mov x2, x15
    bl set_legacy_op
    ldp x13, x14, [sp]
    ldr x0, [sp, 32 + 104]
    ldr x1, [x13, x86_enc.XO_RCLS]
    ldr x2, [x13, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldp x13, x14, [sp]
    add sp, sp, 32
    mov x0, x19
    mov x1, x14
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_MM
    mov x6, 8
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.mdq_xmm:
    // Case 1a: movq xmm, xmm/m64 -> F3 0F 7E / VEX.128.F3.0F.W0 7E
    // Case 1b: movq m64, xmm     -> 66 0F D6 / VEX.128.66.0F.W0 D6
    cbz x11, .mdq_c2
    cmp x4, x86_enc.XOP_REG
    b.ne .mdq_1b
    ldr x6, [x23, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_XMM
    b.ne .mdq_c2
    cmp x5, x86_enc.XOP_MEM
    b.eq .mdq_1a_go
    cmp x5, x86_enc.XOP_REG
    b.ne .mdq_c2
    ldr x7, [x24, x86_enc.XO_RCLS]
    cmp x7, x86_enc.XR_XMM
    b.ne .mdq_c2
.mdq_1a_go:
    ldr x0, [sp, 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 104]
    cbz x27, .mdq1_leg
    // Canonical 2-byte VEX for vmovq xmm_lo, xmm_hi -> VEX.128.66.0F.W0 D6 /r (reg=o1, rm=o0)
    ldr x4, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .mdq1_vload
    ldr x4, [x23, x86_enc.XO_RNUM]
    cmp x4, 8
    b.ge .mdq1_vload
    ldr x4, [x24, x86_enc.XO_RNUM]
    cmp x4, 8
    b.lt .mdq1_vload
    mov x1, 1
    mov x2, 1                   // pp=66
    mov x3, 0
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0xd6
    str x4, [x0, x86_enc.ES_OP0]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.mdq1_vload:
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
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, x86_enc.XR_XMM
    mov x6, 8
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.mdq_1b:
    cmp x4, x86_enc.XOP_MEM
    b.ne .mdq_c2
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x7, [x24, x86_enc.XO_RCLS]
    cmp x7, x86_enc.XR_XMM
    b.ne .unhandled
    ldr x0, [sp, 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 104]
    cbz x27, .mdq1b_leg
    mov x1, 1
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0xd6
    str x4, [x0, x86_enc.ES_OP0]
    b .mdq1b_op
.mdq1b_leg:
    mov x1, 1
    bl set_mand_pp
    ldr x0, [sp, 104]
    mov x1, 1
    mov x2, 0xd6
    bl set_legacy_op
.mdq1b_op:
    ldr x0, [sp, 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, -3
    mov x6, 8
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.mdq_c2:
    // Case 2: movd xmm, r/m32 (0x6E) or movq xmm, r64 (0x6E, W=1)
    // Case 3: movd r/m32, xmm (0x7E) or movq r64, xmm (0x7E, W=1)
    cbz x11, .mdq_c2_go
    cmp x20, 64
    b.ne .unhandled
.mdq_c2_go:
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
    mov x6, 4
    mov x7, -1                  // movq here is GP64 reg only (mem handled above)
    cmp x11, 0
    csel x6, x7, x6, ne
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
    // 4e. pextrb(0x14)/pextrw(0x15 or 0xC5 reg)/pextrd(0x16,w=0)/pextrq(0x16,w=1) (3 ops)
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
    cbnz x0, .do_pextr
    add x0, x21, x27
    adr x1, s_extractps
    bl sys.streq
    mov x11, 0x17
    mov x12, 0
    cbz x0, .try_pinsr
.do_pextr:
    cbz x12, .px_m_ok
    cmp x20, 64
    b.ne .unhandled
.px_m_ok:
    ldr x4, [x24, x86_enc.XO_KIND]
    ldr x5, [x25, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_IMM
    b.ne .unhandled
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .px_src_ok
    cmp x4, x86_enc.XR_MM
    b.ne .unhandled
    cbnz x27, .unhandled        // MMX pextrw is legacy only
    cmp x11, 0x15
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled             // MMX pextrw has no memory dst
.px_src_ok:
    stp x11, x12, [sp, -32]!
    ldr x0, [x25, x86_enc.XO_BASE_CLS]
    bl expr.eval
    cbz x3, .px_err
    bl check_imm8
    cbz x1, .px_unh
    str x0, [sp, 16]
    ldp x11, x12, [sp]
    // Canonical SSE2/AVX pextrw r32/64, xmm, imm8 -> 66 0F C5 /r ib (reg=gpr, rm=xmm)
    cmp x11, 0x15
    b.ne .px_3a
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .px_3a
    ldr x5, [x23, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_GP32
    b.eq .px_c5
    cmp x5, x86_enc.XR_GP64
    b.ne .px_unh
    cmp x20, 64
    b.ne .px_unh
.px_c5:
    ldr x0, [sp, 32 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x0, [sp, 32 + 104]
    cbz x27, .px_c5_leg
    mov x1, 1
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
    bl set_vex
    ldr x0, [sp, 32 + 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_OPLEN]
    mov x4, 0xc5
    str x4, [x0, x86_enc.ES_OP0]
    b .px_c5_app
.px_c5_leg:
    ldr x4, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_MM
    b.eq .px_c5_npp
    mov x1, 1
    bl set_mand_pp
.px_c5_npp:
    ldr x0, [sp, 32 + 104]
    mov x1, 1
    mov x2, 0xc5
    bl set_legacy_op
.px_c5_app:
    ldr x0, [sp, 32 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x0, [sp, 32 + 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_rm_reg
    ldr x6, [sp, 16]
    add sp, sp, 32
    ldr x0, [sp, 104]
    mov x4, 1
    str x4, [x0, x86_enc.ES_IBYTES]
    str x6, [x0, x86_enc.ES_IVAL]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret
.px_3a:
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
    ldp x11, x12, [sp]
    // expect_rcls & expect_msz by op/w
    mov x5, -4                  // pextrb: GP32/GP64
    mov x6, 1
    cmp x11, 0x14
    b.eq .px_rm
    mov x5, -3                  // pextrw (mem): MEM ONLY
    mov x6, 2
    cmp x11, 0x15
    b.eq .px_rm
    mov x5, -4                  // extractps: GP32/GP64, m32
    mov x6, 4
    cmp x11, 0x17
    b.eq .px_rm
    mov x5, x86_enc.XR_GP32     // pextrd
    mov x6, 4
    cbz x12, .px_rm
    mov x5, x86_enc.XR_GP64     // pextrq
    mov x6, 8
.px_rm:
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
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
.px_unh:
    add sp, sp, 32
    b .unhandled
.px_err:
    add sp, sp, 32
    b .err_ret

.try_pinsr:
    // 4f. pinsrb(map=3,op=0x20), pinsrw(map=1,op=0xC4), pinsrd(map=3,op=0x22,w=0), pinsrq(map=3,op=0x22,w=1)
    add x4, x27, 3              // expect 3 (SSE) or 4 (VEX)
    cmp x22, x4
    b.ne .try_mmx_misc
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
    cbz x0, .try_mmx_misc
.do_pinsr:
    tbz x12, 8, .pi_m_ok
    cmp x20, 64
    b.ne .unhandled
.pi_m_ok:
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_XMM
    b.eq .pi_dst_ok
    cmp x4, x86_enc.XR_MM
    b.ne .unhandled
    cbnz x27, .unhandled
    cmp x11, 0xc4               // MMX pinsrw only
    b.ne .unhandled
.pi_dst_ok:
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
    bl check_imm8
    cbz x1, .pi_unh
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
    ldr x4, [x23, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_MM
    b.eq .pi_npp
    mov x1, 1
    bl set_mand_pp
.pi_npp:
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
    ldp x11, x12, [sp]
    mov x5, -4                  // pinsrb/pinsrw: GP32/GP64
    mov x6, 1
    cmp x11, 0x20
    b.eq .pi_rm
    mov x6, 2
    cmp x11, 0xc4
    b.eq .pi_rm
    mov x5, x86_enc.XR_GP32     // pinsrd
    mov x6, 4
    tbz x12, 8, .pi_rm
    mov x5, x86_enc.XR_GP64     // pinsrq
    mov x6, 8
.pi_rm:
    mov x0, x19
    ldr x1, [sp, 16]            // src
    mov x2, x20
    ldr x3, [sp, 32 + 104]
    ldr x4, [sp, 32 + 88]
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
.pi_unh:
    add sp, sp, 32
    b .unhandled
.pi_err:
    add sp, sp, 32
    b .err_ret

.try_mmx_misc:
    // 4g. 2-op legacy-only MMX/SSE bridge & movnti:
    //     movnti m32/64, r32/64 (0F C3)
    //     movq2dq xmm, mm (F3 0F D6), movdq2q mm, xmm (F2 0F D6)
    //     cvtpi2ps xmm, mm/m64 (0F 2A), cvtpi2pd xmm, mm/m64 (66 0F 2A)
    //     cvttps2pi mm, xmm/m64 (0F 2C), cvtps2pi mm, xmm/m64 (0F 2D)
    //     cvttpd2pi mm, xmm/m128 (66 0F 2C), cvtpd2pi mm, xmm/m128 (66 0F 2D)
    cbnz x27, .unhandled
    cmp x22, 2
    b.ne .unhandled
    mov x0, x21
    adr x1, s_movnti
    bl sys.streq
    cbz x0, .try_mmx_br
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x6, [x24, x86_enc.XO_RCLS]
    cmp x6, x86_enc.XR_GP32
    b.eq .mnti_ok
    cmp x6, x86_enc.XR_GP64
    b.ne .unhandled
    cmp x20, 64
    b.ne .unhandled
.mnti_ok:
    mov x11, 4
    mov x12, 8
    cmp x6, x86_enc.XR_GP64
    csel x11, x12, x11, eq      // msz = 4 or 8
    str x11, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x11, [sp]
    ldr x0, [sp, 16 + 104]
    cmp x11, 8
    b.ne .mnti_nw
    ldr x4, [x0, x86_enc.ES_REX]
    orr x4, x4, 8
    str x4, [x0, x86_enc.ES_REX]
.mnti_nw:
    mov x1, 1
    mov x2, 0xc3
    bl set_legacy_op
    ldr x0, [sp, 16 + 104]
    ldr x1, [x24, x86_enc.XO_RCLS]
    ldr x2, [x24, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x6, [sp], 16
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    mov x5, -3
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

.try_mmx_br:
    // Table entry (16 bytes): [0]=name, [8]=op(0..7) | pp(8..9) | dst_cls(16..23) | src_cls(24..31) | msz(32..39, 0xFF=reg-only)
    adr x9, mmx_br_tbl
.mbr_loop:
    ldr x1, [x9]
    cbz x1, .unhandled
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .mbr_hit
    add x9, x9, 16
    b .mbr_loop
.mbr_hit:
    ldr x10, [x9, 8]
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    lsr x5, x10, 16
    and x5, x5, 255             // dst_cls
    cmp x4, x5
    b.ne .unhandled
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x10, [sp]
    ldr x0, [sp, 16 + 104]
    lsr x1, x10, 8
    and x1, x1, 3               // pp
    bl set_mand_pp
    ldr x10, [sp]
    ldr x0, [sp, 16 + 104]
    mov x1, 1
    and x2, x10, 255            // op
    bl set_legacy_op
    ldr x0, [sp, 16 + 104]
    ldr x1, [x23, x86_enc.XO_RCLS]
    ldr x2, [x23, x86_enc.XO_RNUM]
    bl x86_enc.es_apply_reg_fld
    ldr x10, [sp], 16
    lsr x5, x10, 24
    and x5, x5, 255             // src_cls
    lsr x6, x10, 32
    and x6, x6, 255             // msz (0xFF -> -1 reg-only)
    cmp x6, 0xff
    b.ne .mbr_rm
    mov x6, -1
.mbr_rm:
    mov x0, x19
    mov x1, x24
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    bl apply_rm_op
    cbz x0, .unhandled
    cmp x0, 2
    b.eq .err_ret
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    bl finish_cand
    b .ret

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

// Helper: out_mm(x0=idx) -> outputs "mm0".."mm7"
out_mm:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    and x19, x0, 7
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

    // ---- 1-op / legacy specials: emms (0F 77), [v]ldmxcsr/[v]stmxcsr (AE /2,/3), clflush (AE /7), prefetch* (18 /0..3), movnti (0F C3) ----
    cmp x20, 1
    b.ne .d_vex_sp
    cbnz x21, .d_vex_sp
    cmp x22, 0xae
    b.eq .d_mxcsr
    cbnz x23, .d_vex_sp
    cmp x22, 0x77
    b.ne .d_chk_c3
    adr x0, s_emms
    bl sys.out_cstr
    b .d_ok
.d_chk_c3:
    cmp x22, 0xc3
    b.ne .d_chk_pf
    // 0F C3: movnti m32/64, r32/64 (mod != 3)
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.eq .d_fail
    mov x5, 4
    mov x6, 8
    tst x24, 0x800              // REX.W
    csel x5, x6, x5, ne
    str x5, [sp, -16]!
    mov x0, x19
    mov x1, x5
    mov x2, 0
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x5, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x5, [sp, 16]
    adr x0, s_movnti
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 16]
    ldr x1, [sp]
    mov x2, 1
    bl x86_dis.gp_name
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok
.d_chk_pf:
    cmp x22, 0x18
    b.ne .d_vex_sp
    // prefetch* (mod != 3, ext 0..3)
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.eq .d_fail
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 3
    b.gt .d_fail
    mov x0, x19
    mov x1, 1
    mov x2, 0
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x4, s_prefetchnta
    cmp x1, 0
    b.eq .d_pf_nm
    adr x4, s_prefetcht0
    cmp x1, 1
    b.eq .d_pf_nm
    adr x4, s_prefetcht1
    cmp x1, 2
    b.eq .d_pf_nm
    adr x4, s_prefetcht2
.d_pf_nm:
    mov x0, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .d_ok
.d_mxcsr:
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.eq .d_fail
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 2
    b.eq .d_mx_go
    cmp w7, 3
    b.eq .d_mx_go
    cbnz x23, .d_fail
    cmp w7, 7
    b.ne .d_fail
    // clflush m8
    mov x0, x19
    mov x1, 1
    mov x2, 0
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    str x2, [sp, -16]!
    adr x0, s_clflush
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .d_ok
.d_mx_go:
    cbz x23, .d_mx_dec
    cbnz x27, .d_fail           // vldmxcsr/vstmxcsr require vvvv==0
.d_mx_dec:
    mov x0, x19
    mov x1, 4
    mov x2, 0
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    and x1, x1, 7
    stp x1, x2, [sp, -16]!
    cbz x23, .d_mx_nv
    mov w0, 'v'
    bl sys.out_push_byte
.d_mx_nv:
    adr x0, s_ldmxcsr
    adr x1, s_stmxcsr
    ldr x4, [sp]
    cmp x4, 3
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok

.d_vex_sp:
    // ---- VEX-only specials ----
    cbz x23, .d_shifts
    // vzeroupper / vzeroall: map=1, pp=0, op=0x77, vvvv==0
    cmp x20, 1
    b.ne .d_fma
    cbnz x21, .d_fma
    cmp x22, 0x77
    b.ne .d_fma
    cbnz x27, .d_fail
    adr x0, s_vzeroupper
    adr x1, s_vzeroall
    cmp x25, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .d_ok

.d_fma:
    // FMA3: map=2, pp=1, op in 96..9F / A6..AF / B6..BF; Gathers: op in 90..93
    cmp x20, 2
    b.ne .d_vpermq
    cmp x21, 1
    b.ne .d_vpermq
    cmp x22, 0x90
    b.lt .d_bcast
    cmp x22, 0x93
    b.le .d_gather
    cmp x22, 0x96
    b.eq .d_fma_as
    cmp x22, 0x97
    b.eq .d_fma_as
    cmp x22, 0xa6
    b.eq .d_fma_as
    cmp x22, 0xa7
    b.eq .d_fma_as
    cmp x22, 0xb6
    b.eq .d_fma_as
    cmp x22, 0xb7
    b.eq .d_fma_as
    and x4, x22, 0xf8
    cmp x4, 0x98
    b.eq .d_fma_go
    cmp x4, 0xa8
    b.eq .d_fma_go
    cmp x4, 0xb8
    b.ne .d_bcast
    b .d_fma_go
.d_fma_as:
    // vfmaddsub(even) / vfmsubadd(odd) 132(9x)/213(Ax)/231(Bx) ps(W=0)/pd(W=1)
    mov x0, x19
    mov x1, x26
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_vfmaddsub
    adr x1, s_vfmsubadd
    tst x22, 1
    csel x0, x1, x0, ne
    bl sys.out_cstr
    adr x0, s_132
    cmp x22, 0xa0
    b.lt .dfas_o
    adr x0, s_213
    cmp x22, 0xb0
    b.lt .dfas_o
    adr x0, s_231
.dfas_o:
    bl sys.out_cstr
    mov w0, 'p'
    bl sys.out_push_byte
    lsr x4, x24, 37
    and x4, x4, 1
    mov w0, 's'
    mov w1, 'd'
    cmp x4, 0
    csel w0, w1, w0, ne
    bl sys.out_push_byte
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .d_ok

.d_gather:
    // AVX2 VSIB gathers: map=2, pp=1, op=0x90..0x93
    // Decode ModRM (must have mod != 3 and rm == 4) + SIB + disp
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_fail
    mov x4, x0                  // modrm
    lsr x5, x4, 6               // mod (0..2)
    cmp x5, 3
    b.eq .d_fail
    and x6, x4, 7               // rm (must be 4 = SIB)
    cmp x6, 4
    b.ne .d_fail
    lsr x7, x4, 3
    and x7, x7, 7               // dst_reg
    lsr x8, x24, 8              // rex
    tst x8, 4
    b.eq .dg_nr
    orr x7, x7, 8
.dg_nr:
    stp x5, x7, [sp, -48]!      // [sp]=mod, [sp+8]=dst_reg
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .dg_fail
    mov x9, x0                  // sib
    str x9, [sp, 16]            // [sp+16]=sib
    // Determine disp bytes: mod==0 && (base==5) -> 4; mod==1 -> 1; mod==2 -> 4; else 0
    ldr x5, [sp]                // mod
    and x6, x9, 7               // base_low
    mov x10, 0                  // has_disp (0=no, 1=yes)
    mov x11, 0                  // disp_val (signed)
    cbnz x5, .dg_dm12
    cmp x6, 5
    b.ne .dg_ddone
    mov x0, x19
    bl x86_dis.dec_u32
    cbz x1, .dg_fail
    sxtw x11, w0
    mov x10, 1
    b .dg_ddone
.dg_dm12:
    cmp x5, 1
    b.ne .dg_dm2
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .dg_fail
    sxtb x11, w0
    mov x10, 1
    b .dg_ddone
.dg_dm2:
    mov x0, x19
    bl x86_dis.dec_u32
    cbz x1, .dg_fail
    sxtw x11, w0
    mov x10, 1
.dg_ddone:
    stp x10, x11, [sp, 24]      // [sp+24]=has_disp, [sp+32]=disp_val
    // Compute name, dst_is_ymm, idx_is_ymm from op(0x90..0x93), W, L(x25)
    lsr x12, x24, 37
    and x12, x12, 1             // W
    // Index into gather_tbl: ((op - 0x90)*2 + W) * 16
    sub x4, x22, 0x90
    lsl x4, x4, 1
    add x4, x4, x12
    lsl x4, x4, 4
    adr x5, gather_tbl
    ldr x0, [x5, x4]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    // dst_is_ymm: 0 if (op&1)==1 && W==0 (qd/qps), else x25
    // idx_is_ymm: 0 if (op&1)==0 && W==1 (dq/dpd), else x25
    lsr x12, x24, 37
    and x12, x12, 1             // W
    mov x13, x25                // dst_is_ymm
    tst x22, 1
    b.eq .dg_di
    cbnz x12, .dg_di
    mov x13, 0
.dg_di:
    mov x14, x25                // idx_is_ymm
    tst x22, 1
    b.ne .dg_out
    cbz x12, .dg_out
    mov x14, 0
.dg_out:
    stp x13, x14, [sp, -16]!    // [sp]=dst_is_ymm, [sp+8]=idx_is_ymm (all prior slots +16)
    mov x0, x13
    ldr x1, [sp, 16 + 8]        // dst_reg
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov w0, '['
    bl sys.out_push_byte
    // Optional base GP reg (unless mod==0 && base_low==5)
    ldr x5, [sp, 16 + 0]        // mod
    ldr x9, [sp, 16 + 16]       // sib
    and x6, x9, 7               // base_low
    cbnz x5, .dg_has_b
    cmp x6, 5
    b.eq .dg_no_b
.dg_has_b:
    lsr x8, x24, 8              // rex
    tst x8, 1
    b.eq .dg_nb
    orr x6, x6, 8
.dg_nb:
    str x6, [sp, -16]!
    mov x0, x19
    bl x86_dis.dec_asize        // 32 or 64
    lsr x0, x0, 3               // 4 or 8
    ldr x1, [sp], 16
    mov x2, 1
    bl x86_dis.gp_name
    bl sys.out_cstr
    adr x0, s_plus
    bl sys.out_cstr
.dg_no_b:
    // Vector index reg
    ldr x9, [sp, 16 + 16]       // sib
    lsr x1, x9, 3
    and x1, x1, 7
    lsr x8, x24, 8              // rex
    tst x8, 2
    b.eq .dg_nx
    orr x1, x1, 8
.dg_nx:
    ldr x0, [sp, 8]             // idx_is_ymm
    bl out_vreg
    // Scale (*2, *4, *8)
    ldr x9, [sp, 16 + 16]       // sib
    lsr x4, x9, 6
    cbz x4, .dg_disp_out
    mov w0, '*'
    bl sys.out_push_byte
    mov x5, 1
    lsl x0, x5, x4
    bl sys.out_dec
.dg_disp_out:
    ldr x10, [sp, 16 + 24]      // has_disp
    ldr x11, [sp, 16 + 32]      // disp_val
    cbz x10, .dg_close_m
    cbz x11, .dg_close_m
    cmp x11, 0
    b.lt .dg_dneg
    adr x0, s_plus
    bl sys.out_cstr
    ldr x0, [sp, 16 + 32]
    bl sys.out_hex
    b .dg_close_m
.dg_dneg:
    adr x0, s_minus
    bl sys.out_cstr
    ldr x11, [sp, 16 + 32]
    neg x0, x11
    bl sys.out_hex
.dg_close_m:
    mov w0, ']'
    bl sys.out_push_byte
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp]                // dst_is_ymm (same as mask_is_ymm)
    mov x1, x27                 // vvvv = mask
    bl out_vreg
    add sp, sp, 64
    b .d_ok
.dg_fail:
    add sp, sp, 48
    b .d_fail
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
    // Broadcasts: map=2, pp=1, op=18/19/1A/5A/78/79/58/59 (all require vvvv==0, W==0)
    adr x4, s_vbroadcastss
    cmp x22, 0x18
    b.eq .dbc_w0
    adr x4, s_vbroadcastsd
    cmp x22, 0x19
    b.eq .dbc_256
    adr x4, s_vbroadcastf128
    cmp x22, 0x1a
    b.eq .dbc_m256
    adr x4, s_vbroadcasti128
    cmp x22, 0x5a
    b.eq .dbc_m256
    adr x4, s_vpbroadcastb
    cmp x22, 0x78
    b.eq .dbc_w0
    adr x4, s_vpbroadcastw
    cmp x22, 0x79
    b.eq .dbc_w0
    adr x4, s_vpbroadcastd
    cmp x22, 0x58
    b.eq .dbc_w0
    adr x4, s_vpbroadcastq
    cmp x22, 0x59
    b.eq .dbc_w0
    b .d_bcast_next
.dbc_m256:
    // vbroadcastf128/i128: L==1, mod!=3, vvvv==0, W==0
    cbz x25, .d_fail
    ldr x5, [x19, x86_dis.DC_POS]
    ldr x6, [x19, x86_dis.DC_LEN]
    cmp x5, x6
    b.ge .d_fail
    ldr x7, [x19, x86_dis.DC_CODE]
    ldrb w7, [x7, x5]
    and w7, w7, 0xc0
    cmp w7, 0xc0
    b.eq .d_fail
    b .dbc_w0
.dbc_256:
    cbz x25, .d_fail
.dbc_w0:
    cbnz x27, .d_fail
    tbnz x24, 37, .d_fail
    b .dbc_go
.d_bcast_next:
    // vpermd(0x36) / vpermps(0x16): map=2, pp=1, L=1, W=0
    adr x4, s_vpermd
    cmp x22, 0x36
    b.eq .d_vpd_chk
    adr x4, s_vpermps
    cmp x22, 0x16
    b.ne .d_vpil_r
.d_vpd_chk:
    cbz x25, .d_fail
    tbnz x24, 37, .d_fail
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 32
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldr x4, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    str x4, [sp, 16]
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
    ldp x1, x2, [sp]
    add sp, sp, 32
    mov x0, x2
    bl sys.out_cstr
    b .d_ok
.d_vpil_r:
    // vpermilps(0x0C) / vpermilpd(0x0D): map=2, pp=1, L=0|1
    adr x4, s_vpermilps
    cmp x22, 0x0c
    b.eq .dvpil_r_go
    adr x4, s_vpermilpd
    cmp x22, 0x0d
    b.eq .dvpil_r_go
    // vmaskmovps(2C/2E), vmaskmovpd(2D/2F), vpmaskmovd(8C/8E,W=0), vpmaskmovq(8C/8E,W=1)
    mov x5, 0                   // is_store
    adr x4, s_vmaskmovps
    cmp x22, 0x2c
    b.eq .d_vmm_go
    mov x5, 1
    cmp x22, 0x2e
    b.eq .d_vmm_go
    mov x5, 0
    adr x4, s_vmaskmovpd
    cmp x22, 0x2d
    b.eq .d_vmm_go
    mov x5, 1
    cmp x22, 0x2f
    b.eq .d_vmm_go
    adr x4, s_vpmaskmovd
    adr x6, s_vpmaskmovq
    tst x24, 1 << 37            // vex_w
    csel x4, x6, x4, ne
    mov x5, 0
    cmp x22, 0x8c
    b.eq .d_vmm_go
    mov x5, 1
    cmp x22, 0x8e
    b.ne .d_shifts
.d_vmm_go:
    // vmaskmovps/pd require W==0; all v[p]maskmov* require mod!=3 (memory only)
    cmp x22, 0x80
    b.ge .dvmm_mchk
    tbnz x24, 37, .d_fail
.dvmm_mchk:
    ldr x6, [x19, x86_dis.DC_POS]
    ldr x7, [x19, x86_dis.DC_LEN]
    cmp x6, x7
    b.ge .d_fail
    ldr x8, [x19, x86_dis.DC_CODE]
    ldrb w8, [x8, x6]
    and w8, w8, 0xc0
    cmp w8, 0xc0
    b.eq .d_fail
    stp x4, x5, [sp, -16]!
    mov x0, x19
    mov x1, x26
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    ldp x4, x5, [sp], 16
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    stp x4, x5, [sp, 16]
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x5, [sp, 24]            // is_store
    cbnz x5, .dvmm_st
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 32
    b .d_ok
.dvmm_st:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    add sp, sp, 32
    b .d_ok
.dvpil_r_go:
    tbnz x24, 37, .d_fail       // vpermilps/pd require W==0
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
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp]
    add sp, sp, 32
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
    // vpermilps(0x04) / vpermilpd(0x05) imm8 (L=0|1)
    adr x4, s_vpermilps
    cmp x22, 0x04
    b.eq .d_vpil_i
    adr x4, s_vpermilpd
    cmp x22, 0x05
    b.eq .d_vpil_i
    // vcvtps2ph: map=3, pp=1, op=0x1D, L=0|1, W=0, vvvv=0
    cmp x22, 0x1d
    b.ne .d_vbv_chk
    cbnz x27, .d_fail
    tbnz x24, 37, .d_fail
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 1
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -32]!
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop4_fail
    str x0, [sp, 16]
    adr x0, s_vcvtps2ph
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 16]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok
.d_vbv_chk:
    // VEX 4-op variable blends: vblendvps(0x4A), vblendvpd(0x4B), vpblendvb(0x4C)
    adr x4, s_vblendvps
    cmp x22, 0x4a
    b.eq .d_vbv_go
    adr x4, s_vblendvpd
    cmp x22, 0x4b
    b.eq .d_vbv_go
    adr x4, s_vpblendvb
    cmp x22, 0x4c
    b.ne .d_vpq_256
.d_vbv_go:
    tbnz x24, 37, .d_fail       // vblendvps/pd/vpblendvb require W==0
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x26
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
    lsr x0, x0, 4
    and x0, x0, 15
    str x0, [sp, 24]
    ldr x0, [sp, 16]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    mov x0, x25
    ldr x1, [sp, 24]
    bl out_vreg
    add sp, sp, 32
    b .d_ok
.d_vpil_i:
    cbnz x27, .d_fail           // vpermilps/pd imm8 require vvvv==0, W==0
    tbnz x24, 37, .d_fail
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x26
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
    mov x0, x25
    ldr x1, [sp]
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
.d_vpq_256:
    cbz x25, .d_shifts
    // vpermq (0x00) / vpermpd (0x01): W=1
    adr x4, s_vpermq
    cbz x22, .d_vpq_go
    adr x4, s_vpermpd
    cmp x22, 0x01
    b.ne .d_vp2
.d_vpq_go:
    cbnz x27, .d_fail
    tbz x24, 37, .d_fail
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, 32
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
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]
    bl sys.out_hex
    add sp, sp, 32
    b .d_ok
.d_vp2:
    // vperm2f128(06), vperm2i128(46), vinserti128(38), vinsertf128(18)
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
    adr x4, s_vinsertf128
    cmp x22, 0x18
    b.eq .dvp2_go
    // vextractf128(19), vextracti128(39)
    adr x4, s_vextractf128
    cmp x22, 0x19
    b.eq .dvex_go
    adr x4, s_vextracti128
    cmp x22, 0x39
    b.ne .d_shifts
.dvex_go:
    cbnz x27, .d_fail
    tbnz x24, 37, .d_fail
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
    tbnz x24, 37, .d_fail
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

    // ---- Packed Shifts imm8 (map=1, pp=1 [or pp=0 legacy MMX], op=71/72/73) ----
.d_shifts:
    cmp x20, 1
    b.ne .d_pextr
    cmp x21, 1
    b.eq .d_sh_chk71
    cbnz x21, .d_cvt
    cbnz x23, .d_msk            // VEX never has pp=0 shifts
.d_sh_chk71:
    cmp x22, 0x71
    b.lt .d_sh_rm
    cmp x22, 0x73
    b.gt .d_sh_rm
    // Immediate shifts require mod == 3
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.ne .d_fail
    mov x0, x19
    mov x1, x26
    mov x2, 2
    mov x4, 4
    cbnz x21, .dsh_m2
    mov x1, 8
    mov x2, x4                  // MMX: is_mm_rm
.dsh_m2:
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
    adr x5, s_psllq
    cmp x4, 6
    b.eq .dsh_got
    cbz x21, .d_pop2_fail       // MMX has no psrldq/pslldq
    adr x5, s_psrldq
    cmp x4, 3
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
    cbnz x21, .dshr_m2
    mov x1, 8
    mov x2, 4                   // MMX
.dshr_m2:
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
    cbnz x21, .dshr_v
    ldr x0, [sp]
    bl out_mm
    b .dshr_cm
.dshr_v:
    mov x0, x25
    ldr x1, [sp]
    bl out_vreg
.dshr_cm:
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
    cbnz x27, .d_fail           // vcvt*2si requires vvvv==0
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
    // F3 0F 7E: movq xmm, xmm/m64; F3 0F D6: movq2dq xmm, mm; F2 0F D6: movdq2q mm, xmm
    cmp x22, 0xd6
    b.ne .d_mqf_7e
    cbnz x23, .d_tbl
    cmp x21, 2
    b.eq .d_movq2dq
    cmp x21, 3
    b.ne .d_tbl
    // F2 0F D6: movdq2q mm, xmm (mod == 3 only)
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.ne .d_fail
    mov x0, x19
    mov x1, 16
    mov x2, 2
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_movdq2q
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp]
    bl out_mm
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok
.d_movq2dq:
    // F3 0F D6: movq2dq xmm, mm (mod == 3 only)
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.ne .d_fail
    mov x0, x19
    mov x1, 8
    mov x2, 4                   // is_mm_rm
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_movq2dq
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
.d_mqf_7e:
    cmp x21, 2
    b.ne .d_tbl
    cmp x22, 0x7e
    b.ne .d_tbl
    cbz x23, .dmqf_dec
    cbnz x27, .d_fail           // vmovq requires vvvv==0, L==0
    cbnz x25, .d_fail
.dmqf_dec:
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
    // Legacy MMX/SSE conversions: 0F/66 2A (cvtpi2ps/pd), 0F/66 2C/2D (cvttps2pi/cvtps2pi/cvttpd2pi/cvtpd2pi)
    cbnz x23, .d_msk_chk
    cmp x22, 0x2a
    b.eq .d_cvtpi
    cmp x22, 0x2c
    b.eq .d_cvt2pi
    cmp x22, 0x2d
    b.eq .d_cvt2pi
    b .d_msk_chk
.d_cvtpi:
    mov x0, x19
    mov x1, 8
    mov x2, 4                   // is_mm_rm
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_cvtpi2ps
    adr x1, s_cvtpi2pd
    cmp x21, 1
    csel x0, x1, x0, eq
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
.d_cvt2pi:
    mov x0, x19
    mov x1, 8
    mov x4, 16
    cmp x21, 1
    csel x1, x4, x1, eq
    mov x2, 2                   // is_xmm_rm
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    cmp x22, 0x2c
    b.ne .dc2p_nt
    adr x0, s_cvttps2pi
    adr x1, s_cvttpd2pi
    b .dc2p_nm
.dc2p_nt:
    adr x0, s_cvtps2pi
    adr x1, s_cvtpd2pi
.dc2p_nm:
    cmp x21, 1
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp]
    bl out_mm
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok
.d_msk_chk:
    adr x4, s_pmovmskb
    cmp x22, 0xd7
    b.ne .d_msk50
    cmp x21, 1
    b.eq .d_msk_go
    cbnz x23, .d_movdq          // VEX has no pp=0 vpmovmskb
    b .d_msk_go
.d_msk50:
    cmp x22, 0x50
    b.ne .d_movdq
    adr x4, s_movmskps
    adr x5, s_movmskpd
    cmp x21, 1
    csel x4, x5, x4, eq
.d_msk_go:
    // movmskps/pd and pmovmskb require mod==3; VEX requires vvvv==0
    cbz x23, .dmsk_mchk
    cbnz x27, .d_fail
.dmsk_mchk:
    ldr x5, [x19, x86_dis.DC_POS]
    ldr x6, [x19, x86_dis.DC_LEN]
    cmp x5, x6
    b.ge .d_fail
    ldr x7, [x19, x86_dis.DC_CODE]
    ldrb w7, [x7, x5]
    and w7, w7, 0xc0
    cmp w7, 0xc0
    b.ne .d_fail
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x26
    mov x2, 2
    cbnz x21, .dmsk_m2
    cmp x22, 0xd7
    b.ne .dmsk_m2
    mov x1, 8
    mov x2, 4                   // MMX pmovmskb
.dmsk_m2:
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
    b.eq .d_movdq_ops
    cbnz x23, .d_tbl            // VEX never has pp=0 movd/movq/pextrw/pinsrw
    // Legacy MMX pp=0: 0F 6F (movq mm, mm/m64), 0F 7F (movq mm/m64, mm)
    cmp x22, 0x6f
    b.eq .d_mm_6f7f
    cmp x22, 0x7f
    b.eq .d_mm_6f7f
.d_movdq_ops:
    cmp x22, 0x6e
    b.eq .d_mdq_go
    cmp x22, 0x7e
    b.eq .d_mdq_go
    cmp x22, 0xd6
    b.eq .d_movq_d6
    cmp x22, 0xc5
    b.eq .d_pextrw_c5
    cmp x22, 0xc4
    b.eq .d_pinsr_go
    b .d_tbl
.d_mm_6f7f:
    mov x0, x19
    mov x1, 8
    mov x2, 4                   // is_mm_rm
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    adr x0, s_movq
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    cmp x22, 0x6f
    b.ne .dmm_7f
    ldr x0, [sp]
    bl out_mm
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 8]
    bl sys.out_cstr
    add sp, sp, 16
    b .d_ok
.dmm_7f:
    ldr x0, [sp, 8]
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp]
    bl out_mm
    add sp, sp, 16
    b .d_ok
.d_movq_d6:
    cbz x21, .d_tbl             // 0F D6 without 66 is invalid
    cbz x23, .dmqd_dec
    cbnz x27, .d_fail           // vmovq requires vvvv==0, L==0
    cbnz x25, .d_fail
.dmqd_dec:
    // 66 0F D6 / VEX.128.66.0F D6: [v]movq xmm/m64, xmm
    mov x0, x19
    mov x1, 8
    mov x2, 2                   // is_xmm_rm=1
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    cbz x23, .dmqd_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dmqd_nv:
    adr x0, s_movq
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
    add sp, sp, 16
    b .d_ok
.d_pextrw_c5:
    // 66 0F C5 / VEX.128.66.0F C5 / 0F C5 (MMX): [v]pextrw r32, xmm/mm, imm8 (mod == 3 only)
    cbz x23, .dpwc_mchk
    cbnz x27, .d_fail
    cbnz x25, .d_fail
.dpwc_mchk:
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.ne .d_fail
    mov x0, x19
    mov x1, 16
    mov x2, 2                   // is_xmm_rm=1
    cbnz x21, .dpwc_m2
    mov x1, 8
    mov x2, 4                   // MMX
.dpwc_m2:
    mov x3, 1
    bl x86_dis.decode_modrm_str
    cbz x0, .d_fail
    stp x1, x2, [sp, -16]!
    mov x0, x19
    bl x86_dis.dec_u8
    cbz x1, .d_pop2_fail
    str x0, [sp, -16]!
    cbz x23, .dpwc_nv
    mov w0, 'v'
    bl sys.out_push_byte
.dpwc_nv:
    adr x0, s_pextrw
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, 4
    ldr x1, [sp, 16]            // reg
    mov x2, 1
    bl x86_dis.gp_name
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp, 24]            // rm (xmm)
    bl sys.out_cstr
    adr x0, s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_hex
    add sp, sp, 16
    b .d_ok
.d_mdq_go:
    mov x4, 0
    cbz x23, .dmd_rw
    cbnz x27, .d_fail           // vmovd/vmovq require vvvv==0, L==0
    cbnz x25, .d_fail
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
    cbnz x21, .dmd_ld_v
    ldr x0, [sp]
    bl out_mm
    b .dmd_ld_rm
.dmd_ld_v:
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
.dmd_ld_rm:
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
    cbnz x21, .dmd_st_v
    ldr x0, [sp]
    bl out_mm
    add sp, sp, 32
    b .d_ok
.dmd_st_v:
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
    cmp x22, 0x17
    b.gt .d_pinsr_chk
    cbz x23, .dpx_v_ok
    cbnz x27, .d_fail           // vpextr*/vextractps require vvvv==0, L==0
    cbnz x25, .d_fail
.dpx_v_ok:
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
    adr x0, s_extractps
    cmp x22, 0x17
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
    cbz x23, .dpi_v_ok
    cbnz x25, .d_fail           // vpinsr* requires L==0
.dpi_v_ok:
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
    cbnz x21, .dpi_dst_v
    ldr x0, [sp]
    bl out_mm
    b .dpi_dst_cm
.dpi_dst_v:
    mov x0, 0
    ldr x1, [sp]
    bl out_vreg
.dpi_dst_cm:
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
    // Check map & pp (or legacy pp==0 with SF_MMX!)
    lsr x4, x10, 16
    and x4, x4, 7
    cmp x4, x20
    b.ne .dt_nx
    lsr x4, x10, 20
    and x4, x4, 3
    cmp x4, x21
    b.eq .dt_pp_ok
    // Legacy MMX match: is_vex==0, pp==0, entry has SF_MMX (bit 38)
    cbnz x23, .dt_nx
    cbnz x21, .dt_nx
    tbz x10, 38, .dt_nx
.dt_pp_ok:
    // Skip VEX-only entries when legacy, and NOVEX entries when VEX
    cbnz x23, .dt_chk_nv
    tbnz x10, 36, .dt_nx
    b .dt_chk_w
.dt_chk_nv:
    tbnz x10, 30, .dt_nx
    tbnz x10, 39, .dt_nx        // SF_MMXONLY never VEX
.dt_chk_w:
    // Disambiguate W=0 vs W=1 for AVX2 variable shifts (map=2, pp=1, op=0x45/0x46/0x47) and vpblendd (map=3, pp=1, op=0x02)
    cbz x23, .dt_chk_dup
    cmp x21, 1
    b.ne .dt_chk_dup
    cmp x20, 2
    b.ne .dt_w_m3
    cmp x22, 0x45
    b.lt .dt_chk_dup
    cmp x22, 0x47
    b.gt .dt_chk_dup
    b .dt_w_cmp
.dt_w_m3:
    cmp x20, 3
    b.ne .dt_chk_dup
    cmp x22, 0x02
    b.ne .dt_chk_dup
.dt_w_cmp:
    lsr x4, x24, 37
    and x4, x4, 1               // vex_w
    lsr x5, x10, 27
    and x5, x5, 1               // SF_W
    cmp x4, x5
    b.ne .dt_nx
.dt_chk_dup:
    // Skip movhlps / movlhps duplicates during scan (disambiguated via mod==3 on movlps/movhps)
    adr x5, s_movhlps
    cmp x1, x5
    b.eq .dt_nx
    adr x5, s_movlhps
    cmp x1, x5
    b.eq .dt_nx
    // Check load op or store_op
    mov x11, 0                  // is_store
    tbnz x10, 37, .dt_chk_st    // SF_STONLY
    and x4, x10, 255
    cmp x4, x22
    b.eq .dt_hit
.dt_chk_st:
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
    b.ge .d_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w6, [x6, x4]
    lsr w6, w6, 6
    cmp w6, 3
    cset x12, eq

    // Enforce mod==3 / mod!=3 constraints
    // SF_STONLY (movnt*) or SF_MEMONLY (movlpd/movhpd/movntdqa/lddqu) -> mod!=3
    // Exception: movlps(0F 12) / movhps(0F 16) with pp==0 & is_store==0 & mod==3 -> movhlps/movlhps
    cbz x12, .dt_chk_ro
    tbnz x10, 37, .d_fail       // SF_STONLY with mod==3 -> #UD
    cbnz x11, .dt_st_m3
    tbz x10, 31, .dt_chk_vex    // not SF_MEMONLY
    // Allow movlps/movhps (map=1, pp=0, op=0x12/0x16) with mod==3 -> movhlps/movlhps
    cmp x20, 1
    b.ne .d_fail
    cbnz x21, .d_fail
    cmp x22, 0x12
    b.eq .dt_chk_vex
    cmp x22, 0x16
    b.eq .dt_chk_vex
    b .d_fail
.dt_st_m3:
    // Store opcodes 0x13/0x17 (movlps/lpd/hps/hpd store) are memory-only!
    cmp x22, 0x13
    b.eq .d_fail
    cmp x22, 0x17
    b.eq .d_fail
    b .dt_chk_vex
.dt_chk_ro:
    tbnz x10, 32, .d_fail       // SF_REGONLY with mod!=3 -> #UD

.dt_chk_vex:
    cbz x23, .dt_dec
    // VEX: check vvvv==0 for 2-op VEX (except 3-op vmovss/vmovsd op=0x10/0x11 with mod==3!)
    tbz x10, 25, .dt_v_chk_l    // not SF_2OP -> vvvv is used (except store_op on vmovlps/lpd/hps/hpd!)
    cbz x27, .dt_v_chk_l
    // vvvv != 0 on SF_2OP: only legal for vmovss/vmovsd (map=1, pp>=2, op=0x10/0x11) when mod==3!
    cbz x12, .d_fail
    cmp x20, 1
    b.ne .d_fail
    cmp x21, 2
    b.lt .d_fail
    cmp x22, 0x10
    b.eq .dt_v_chk_l
    cmp x22, 0x11
    b.eq .dt_v_chk_l
    b .d_fail
.dt_v_chk_l:
    // For 3-op instructions with store_op (vmovlps/lpd/hps/hpd store): vvvv must be 0!
    cbz x11, .dt_v_l2
    tbnz x10, 25, .dt_v_l2
    cbnz x27, .d_fail
.dt_v_l2:
    // VEX.L == 1 on non-SF_256:
    //   - Scalar instructions (SF_MSZ_4/8 with pp>=2, or ucomiss/sd, comiss/sd, roundss/sd) -> VEX.LIG (force is_ymm=0, vsz=16)
    //   - Packed 128-bit-only instructions -> #UD!
    cbz x25, .dt_dec
    tbnz x10, 26, .dt_dec       // SF_256 allows L=1
    lsr x4, x10, 33
    and x4, x4, 7               // SF_MSZ code (3=4B, 4=8B)
    cmp x4, 3
    b.eq .dt_v_lig4
    cmp x4, 4
    b.ne .d_fail
    // SF_MSZ_8: scalar if NOT movlps/lpd/hps/hpd (which are SF_MEMONLY)
    tbnz x10, 31, .d_fail
    b .dt_v_lig
.dt_v_lig4:
    // vinsertps (map=3, op=0x21) is packed 128-bit only (L=1 is #UD)
    cmp x20, 3
    b.ne .dt_v_lig
    cmp x22, 0x21
    b.eq .d_fail
.dt_v_lig:
    mov x25, 0                  // VEX.LIG: always xmm
    mov x26, 16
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
    // Detect MMX decode: is_vex==0 && pp==0 && SF_MMX (bit 38)
    mov x2, 2                   // is_xmm_rm=1
    cbnz x23, .dt_chk_hd
    cbnz x21, .dt_m2
    tbz x10, 38, .dt_m2
    mov x4, 8
    mov x2, 4                   // is_mm_rm=1
    b .dt_m2
.dt_chk_hd:
    // show_sz=1 for VEX SF_HDST memory operands so xmmword/ymmword round-trips
    tbz x10, 28, .dt_m2
    cbnz x12, .dt_m2
    mov x2, 3                   // is_xmm_rm=1 | show_sz=1
.dt_m2:
    stp x1, x10, [sp, -48]!
    stp x11, x12, [sp, 16]
    mov x0, x19
    mov x1, x4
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
    // Check if MMX decode (is_vex==0 && pp==0 && SF_MMX)
    cbnz x23, .dt_dst_v
    cbnz x21, .dt_dst_v
    tbz x10, 38, .dt_dst_v
    ldr x0, [sp, 48]
    bl out_mm
    b .dt_dst_cm
.dt_dst_v:
    // dst_is_ymm = half_dst ? 0 : is_ymm
    mov x0, x25
    tbz x10, 28, .dt_dv
    mov x0, 0
.dt_dv:
    ldr x1, [sp, 48]            // reg
    bl out_vreg
.dt_dst_cm:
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
    // Print implicit ", xmm0" for legacy pblendvb(10)/blendvps(14)/blendvpd(15)/sha256rnds2(cb)
    cbnz x23, .dt_chk_imm
    tbz x10, 30, .dt_chk_imm    // SF_NOVEX
    cmp x20, 2
    b.ne .dt_chk_imm
    cmp x22, 0x10
    b.eq .dt_ix0
    cmp x22, 0x14
    b.eq .dt_ix0
    cmp x22, 0x15
    b.eq .dt_ix0
    cmp x22, 0xcb
    b.ne .dt_chk_imm
.dt_ix0:
    adr x0, s_cm_xmm0
    bl sys.out_cstr
.dt_chk_imm:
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
    // Special: VEX vmovss/vmovsd store op 0x11 with mod==3 -> 3-op xmm(rm), xmm(vvvv), xmm(reg)!
    cbz x23, .dt_st_nvv
    cmp x20, 1
    b.ne .dt_st_nvv
    cmp x22, 0x11
    b.ne .dt_st_nvv
    cmp x21, 2
    b.lt .dt_st_nvv
    ldr x12, [sp, 40]
    cbz x12, .dt_st_nvv
    mov x0, 0
    mov x1, x27
    bl out_vreg
    adr x0, s_cm
    bl sys.out_cstr
.dt_st_nvv:
    ldr x10, [sp, 24]
    cbnz x23, .dt_st_v
    cbnz x21, .dt_st_v
    tbz x10, 38, .dt_st_v
    ldr x0, [sp, 48]
    bl out_mm
    add sp, sp, 64
    b .d_ok
.dt_st_v:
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
