// Sapphire Advisor — Proven Optimization Rules (AArch64 & x86-64)

// ============================================================================
// Core Proven Optimization Rules
// ============================================================================

align 4
// check_zero_branch(x0=AdviseCtx*) — AArch64: cmp Xn/Wn, #0 + b.eq/b.ne -> cbz/cbnz
check_zero_branch:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .czb_ret
    ldr x1, [x19, advise.AC_CFG_CONV]
    cbz x1, .czb_ret
    adr x0, d_r_zbr
    bl advise.is_rule_hidden
    cbnz x0, .czb_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    ldr x22, [x19, advise.AC_SYM2STMT]
    mov x23, 0
.czb_lp:
    cmp x23, x20
    b.ge .czb_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0                 // bs
    ldr x1, [x24, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .czb_nx
    ldr x1, [x24, sapphire.SN_SUGAR]
    cbnz x1, .czb_nx
    ldr x25, [x24, sapphire.SN_ARG1]
    cbz x25, .czb_nx
    ldr x0, [x25, a64_enc.AI_MNEM]
    cbz x0, .czb_nx
    adr x1, d_m_beq
    bl sys.streq
    mov x26, 1                  // is_eq = 1
    cbnz x0, .czb_chk_op
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, d_m_bne
    bl sys.streq
    cbz x0, .czb_nx
    mov x26, 0                  // is_eq = 0
.czb_chk_op:
    ldr x1, [x25, a64_enc.AI_NOPS]
    cmp x1, 1
    b.ne .czb_nx
    add x2, x25, a64_enc.AI_OPS
    ldr x3, [x2, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .czb_nx
    // Find single-entry previous instruction
    mov x0, x19
    mov x1, x23
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .czb_nx
    bl core.stmt_ptr
    mov x27, x0                 // cs_st
    ldr x1, [x27, sapphire.SN_SUGAR]
    cbnz x1, .czb_nx
    ldr x9, [x27, sapphire.SN_ARG1]
    cbz x9, .czb_nx
    ldr x0, [x9, a64_enc.AI_MNEM]
    adr x1, advise.m_cmp
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbz x0, .czb_nx
    ldr x1, [x9, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .czb_nx
    add x2, x9, a64_enc.AI_OPS
    ldr x3, [x2, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .czb_nx
    ldr x4, [x2, a64_enc.AO_A]  // rcls
    ldr x5, [x2, a64_enc.AO_B]  // rnum
    cmp x4, a64_enc.RCLS_X
    b.eq .czb_r_ok
    cmp x4, a64_enc.RCLS_W
    b.ne .czb_nx
.czb_r_ok:
    cmp x5, 30
    b.hi .czb_nx
    add x6, x2, a64_enc.AO_SIZE
    ldr x3, [x6, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .czb_nx
    stp x4, x5, [sp, -16]!
    mov x0, x27
    ldr x1, [x6, a64_enc.AO_E]
    bl advise.eval_pure_i64
    ldp x4, x5, [sp], 16
    cbz x1, .czb_nx
    cbnz x0, .czb_nx            // must be #0
    // Require ALL NZCV dead on exit of b.eq/b.ne
    mov x6, advise.CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, advise.CF_LIVE_F]
    lsr x8, x8, 32              // live_out_f
    tst x8, advise.AF_ALL
    b.ne .czb_nx
    // Resolve branch target & check +/- 1 MiB range
    stp x4, x5, [sp, -16]!
    add x2, x25, a64_enc.AI_OPS
    mov x0, x24
    ldr x1, [x2, a64_enc.AO_E]
    bl advise.resolve_expr_to_label_sym
    ldp x4, x5, [sp], 16
    cmp x0, 0
    b.lt .czb_nx
    ldr x6, [x22, x0, lsl 3]
    cmp x6, 0
    b.lt .czb_nx
    stp x4, x5, [sp, -16]!
    mov x0, x6
    bl core.stmt_ptr
    ldp x4, x5, [sp], 16
    ldr x7, [x0, sapphire.SN_OFFSET]
    ldr x8, [x27, sapphire.SN_OFFSET]
    sub x7, x7, x8
    // Check [-1048576, 1048572]
    mov x9, 1 << 20
    cmp x7, x9
    b.ge .czb_nx
    neg x9, x9
    cmp x7, x9
    b.lt .czb_nx
    // Check suppression
    stp x4, x5, [sp, -16]!
    ldr x0, [x27, sapphire.SN_FILE]
    ldr x1, [x27, sapphire.SN_LINE]
    adr x2, d_r_zbr
    bl advise.is_suppressed_at
    ldp x4, x5, [sp], 16
    cbnz x0, .czb_nx

    // Build message: `cbz/cbnz r, tgt` replaces `cmp r, #0` + `b.eq/b.ne tgt`...
    stp x4, x5, [sp, -16]!
    bl advise.sb_begin
    str x0, [sp, -16]!
    mov w0, '`'
    bl advise.sb_ch
    adr x0, advise.m_cbz
    adr x1, advise.m_cbnz
    cbnz x26, .czb_m1
    mov x0, x1
.czb_m1:
    bl advise.sb_cstr
    mov w0, ' '
    bl advise.sb_ch
    ldp x0, x1, [sp, 16]
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    add x2, x25, a64_enc.AI_OPS
    ldr x0, [x2, a64_enc.AO_E]
    bl advise.sb_target_expr
    adr x0, d_s_zb_m2
    bl advise.sb_cstr
    ldp x0, x1, [sp, 16]
    bl advise.sb_a64_reg
    adr x0, d_s_zb_m3
    bl advise.sb_cstr
    ldr x0, [x25, a64_enc.AI_MNEM]
    bl advise.sb_cstr
    mov w0, ' '
    bl advise.sb_ch
    add x2, x25, a64_enc.AI_OPS
    ldr x0, [x2, a64_enc.AO_E]
    bl advise.sb_target_expr
    adr x0, d_s_zb_m4
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0
    add sp, sp, 16

    adr x0, s_zb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_zbr
    ldr x2, [x27, sapphire.SN_FILE]
    ldr x3, [x27, sapphire.SN_LINE]
    adr x5, d_s_zb_act
    adr x6, d_s_zb_can
    adr x7, d_s_zb_evs
    bl advise.push_finding
    add sp, sp, 16

.czb_nx:
    add x23, x23, 1
    b .czb_lp

.czb_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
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
// check_branch_to_next(x0=AdviseCtx*) — Both architectures
check_branch_to_next:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    adr x0, d_r_b2n
    bl advise.is_rule_hidden
    cbnz x0, .cbn_ret
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    ldr x22, [x19, advise.AC_SYM2STMT]
    ldr x26, [x28, sapphire.ST_ARCH]
    mov x23, 0
.cbn_lp:
    cmp x23, x20
    b.ge .cbn_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0
    ldr x1, [x24, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cbn_nx
    ldr x1, [x24, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .cbn_nx
    ldr x1, [x24, sapphire.SN_SUGAR]
    cbnz x1, .cbn_nx
    ldr x1, [x24, sapphire.SN_SIZE_B]
    cbz x1, .cbn_nx
    mov x2, advise.CF_SIZE
    madd x3, x23, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_UNCOND | advise.CFM_COND
    b.eq .cbn_nx
    ldr x25, [x3, advise.CF_BRTGT]
    cbz x25, .cbn_nx
    cmp x26, sapphire.ARCH_X86
    b.ne .cbn_res
    ldr x5, [x24, sapphire.SN_ARG1]
    ldr x6, [x5, x86_enc.XI_LOCK]
    ldr x7, [x5, x86_enc.XI_REP]
    orr x6, x6, x7
    ldr x7, [x5, x86_enc.XI_OSZ]
    orr x6, x6, x7
    ldr x7, [x5, x86_enc.XI_ASZ]
    orr x6, x6, x7
    cbnz x6, .cbn_nx
    add x8, x5, x86_enc.XI_OPS
    ldr x6, [x8, x86_enc.XO_BRHINT]
    cbnz x6, .cbn_nx
.cbn_res:
    mov x0, x24
    mov x1, x25
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .cbn_nx
    ldr x27, [x22, x0, lsl 3]
    cmp x27, x23
    b.le .cbn_nx
    // Only STMT_LABEL / STMT_ANCHOR between x23+1 and x27-1
    add x9, x23, 1
.cbn_gap:
    cmp x9, x27
    b.ge .cbn_match
    mov x0, x9
    str x9, [sp, -16]!
    bl core.stmt_ptr
    ldr x9, [sp], 16
    ldr x1, [x0, sapphire.SN_KIND]
    cbz x1, .cbn_gnx            // STMT_LABEL
    cmp x1, sapphire.STMT_ANCHOR
    b.ne .cbn_nx
.cbn_gnx:
    add x9, x9, 1
    b .cbn_gap
.cbn_match:
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_b2n
    bl advise.is_suppressed_at
    cbnz x0, .cbn_nx

    bl advise.sb_begin
    str x0, [sp, -16]!
    mov w0, '`'
    bl advise.sb_ch
    ldr x5, [x24, sapphire.SN_ARG1]
    ldr x0, [x5]                // AI_MNEM == XI_MNEM == 0!
    bl advise.sb_cstr
    mov w0, ' '
    bl advise.sb_ch
    mov x0, x25
    bl advise.sb_target_expr
    adr x0, d_s_b2n_m2
    bl advise.sb_cstr
    ldr x0, [x24, sapphire.SN_SIZE_B]
    bl advise.sb_u64
    adr x0, s_b2n_m3
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0

    adr x0, s_b2n_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_b2n
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    adr x5, d_s_b2n_act
    adr x6, d_s_b2n_can
    adr x7, d_s_b2n_evs
    bl advise.push_finding
    add sp, sp, 16

.cbn_nx:
    add x23, x23, 1
    b .cbn_lp
.cbn_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
d_r_b2n:     byte "branch-to-next", 0
d_s_b2n_m2:  byte "` targets the immediately following instruction. Removing it saves 1 instruction (", 0
s_b2n_m3:  byte " bytes here).", 0
d_s_b2n_act: byte "branch to fallthrough label", 0
d_s_b2n_can: byte "(fall through directly, 0 bytes)", 0
d_s_b2n_evs: byte "resolved target lies at the exact fallthrough address with no intervening code or data", 0
s_b2n_cs:  byte "local: -1 instruction", 0

align 4
// check_redundant_move(x0=AdviseCtx*) — Both architectures (excludes 32-bit zero-extending mov!)
check_redundant_move:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov x19, x0
    adr x0, d_r_rmov
    bl advise.is_rule_hidden
    cbnz x0, .crm_ret
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x28, sapphire.ST_ARCH]
    mov x22, 0
.crm_lp:
    cmp x22, x20
    b.ge .crm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .crm_nx
    ldr x1, [x23, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .crm_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .crm_nx
    ldr x0, [x24]               // AI_MNEM == XI_MNEM == 0
    adr x1, advise.m_mov
    bl sys.streq
    cbz x0, .crm_nx
    cmp x21, sapphire.ARCH_AARCH64
    b.eq .crm_a64
    // x86-64
    ldr x1, [x24, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .crm_nx
    ldr x2, [x24, x86_enc.XI_LOCK]
    ldr x3, [x24, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .crm_nx
    add x4, x24, x86_enc.XI_OPS
    add x5, x4, x86_enc.XO_SIZE
    ldr x2, [x4, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .crm_nx
    ldr x2, [x5, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .crm_nx
    ldr x25, [x4, x86_enc.XO_RCLS]
    ldr x26, [x4, x86_enc.XO_RNUM]
    ldr x2, [x5, x86_enc.XO_RCLS]
    cmp x25, x2
    b.ne .crm_nx
    ldr x2, [x5, x86_enc.XO_RNUM]
    cmp x26, x2
    b.ne .crm_nx
    // Exclude XR_GP32!
    cmp x25, x86_enc.XR_GP64
    b.eq .crm_emit
    cmp x25, x86_enc.XR_GP16
    b.eq .crm_emit
    cmp x25, x86_enc.XR_GP8
    b.eq .crm_emit
    cmp x25, x86_enc.XR_GP8H
    b.ne .crm_nx
    b .crm_emit
.crm_a64:
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .crm_nx
    add x4, x24, a64_enc.AI_OPS
    add x5, x4, a64_enc.AO_SIZE
    ldr x2, [x4, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .crm_nx
    ldr x2, [x5, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .crm_nx
    ldr x25, [x4, a64_enc.AO_A]
    ldr x26, [x4, a64_enc.AO_B]
    ldr x2, [x5, a64_enc.AO_A]
    cmp x25, x2
    b.ne .crm_nx
    ldr x2, [x5, a64_enc.AO_B]
    cmp x26, x2
    b.ne .crm_nx
    // Exclude RCLS_W! Allow RCLS_X (<=30) and RCLS_SP
    cmp x25, a64_enc.RCLS_SP
    b.eq .crm_emit
    cmp x25, a64_enc.RCLS_X
    b.ne .crm_nx
    cmp x26, 30
    b.hi .crm_nx
.crm_emit:
    ldr x0, [x23, sapphire.SN_FILE]
    ldr x1, [x23, sapphire.SN_LINE]
    adr x2, d_r_rmov
    bl advise.is_suppressed_at
    cbnz x0, .crm_nx

    bl advise.sb_begin
    str x0, [sp, -16]!
    adr x0, s_rm_m1
    bl advise.sb_cstr
    cmp x21, sapphire.ARCH_AARCH64
    b.ne .crm_xnm
    mov x0, x25
    mov x1, x26
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    mov x0, x25
    mov x1, x26
    bl advise.sb_a64_reg
    b .crm_m_tail
.crm_xnm:
    mov x0, x25
    mov x1, x26
    bl advise.x64_reg_name
    str x0, [sp, -16]!
    bl advise.sb_cstr
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_cstr
.crm_m_tail:
    adr x0, d_s_rm_m2
    bl advise.sb_cstr
    ldr x0, [x23, sapphire.SN_SIZE_B]
    bl advise.sb_u64
    adr x0, s_b2n_m3
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0

    adr x0, s_b2n_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_rmov
    ldr x2, [x23, sapphire.SN_FILE]
    ldr x3, [x23, sapphire.SN_LINE]
    adr x5, d_s_rm_act
    adr x6, d_s_rm_can
    adr x7, d_s_rm_evs
    bl advise.push_finding
    add sp, sp, 16

.crm_nx:
    add x22, x22, 1
    b .crm_lp
.crm_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
d_r_rmov:   byte "redundant-move", 0
s_rm_m1:  byte "`mov ", 0
d_s_rm_m2:  byte "` copies a register to itself. Removing it saves 1 instruction (", 0
d_s_rm_act: byte "mov r, r", 0
d_s_rm_can: byte "(remove self-copy, 0 bytes)", 0
d_s_rm_evs: byte "full-width self-move leaves all architectural registers and flags unchanged", 0

align 4
// check_multiply_add(x0=AdviseCtx*) — AArch64: mul tmp, a, b + add dst, acc, tmp -> madd
check_multiply_add:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .cma_ret
    ldr x1, [x19, advise.AC_CFG_CONV]
    cbz x1, .cma_ret
    adr x0, d_r_madd
    bl advise.is_rule_hidden
    cbnz x0, .cma_ret
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.cma_lp:
    cmp x22, x20
    b.ge .cma_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // as
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cma_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .cma_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .cma_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    cbz x0, .cma_nx
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .cma_nx
    add x2, x24, a64_enc.AI_OPS
    ldr x3, [x2, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_nx
    ldr x3, [x2, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_nx
    ldr x3, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_nx
    ldr x4, [x2, a64_enc.AO_A]  // dst.cls
    ldr x5, [x2, a64_enc.AO_B]  // dst.num
    cmp x4, a64_enc.RCLS_X
    b.eq .cma_d_ok
    cmp x4, a64_enc.RCLS_W
    b.ne .cma_nx
.cma_d_ok:
    cmp x5, 30
    b.hi .cma_nx
    ldr x6, [x2, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x6, x4
    b.ne .cma_nx
    ldr x6, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x6, x4
    b.ne .cma_nx
    ldr x7, [x2, a64_enc.AO_SIZE + a64_enc.AO_B]      // a1
    ldr x8, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_B]  // a2
    cmp x7, 30
    b.hi .cma_nx
    cmp x8, 30
    b.hi .cma_nx

    stp x4, x5, [sp, -32]!
    stp x7, x8, [sp, 16]
    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cma_pop_nx
    bl core.stmt_ptr
    mov x25, x0                 // ms
    ldr x1, [x25, sapphire.SN_SUGAR]
    cbnz x1, .cma_pop_nx
    ldr x26, [x25, sapphire.SN_ARG1]
    cbz x26, .cma_pop_nx
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, advise.m_mul
    bl sys.streq
    cbz x0, .cma_pop_nx
    ldr x1, [x26, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .cma_pop_nx
    add x2, x26, a64_enc.AI_OPS
    ldp x4, x5, [sp]
    ldp x7, x8, [sp, 16]
    ldr x3, [x2, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_pop_nx
    ldr x3, [x2, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_pop_nx
    ldr x3, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cma_pop_nx
    ldr x6, [x2, a64_enc.AO_A]
    cmp x6, x4
    b.ne .cma_pop_nx
    ldr x6, [x2, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x6, x4
    b.ne .cma_pop_nx
    ldr x6, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x6, x4
    b.ne .cma_pop_nx
    ldr x9, [x2, a64_enc.AO_B]  // tmp
    cmp x9, 30
    b.hi .cma_pop_nx
    // Exactly one of a1(x7), a2(x8) must be tmp(x9)
    cmp x7, x9
    b.ne .cma_chk_a2
    cmp x8, x9
    b.eq .cma_pop_nx
    mov x27, x8                 // acc = a2
    b .cma_chk_live
.cma_chk_a2:
    cmp x8, x9
    b.ne .cma_pop_nx
    mov x27, x7                 // acc = a1
.cma_chk_live:
    cmp x9, x5                  // tmp == dst?
    b.eq .cma_sup
    mov x10, advise.CF_SIZE
    madd x11, x22, x10, x21
    ldr x12, [x11, advise.CF_LIVE_R]
    lsr x12, x12, 32            // reg_live_out
    mov x13, 1
    lsl x13, x13, x9
    tst x12, x13
    b.ne .cma_pop_nx
.cma_sup:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, d_r_madd
    bl advise.is_suppressed_at
    cbnz x0, .cma_pop_nx

    bl advise.sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_ma_m1
    bl advise.sb_cstr
    ldp x0, x1, [sp, 16]        // dst.cls, dst.num
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp, 16]
    add x2, x26, a64_enc.AI_OPS
    ldr x1, [x2, a64_enc.AO_SIZE + a64_enc.AO_B]
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp, 16]
    add x2, x26, a64_enc.AI_OPS
    ldr x1, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_B]
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp, 16]
    mov x1, x27
    bl advise.sb_a64_reg
    adr x0, d_s_ma_m2
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0
    add sp, sp, 32

    adr x0, s_zb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_madd
    ldr x2, [x25, sapphire.SN_FILE]
    ldr x3, [x25, sapphire.SN_LINE]
    adr x5, d_s_ma_act
    adr x6, d_s_ma_can
    adr x7, d_s_ma_evs
    bl advise.push_finding
    add sp, sp, 16
    b .cma_nx
.cma_pop_nx:
    add sp, sp, 32
.cma_nx:
    add x22, x22, 1
    b .cma_lp
.cma_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
d_r_madd:   byte "multiply-add", 0
d_s_ma_m1:  byte "`madd ", 0
d_s_ma_m2:  byte "` computes the same result and preserves NZCV. It saves 1 instruction (4 bytes here).", 0
d_s_ma_act: byte "mul + add (8 bytes)", 0
d_s_ma_can: byte "madd dst, a, b, acc (4 bytes)", 0
d_s_ma_evs: byte "single entry through mul; intermediate is overwritten or dead after add; madd preserves NZCV", 0

align 4
// check_x86_proven_rules(x0=AdviseCtx*) — x86-64: smaller-immediate, zero-idiom, test-immediate-zero
check_x86_proven_rules:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.ne .cxp_ret
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    ldr x22, [x19, advise.AC_CFG_CONV]
    mov x23, 0
.cxp_lp:
    cmp x23, x20
    b.ge .cxp_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0                 // st
    ldr x1, [x24, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cxp_nx
    ldr x1, [x24, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .cxp_nx
    ldr x1, [x24, sapphire.SN_SUGAR]
    cbnz x1, .cxp_nx
    ldr x25, [x24, sapphire.SN_ARG1]
    cbz x25, .cxp_nx
    ldr x1, [x25, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .cxp_nx
    ldr x2, [x25, x86_enc.XI_LOCK]
    ldr x3, [x25, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x25, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x25, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .cxp_nx

    add x26, x25, x86_enc.XI_OPS
    ldr x2, [x26, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cxp_nx
    ldr x2, [x26, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .cxp_nx
    ldr x2, [x26, x86_enc.XO_SIZE + x86_enc.XO_SZHINT]
    cbnz x2, .cxp_nx

    // Check mov vs cmp
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.m_mov
    bl sys.streq
    cbnz x0, .cxp_mov
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.m_cmp
    bl sys.streq
    cbnz x0, .cxp_cmp
    b .cxp_nx

    // ---- mov r64/r32, imm -> zero-idiom or smaller-immediate ----
.cxp_mov:
    ldr x4, [x26, x86_enc.XO_RCLS]
    ldr x5, [x26, x86_enc.XO_RNUM]
    cmp x5, 4                   // exclude rsp/esp
    b.eq .cxp_nx
    cmp x4, x86_enc.XR_GP64
    b.eq .cxp_mov_eval
    cmp x4, x86_enc.XR_GP32
    b.ne .cxp_nx
.cxp_mov_eval:
    stp x4, x5, [sp, -16]!
    mov x0, x24
    ldr x1, [x26, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_u32
    ldp x4, x5, [sp], 16
    cbz x1, .cxp_nx
    mov x27, x0                 // val (0..0xffffffff)

    // 1. zero-idiom if val == 0 and flags dead
    cbnz x27, .cxp_try_simm
    cbz x22, .cxp_try_simm
    mov x6, advise.CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, advise.CF_LIVE_F]
    lsr x8, x8, 32
    tst x8, advise.XF_ALL
    b.ne .cxp_try_simm
    stp x4, x5, [sp, -16]!
    adr x0, d_r_zidiom
    bl advise.is_rule_hidden
    cbnz x0, .cxp_zi_skip
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_zidiom
    bl advise.is_suppressed_at
    cbnz x0, .cxp_zi_skip
    ldp x4, x5, [sp], 16
    // xor r32, r32 is 2B (r0..r7) or 3B (r8..r15)
    cmp x5, 8
    mov x6, 2
    mov x7, 3
    csel x6, x6, x7, lt
    ldr x8, [x24, sapphire.SN_SIZE_B]
    cmp x6, x8
    b.ge .cxp_try_simm
    sub x9, x8, x6              // saved
    stp x5, x9, [sp, -16]!
    bl advise.sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_zi_m1
    bl advise.sb_cstr
    ldr x0, [sp, 16]
    bl advise.x64_reg32_name
    str x0, [sp, -16]!
    bl advise.sb_cstr
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_cstr
    adr x0, d_s_zi_m2
    bl advise.sb_cstr
    ldr x0, [sp, 24]
    bl advise.sb_u64
    adr x0, d_s_bh
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_zi_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_zidiom
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    adr x5, d_s_zi_act
    adr x6, d_s_zi_can
    adr x7, d_s_zi_evs
    bl advise.push_finding
    add sp, sp, 16
    b .cxp_nx
.cxp_zi_skip:
    ldp x4, x5, [sp], 16

    // 2. smaller-immediate if rcls == GP64
.cxp_try_simm:
    cmp x4, x86_enc.XR_GP64
    b.ne .cxp_nx
    // mov r32, imm32 is 5B (r0..r7) or 6B (r8..r15)
    cmp x5, 8
    mov x6, 5
    mov x7, 6
    csel x6, x6, x7, lt
    ldr x8, [x24, sapphire.SN_SIZE_B]
    cmp x6, x8
    b.ge .cxp_nx
    sub x9, x8, x6
    stp x5, x9, [sp, -16]!
    adr x0, d_r_simm
    bl advise.is_rule_hidden
    cbnz x0, .cxp_si_pop
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_simm
    bl advise.is_suppressed_at
    cbnz x0, .cxp_si_pop
    bl advise.sb_begin
    str x0, [sp, -16]!
    adr x0, s_rm_m1
    bl advise.sb_cstr
    ldr x0, [sp, 16]
    bl advise.x64_reg32_name
    bl advise.sb_cstr
    adr x0, advise.s_cma
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_u64
    adr x0, d_s_si_m2
    bl advise.sb_cstr
    ldr x0, [sp, 24]
    bl advise.sb_u64
    adr x0, d_s_bh
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_si_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_simm
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    adr x5, d_s_si_act
    adr x6, d_s_si_can
    adr x7, d_s_si_evs
    bl advise.push_finding
    add sp, sp, 16
    b .cxp_nx
.cxp_si_pop:
    add sp, sp, 16
    b .cxp_nx

    // ---- cmp r, 0 -> test r, r when AF dead ----
.cxp_cmp:
    cbz x22, .cxp_nx
    ldr x4, [x26, x86_enc.XO_RCLS]
    ldr x5, [x26, x86_enc.XO_RNUM]
    cmp x4, x86_enc.XR_GP64
    b.eq .cxp_cmp_ok
    cmp x4, x86_enc.XR_GP32
    b.eq .cxp_cmp_ok
    cmp x4, x86_enc.XR_GP16
    b.eq .cxp_cmp_ok
    cmp x4, x86_enc.XR_GP8
    b.ne .cxp_nx
    cbz x5, .cxp_nx             // cmp al, 0 is 2B == test al, al 2B
.cxp_cmp_ok:
    stp x4, x5, [sp, -16]!
    mov x0, x24
    ldr x1, [x26, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    ldp x4, x5, [sp], 16
    cbz x1, .cxp_nx
    cbnz x0, .cxp_nx            // must be 0
    mov x6, advise.CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, advise.CF_LIVE_F]
    lsr x8, x8, 32
    tst x8, advise.XF_AF
    b.ne .cxp_nx
    stp x4, x5, [sp, -16]!
    adr x0, d_r_tiz
    bl advise.is_rule_hidden
    cbnz x0, .cxp_si_pop
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_tiz
    bl advise.is_suppressed_at
    cbnz x0, .cxp_si_pop
    bl advise.sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_ti_m1
    bl advise.sb_cstr
    ldp x0, x1, [sp, 16]
    bl advise.x64_reg_name
    str x0, [sp, -16]!
    bl advise.sb_cstr
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_cstr
    adr x0, d_s_ti_m2
    bl advise.sb_cstr
    ldr x0, [sp], 16
    bl advise.sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_ti_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_tiz
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    adr x5, d_s_ti_act
    adr x6, d_s_ti_can
    adr x7, d_s_ti_evs
    bl advise.push_finding
    add sp, sp, 16

.cxp_nx:
    add x23, x23, 1
    b .cxp_lp
.cxp_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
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
// next_insn_idx(x0=start_idx) -> x0=idx or -1
next_insn_idx:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_STMT_LEN]
.ni_lp:
    cmp x19, x20
    b.ge .ni_none
    mov x0, x19
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.eq .ni_hit
    cbz x1, .ni_nx
    cmp x1, sapphire.STMT_ANCHOR
    b.ne .ni_none
.ni_nx:
    add x19, x19, 1
    b .ni_lp
.ni_hit:
    mov x0, x19
    b .ni_ret
.ni_none:
    mov x0, -1
.ni_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// a64_can_single_mov_imm(x0=val, x1=is_64) -> x0=1 if fits movz/movn/bitmask else 0
a64_can_single_mov_imm:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    cbnz x20, .csm_64
    mov w19, w19
.csm_64:
    // Check movz / movn across 16-bit lanes
    mvn x2, x19
    cbnz x20, .csm_l0
    mov w2, w2
.csm_l0:
    mov x3, 0
    mov x4, 64
    mov x5, 32
    cbnz x20, .csm_lim
    mov x4, x5
.csm_lim:
    mov x6, 0xffff
.csm_lp:
    cmp x3, x4
    b.ge .csm_bm
    lsl x7, x6, x3
    bic x8, x19, x7
    cbz x8, .csm_yes
    bic x8, x2, x7
    cbz x8, .csm_yes
    add x3, x3, 16
    b .csm_lp
.csm_bm:
    mov x0, x19
    mov x1, x4
    bl a64_enc.encode_bitmask
    b .csm_ret
.csm_yes:
    mov x0, 1
.csm_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// check_repeat_zero_test(x0=AdviseCtx*) — x86-64 proven
// Matches: sub r64, ... ; (sugar) test r64, r64 ; (sugar) jnz <backward> with CF|OF|AF dead
align 4
check_repeat_zero_test:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.ne .crz_ret
    ldr x1, [x19, advise.AC_CFG_CONV]
    cbz x1, .crz_ret
    adr x0, d_r_rzt
    bl advise.is_rule_hidden
    cbnz x0, .crz_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.crz_lp:
    add x0, x22, 1
    cmp x0, x20
    b.ge .crz_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // ts (test)
    add x0, x22, 1
    bl core.stmt_ptr
    mov x24, x0                 // bs (jnz)

    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .crz_nx
    ldr x1, [x24, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .crz_nx
    ldr x1, [x23, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .crz_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cmp x1, 2
    b.ne .crz_nx
    ldr x1, [x24, sapphire.SN_SUGAR]
    cmp x1, 2
    b.ne .crz_nx

    // bs must have in_branches == 0 and be a backward conditional branch (jnz/jne)
    add x2, x22, 1
    mov x3, advise.CF_SIZE
    madd x4, x2, x3, x21
    ldr x5, [x4, advise.CF_INBR]
    cbnz x5, .crz_nx
    ldr x5, [x4, advise.CF_META]
    tst x5, advise.CFM_COND
    b.eq .crz_nx
    ldr x5, [x4, advise.CF_SUCC1]
    cmp x5, 0
    b.lt .crz_nx
    cmp x5, x22
    b.ge .crz_nx

    // Check CF|OF|AF dead after bs
    ldr x5, [x4, advise.CF_LIVE_F]
    lsr x5, x5, 32
    mov x6, advise.XF_CF | advise.XF_OF | advise.XF_AF
    tst x5, x6
    b.ne .crz_nx

    // ts must be `test r64, r64` (same GP64 reg)
    ldr x25, [x23, sapphire.SN_ARG1]
    cbz x25, .crz_nx
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.xm_test
    bl sys.streq
    cbz x0, .crz_nx
    ldr x1, [x25, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .crz_nx
    add x6, x25, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .crz_nx
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .crz_nx
    ldr x26, [x6, x86_enc.XO_RNUM]  // reg
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .crz_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .crz_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_RNUM]
    cmp x1, x26
    b.ne .crz_nx

    // bs mnemonic must be jnz or jne
    ldr x7, [x24, sapphire.SN_ARG1]
    cbz x7, .crz_nx
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, d_xm_jnz
    bl sys.streq
    cbnz x0, .crz_chk_prev
    ldr x7, [x24, sapphire.SN_ARG1]
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, d_xm_jne
    bl sys.streq
    cbz x0, .crz_nx

.crz_chk_prev:
    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .crz_nx
    bl core.stmt_ptr
    mov x25, x0                 // ps
    ldr x1, [x25, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .crz_nx
    ldr x27, [x25, sapphire.SN_ARG1]
    cbz x27, .crz_nx
    ldr x0, [x27, x86_enc.XI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    cbz x0, .crz_nx
    ldr x1, [x27, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .crz_nx
    ldr x2, [x27, x86_enc.XI_LOCK]
    ldr x3, [x27, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x27, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x27, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .crz_nx
    add x6, x27, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .crz_nx
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .crz_nx
    ldr x1, [x6, x86_enc.XO_RNUM]
    cmp x1, x26
    b.ne .crz_nx

    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_rzt
    bl advise.is_suppressed_at
    cbnz x0, .crz_nx

    // Alias name if available in bs->SN_ARG3[reg], else x64 reg64 name
    mov x0, x26
    bl advise.x64_reg64_name
    mov x27, x0
    ldr x8, [x24, sapphire.SN_ARG3]
    cbz x8, .crz_mk
    ldr x9, [x8, x26, lsl 3]
    cbz x9, .crz_mk
    mov x27, x9
.crz_mk:
    ldr x25, [x23, sapphire.SN_SIZE_B]    // saved bytes (size of `test r, r`)
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_rzt_m1
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_cstr
    adr x0, d_s_rzt_m2
    bl advise.sb_cstr
    mov x0, x25
    bl advise.sb_u64
    adr x0, d_s_rzt_m3
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_rzt_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_rzt
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_rzt_act
    adr x6, d_s_rzt_can
    adr x7, d_s_rzt_evs
    bl advise.push_finding
    add sp, sp, 16

.crz_nx:
    add x22, x22, 1
    b .crz_lp
.crz_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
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

// check_flag_source(x0=AdviseCtx*) — AArch64 --intent
// Matches: plain `sub xN, ...` immediately before sugar `b.ne <backward>` (`until flags.z`)
align 4
check_flag_source:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .cfs_ret
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .cfs_ret
    adr x0, d_r_flgs
    bl advise.is_rule_hidden
    cbnz x0, .cfs_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.cfs_lp:
    cmp x22, x20
    b.ge .cfs_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // bs
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cfs_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cmp x1, 2
    b.ne .cfs_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .cfs_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, d_m_bne
    bl sys.streq
    cbz x0, .cfs_nx
    // Must be backward conditional branch (from repeat ... until flags.z)
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_SUCC1]
    cmp x4, 0
    b.lt .cfs_nx
    cmp x4, x22
    b.ge .cfs_nx

    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cfs_nx
    bl core.stmt_ptr
    mov x25, x0                 // ps
    ldr x26, [x25, sapphire.SN_ARG1]
    cbz x26, .cfs_nx
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    cbz x0, .cfs_nx
    ldr x1, [x26, a64_enc.AI_NOPS]
    cmp x1, 2
    b.lt .cfs_nx
    add x6, x26, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cfs_nx
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .cfs_nx
    ldr x27, [x6, a64_enc.AO_B] // rnum (0..30)
    cmp x27, 30
    b.hi .cfs_nx

    ldr x0, [x23, sapphire.SN_FILE]
    ldr x1, [x23, sapphire.SN_LINE]
    adr x2, d_r_flgs
    bl advise.is_suppressed_at
    cbnz x0, .cfs_nx

    // Resolve authored alias name from bs->SN_ARG3[rnum], else `x<rnum>`
    mov x25, 0
    ldr x8, [x23, sapphire.SN_ARG3]
    cbz x8, .cfs_mk
    ldr x25, [x8, x27, lsl 3]
.cfs_mk:
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_fs_m1
    bl advise.sb_cstr
    cbz x25, .cfs_reg_fb
    mov x0, x25
    bl advise.sb_cstr
    b .cfs_m2
.cfs_reg_fb:
    mov w0, 'x'
    bl advise.sb_ch
    mov x0, x27
    bl advise.sb_u64
.cfs_m2:
    adr x0, d_s_fs_m2
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_fs_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_flgs
    ldr x2, [x23, sapphire.SN_FILE]
    ldr x3, [x23, sapphire.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_fs_act
    adr x6, d_s_fs_can
    adr x7, d_s_fs_evs
    bl advise.push_finding
    add sp, sp, 16

.cfs_nx:
    add x22, x22, 1
    b .cfs_lp
.cfs_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
d_r_flgs:   byte "flag-source", 0
d_s_fs_m1:  byte "The decrement leaves Z alone, so this tests an earlier flag. If you meant to test the new count, use `until ", 0
d_s_fs_m2:  byte " == 0`.", 0
d_s_fs_act: byte "sub xN, ... + b.ne (tests existing Z flag)", 0
d_s_fs_can: byte "until reg == 0 -> cbnz xN, head", 0
d_s_fs_evs: byte "every path into `until flags.z` passes plain `sub`, which preserves NZCV", 0
d_s_fs_cs:  byte "intent question: no equivalence claimed; same 4-byte branch instruction size", 0

// check_address_arithmetic(x0=AdviseCtx*) — x86-64 proven
// Matches: mov dst, base ; add/sub dst, reg/imm32 OR shl dst, 1 with ALL RFLAGS dead -> lea dst, [...]
align 4
check_address_arithmetic:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.ne .caa_ret
    ldr x1, [x19, advise.AC_CFG_CONV]
    cbz x1, .caa_ret
    adr x0, d_r_aa
    bl advise.is_rule_hidden
    cbnz x0, .caa_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.caa_lp:
    cmp x22, x20
    b.ge .caa_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st2
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .caa_nx
    ldr x1, [x23, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .caa_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .caa_nx
    // All RFLAGS must be dead after st2
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_LIVE_F]
    lsr x4, x4, 32
    tst x4, advise.XF_ALL
    b.ne .caa_nx

    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .caa_nx
    ldr x1, [x24, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .caa_nx
    ldr x2, [x24, x86_enc.XI_LOCK]
    ldr x3, [x24, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .caa_nx
    add x6, x24, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .caa_nx
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .caa_nx
    ldr x25, [x6, x86_enc.XO_RNUM]  // dst

    // Single-entry predecessor st1 must be `mov dst, base` (GP64)
    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .caa_nx
    bl core.stmt_ptr
    mov x26, x0                 // st1
    ldr x1, [x26, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .caa_nx
    ldr x1, [x26, sapphire.SN_SUGAR]
    cbnz x1, .caa_nx
    ldr x7, [x26, sapphire.SN_ARG1]
    cbz x7, .caa_nx
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, advise.m_mov
    bl sys.streq
    cbz x0, .caa_nx
    ldr x7, [x26, sapphire.SN_ARG1]
    ldr x1, [x7, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .caa_nx
    ldr x2, [x7, x86_enc.XI_LOCK]
    ldr x3, [x7, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x7, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x7, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .caa_nx
    add x8, x7, x86_enc.XI_OPS
    ldr x1, [x8, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .caa_nx
    ldr x1, [x8, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .caa_nx
    ldr x1, [x8, x86_enc.XO_RNUM]
    cmp x1, x25
    b.ne .caa_nx
    ldr x1, [x8, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .caa_nx
    ldr x1, [x8, x86_enc.XO_SIZE + x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .caa_nx
    ldr x27, [x8, x86_enc.XO_SIZE + x86_enc.XO_RNUM] // base

    // Match st2: add dst, r64 | add/sub dst, imm32 | shl dst, 1
    add x6, x24, x86_enc.XI_OPS
    ldr x9, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    cbnz x0, .caa_is_add
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    cbnz x0, .caa_is_sub
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, d_xm_shl
    bl sys.streq
    cbz x0, .caa_nx
    // shl dst, 1 (base != rsp)
    cmp x27, 4
    b.eq .caa_nx
    cmp x9, x86_enc.XOP_IMM
    b.ne .caa_nx
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .caa_nx
    cmp x0, 1
    b.ne .caa_nx
    mov x9, x27                 // idx = base
    b .caa_emit_regidx

.caa_is_add:
    cmp x9, x86_enc.XOP_REG
    b.eq .caa_add_reg
    cmp x9, x86_enc.XOP_IMM
    b.ne .caa_nx
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .caa_nx
    b .caa_imm_chk
.caa_is_sub:
    cmp x9, x86_enc.XOP_IMM
    b.ne .caa_nx
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .caa_nx
    neg x0, x0
.caa_imm_chk:
    cbz x0, .caa_nx
    sxtw x1, w0
    cmp x0, x1
    b.ne .caa_nx                // must fit signed 32-bit disp
    str x0, [sp, 96]            // disp
    // Conservative lea byte length: 4B (disp8, !rsp) / 5B (disp8, rsp) / 7B (disp32, !rsp) / 8B (disp32, rsp)
    sxtb x2, w0
    cmp x0, x2
    mov x3, 4
    mov x4, 7
    csel x3, x3, x4, eq
    and x5, x27, 7
    cmp x5, 4
    cinc x3, x3, eq
    ldr x6, [x26, sapphire.SN_SIZE_B]
    ldr x7, [x23, sapphire.SN_SIZE_B]
    add x6, x6, x7
    cmp x3, x6
    b.ge .caa_nx
    sub x8, x6, x3              // saved
    str x8, [sp, 104]
    ldr x0, [x26, sapphire.SN_FILE]
    ldr x1, [x26, sapphire.SN_LINE]
    adr x2, d_r_aa
    bl advise.is_suppressed_at
    cbnz x0, .caa_nx
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_aa_m1
    bl advise.sb_cstr
    mov x0, x25
    bl advise.x64_reg64_name
    bl advise.sb_cstr
    adr x0, d_s_aa_lb
    bl advise.sb_cstr
    mov x0, x27
    bl advise.x64_reg64_name
    bl advise.sb_cstr
    ldr x9, [sp, 96]
    cmp x9, 0
    b.lt .caa_neg
    adr x0, d_s_aa_pl
    bl advise.sb_cstr
    mov x0, x9
    bl advise.sb_u64
    b .caa_im_end
.caa_neg:
    adr x0, d_s_aa_mn
    bl advise.sb_cstr
    neg x0, x9
    bl advise.sb_u64
.caa_im_end:
    adr x0, d_s_aa_m2
    bl advise.sb_cstr
    ldr x0, [sp, 104]
    bl advise.sb_u64
    adr x0, d_s_rzt_m3
    bl advise.sb_cstr
    bl advise.sb_end
    b .caa_push

.caa_add_reg:
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .caa_nx
    ldr x9, [x6, x86_enc.XO_SIZE + x86_enc.XO_RNUM] // idx
    cmp x9, x25
    csel x9, x27, x9, eq
    cmp x9, 4
    b.ne .caa_emit_regidx
    cmp x27, 4
    b.eq .caa_nx
    mov x10, x27
    mov x27, x9
    mov x9, x10
.caa_emit_regidx:
    // lea r64, [base + idx] is 4B (or 5B if base&7 == 5)
    and x5, x27, 7
    cmp x5, 5
    mov x3, 4
    cinc x3, x3, eq
    ldr x6, [x26, sapphire.SN_SIZE_B]
    ldr x7, [x23, sapphire.SN_SIZE_B]
    add x6, x6, x7
    cmp x3, x6
    b.ge .caa_nx
    sub x8, x6, x3
    str x8, [sp, 104]
    str x9, [sp, 96]
    ldr x0, [x26, sapphire.SN_FILE]
    ldr x1, [x26, sapphire.SN_LINE]
    adr x2, d_r_aa
    bl advise.is_suppressed_at
    cbnz x0, .caa_nx
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_aa_m1
    bl advise.sb_cstr
    mov x0, x25
    bl advise.x64_reg64_name
    bl advise.sb_cstr
    adr x0, d_s_aa_lb
    bl advise.sb_cstr
    mov x0, x27
    bl advise.x64_reg64_name
    bl advise.sb_cstr
    adr x0, d_s_aa_pl
    bl advise.sb_cstr
    ldr x0, [sp, 96]
    bl advise.x64_reg64_name
    bl advise.sb_cstr
    adr x0, d_s_aa_m2
    bl advise.sb_cstr
    ldr x0, [sp, 104]
    bl advise.sb_u64
    adr x0, d_s_rzt_m3
    bl advise.sb_cstr
    bl advise.sb_end

.caa_push:
    adr x0, d_s_aa_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_aa
    ldr x2, [x26, sapphire.SN_FILE]
    ldr x3, [x26, sapphire.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_aa_act
    adr x6, d_s_aa_can
    adr x7, d_s_aa_evs
    bl advise.push_finding
    add sp, sp, 16

.caa_nx:
    add x22, x22, 1
    b .caa_lp
.caa_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret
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

// check_constant_materialization(x0=AdviseCtx*) — Both architectures proven
align 4
check_constant_materialization:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x19, advise.AC_CFG_CONV]
    cbz x1, .ccm_ret
    adr x0, d_r_cmat
    bl advise.is_rule_hidden
    cbnz x0, .ccm_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .ccm_x86

    // ---- AArch64: movz + movk... that fits single 4-byte `mov` ----
    mov x22, 0
.ccm_a_lp:
    cmp x22, x20
    b.ge .ccm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st0
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .ccm_a_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .ccm_a_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .ccm_a_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, advise.d_m_movz
    bl sys.streq
    cbz x0, .ccm_a_nx
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 2
    b.lt .ccm_a_nx
    add x6, x24, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .ccm_a_nx
    ldr x7, [x6, a64_enc.AO_A]  // cls
    ldr x8, [x6, a64_enc.AO_B]  // num
    cmp x7, a64_enc.RCLS_X
    b.eq .ccm_a_regok
    cmp x7, a64_enc.RCLS_W
    b.ne .ccm_a_nx
.ccm_a_regok:
    cmp x8, 30
    b.hi .ccm_a_nx
    stp x7, x8, [sp, 88]        // [sp,88]=cls, [sp,96]=num
    // Extract imm16 + optional lsl shift from st0
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_IMM
    b.ne .ccm_a_nx
    mov x0, x23
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_E]
    bl advise.eval_pure_u32
    cbz x1, .ccm_a_nx
    lsr x10, x0, 16
    cbnz x10, .ccm_a_nx
    mov x25, x0                 // imm16
    mov x9, 0                   // sh = 0
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 3
    b.lt .ccm_a_sh0
    add x6, x24, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MOD
    b.ne .ccm_a_nx
    mov x0, x23
    ldr x1, [x6, a64_enc.AO_B]
    bl advise.eval_pure_u32
    cbz x1, .ccm_a_nx
    mov x9, x0
.ccm_a_sh0:
    lsl x25, x25, x9            // x25 = val
    mov x26, x22                // end_idx
    mov x27, 1                  // count
.ccm_a_k:
    add x0, x26, 1
    bl next_insn_idx
    cmp x0, 0
    b.lt .ccm_a_kdone
    str x0, [sp, 104]           // nx
    mov x1, x0
    mov x0, x19
    bl advise.find_single_entry_prev_insn
    cmp x0, x26
    b.ne .ccm_a_kdone
    ldr x0, [sp, 104]
    bl core.stmt_ptr
    str x0, [sp, 112]           // stn
    ldr x1, [x0, sapphire.SN_SUGAR]
    cbnz x1, .ccm_a_kdone
    ldr x2, [x0, sapphire.SN_ARG1]
    cbz x2, .ccm_a_kdone
    str x2, [sp, 120]           // insn
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, advise.d_m_movk
    bl sys.streq
    cbz x0, .ccm_a_kdone
    ldr x2, [sp, 120]
    add x6, x2, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .ccm_a_kdone
    ldp x7, x8, [sp, 88]
    ldr x3, [x6, a64_enc.AO_A]
    ldr x4, [x6, a64_enc.AO_B]
    cmp x3, x7
    b.ne .ccm_a_kdone
    cmp x4, x8
    b.ne .ccm_a_kdone
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_IMM
    b.ne .ccm_a_kdone
    ldr x0, [sp, 112]
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_E]
    bl advise.eval_pure_u32
    cbz x1, .ccm_a_kdone
    lsr x10, x0, 16
    cbnz x10, .ccm_a_kdone
    str x0, [sp, 128]           // k16
    mov x9, 0
    ldr x2, [sp, 120]
    ldr x1, [x2, a64_enc.AI_NOPS]
    cmp x1, 3
    b.lt .ccm_a_ksh
    add x6, x2, a64_enc.AI_OPS + 2 * a64_enc.AO_SIZE
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MOD
    b.ne .ccm_a_kdone
    ldr x0, [sp, 112]
    ldr x1, [x6, a64_enc.AO_B]
    bl advise.eval_pure_u32
    cbz x1, .ccm_a_kdone
    mov x9, x0
.ccm_a_ksh:
    mov x10, 0xffff
    lsl x10, x10, x9
    bic x25, x25, x10
    ldr x11, [sp, 128]
    lsl x11, x11, x9
    orr x25, x25, x11
    ldr x26, [sp, 104]
    add x27, x27, 1
    b .ccm_a_k
.ccm_a_kdone:
    cmp x27, 2
    b.lt .ccm_a_nx
    ldp x7, x8, [sp, 88]
    cmp x7, a64_enc.RCLS_X
    cset x1, eq
    mov x0, x25
    bl a64_can_single_mov_imm
    cbz x0, .ccm_a_adv
    ldr x0, [x23, sapphire.SN_FILE]
    ldr x1, [x23, sapphire.SN_LINE]
    adr x2, d_r_cmat
    bl advise.is_suppressed_at
    cbnz x0, .ccm_a_adv

    sub x27, x27, 1             // insns_saved
    bl advise.sb_begin
    str x0, [sp, 104]
    adr x0, s_rm_m1             // "`mov "
    bl advise.sb_cstr
    ldp x0, x1, [sp, 88]
    bl advise.sb_a64_reg
    adr x0, d_s_cm_hx
    bl advise.sb_cstr
    mov x0, x25
    bl advise.sb_u64
    adr x0, d_s_cm_a2
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_u64
    adr x0, d_s_cm_a3
    bl advise.sb_cstr
    lsl x0, x27, 2
    bl advise.sb_u64
    adr x0, d_s_rzt_m3
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_cm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cmat
    ldr x2, [x23, sapphire.SN_FILE]
    ldr x3, [x23, sapphire.SN_LINE]
    ldr x4, [sp, 104 + 16]
    adr x5, d_s_cm_aact
    adr x6, d_s_cm_acan
    adr x7, d_s_cm_aevs
    bl advise.push_finding
    add sp, sp, 16
.ccm_a_adv:
    mov x22, x26
.ccm_a_nx:
    add x22, x22, 1
    b .ccm_a_lp

    // ---- x86-64: mov dst, k1 ; add/sub/or/xor dst, k2 (flags dead) -> shorter single mov ----
.ccm_x86:
    mov x22, 0
.ccm_x_lp:
    cmp x22, x20
    b.ge .ccm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st2
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .ccm_x_nx
    ldr x1, [x23, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .ccm_x_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .ccm_x_nx
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_LIVE_F]
    lsr x4, x4, 32
    tst x4, advise.XF_ALL
    b.ne .ccm_x_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .ccm_x_nx
    ldr x1, [x24, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .ccm_x_nx
    ldr x2, [x24, x86_enc.XI_LOCK]
    ldr x3, [x24, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x24, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .ccm_x_nx
    add x6, x24, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .ccm_x_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_IMM
    b.ne .ccm_x_nx
    ldr x7, [x6, x86_enc.XO_RCLS]
    ldr x8, [x6, x86_enc.XO_RNUM]
    cmp x8, 4
    b.eq .ccm_x_nx
    cmp x7, x86_enc.XR_GP64
    b.eq .ccm_x_op
    cmp x7, x86_enc.XR_GP32
    b.ne .ccm_x_nx
.ccm_x_op:
    stp x7, x8, [sp, 88]
    // Identify op: 0=add, 1=sub, 2=or, 3=xor
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    mov x25, 0
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    mov x25, 1
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.d_xm_or
    bl sys.streq
    mov x25, 2
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, advise.d_xm_xor
    bl sys.streq
    mov x25, 3
    cbz x0, .ccm_x_nx
.ccm_x_prev:
    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .ccm_x_nx
    bl core.stmt_ptr
    mov x26, x0                 // st1
    ldr x1, [x26, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .ccm_x_nx
    ldr x1, [x26, sapphire.SN_SUGAR]
    cbnz x1, .ccm_x_nx
    ldr x27, [x26, sapphire.SN_ARG1]
    cbz x27, .ccm_x_nx
    ldr x0, [x27, x86_enc.XI_MNEM]
    adr x1, advise.m_mov
    bl sys.streq
    cbz x0, .ccm_x_nx
    ldr x1, [x27, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .ccm_x_nx
    ldr x2, [x27, x86_enc.XI_LOCK]
    ldr x3, [x27, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x27, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x27, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .ccm_x_nx
    add x6, x27, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .ccm_x_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_IMM
    b.ne .ccm_x_nx
    ldp x7, x8, [sp, 88]
    ldr x3, [x6, x86_enc.XO_RCLS]
    ldr x4, [x6, x86_enc.XO_RNUM]
    cmp x3, x7
    b.ne .ccm_x_nx
    cmp x4, x8
    b.ne .ccm_x_nx
    // Evaluate k1 and k2
    mov x0, x26
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .ccm_x_nx
    str x0, [sp, 104]           // k1
    add x6, x24, x86_enc.XI_OPS
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .ccm_x_nx
    ldr x10, [sp, 104]
    cbnz x25, .ccm_x_s
    add x10, x10, x0
    b .ccm_x_c
.ccm_x_s:
    cmp x25, 1
    b.ne .ccm_x_o
    sub x10, x10, x0
    b .ccm_x_c
.ccm_x_o:
    cmp x25, 2
    b.ne .ccm_x_xr
    orr x10, x10, x0
    b .ccm_x_c
.ccm_x_xr:
    eor x10, x10, x0
.ccm_x_c:
    // Estimate single mov size: 5/6B if u32, 7B if s32, else 10B
    ldp x7, x8, [sp, 88]
    cmp x7, x86_enc.XR_GP32
    b.ne .ccm_x_sz64
    mov w10, w10
.ccm_x_sz64:
    lsr x11, x10, 32
    str x11, [sp, 120]          // hi32 == 0 -> uses 32-bit mov r32, imm32
    cbnz x11, .ccm_x_s32
    cmp x8, 8
    mov x3, 5
    cinc x3, x3, ge
    b .ccm_x_cmp
.ccm_x_s32:
    sxtw x11, w10
    cmp x10, x11
    mov x3, 7
    mov x4, 10
    csel x3, x3, x4, eq
.ccm_x_cmp:
    ldr x5, [x26, sapphire.SN_SIZE_B]
    ldr x6, [x23, sapphire.SN_SIZE_B]
    add x5, x5, x6
    cmp x3, x5
    b.ge .ccm_x_nx
    sub x9, x5, x3
    str x9, [sp, 112]
    ldr x0, [x26, sapphire.SN_FILE]
    ldr x1, [x26, sapphire.SN_LINE]
    adr x2, d_r_cmat
    bl advise.is_suppressed_at
    cbnz x0, .ccm_x_nx
    bl advise.sb_begin
    str x0, [sp, 104]
    adr x0, d_s_cm_x1
    bl advise.sb_cstr
    ldr x0, [sp, 96]
    ldr x11, [sp, 120]
    cbnz x11, .ccm_x_r64n
    bl advise.x64_reg32_name
    b .ccm_x_rn
.ccm_x_r64n:
    bl advise.x64_reg64_name
.ccm_x_rn:
    bl advise.sb_cstr
    adr x0, d_s_cm_x2
    bl advise.sb_cstr
    ldr x0, [sp, 112]
    bl advise.sb_u64
    adr x0, d_s_rzt_m3
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_cm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cmat
    ldr x2, [x26, sapphire.SN_FILE]
    ldr x3, [x26, sapphire.SN_LINE]
    ldr x4, [sp, 104 + 16]
    adr x5, d_s_cm_xact
    adr x6, d_s_cm_xcan
    adr x7, d_s_cm_xevs
    bl advise.push_finding
    add sp, sp, 16
.ccm_x_nx:
    add x22, x22, 1
    b .ccm_x_lp
.ccm_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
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

// check_direct_match_dispatch(x0=AdviseCtx*) — Both architectures proven
align 4
check_direct_match_dispatch:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    adr x0, d_r_dmd
    bl advise.is_rule_hidden
    cbnz x0, .cdm_ret
    ldr x20, [x28, sapphire.ST_MARMS]
    cbz x20, .cdm_ret
    ldr x21, [x28, sapphire.ST_MARM_LEN]
    mov x22, 0
.cdm_lp:
    cmp x22, x21
    b.ge .cdm_ret
    lsl x1, x22, 6
    add x23, x20, x1            // MatchArmMeta*
    ldr x0, [x23, sapphire.MAM_FILE]
    ldr x1, [x23, sapphire.MAM_LINE]
    adr x2, d_r_dmd
    bl advise.is_suppressed_at
    cbnz x0, .cdm_nx

    // Check [body_start, body_end) has NO labels/data and EXACTLY 1 direct jump
    ldr x24, [x23, sapphire.MAM_BODY_START]
    ldr x25, [x23, sapphire.MAM_BODY_END]
    mov x26, 0                  // insn_count
    mov x27, 0                  // body_idx
.cdm_blp:
    cmp x24, x25
    b.ge .cdm_bdone
    mov x0, x24
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.eq .cdm_binsn
    cmp x1, sapphire.STMT_ANCHOR
    b.ne .cdm_nx
    b .cdm_bnx
.cdm_binsn:
    add x26, x26, 1
    cmp x26, 1
    b.hi .cdm_nx
    mov x27, x24
.cdm_bnx:
    add x24, x24, 1
    b .cdm_blp
.cdm_bdone:
    cmp x26, 1
    b.ne .cdm_nx

    mov x0, x27
    bl core.stmt_ptr
    mov x24, x0                 // bst
    ldr x25, [x24, sapphire.SN_ARG1]
    cbz x25, .cdm_nx
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.eq .cdm_a64
    // x86: jmp <imm>
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.xm_jmp
    bl sys.streq
    cbz x0, .cdm_nx
    ldr x1, [x25, x86_enc.XI_NOPS]
    cmp x1, 1
    b.ne .cdm_nx
    add x6, x25, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_IMM
    b.ne .cdm_nx
    ldr x26, [x6, x86_enc.XO_BASE_CLS] // tgt_expr
    b .cdm_tgt
.cdm_a64:
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, advise.m_b
    bl sys.streq
    cbz x0, .cdm_nx
    ldr x1, [x25, a64_enc.AI_NOPS]
    cmp x1, 1
    b.ne .cdm_nx
    add x6, x25, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_IMM
    b.ne .cdm_nx
    ldr x26, [x6, a64_enc.AO_E] // tgt_expr
.cdm_tgt:
    cbz x26, .cdm_nx
    ldr x1, [x26, sapphire.EX_KIND]
    cmp x1, sapphire.EXPR_SYM
    b.eq .cdm_eval
    cmp x1, sapphire.EXPR_LOCAL
    b.eq .cdm_eval
    cmp x1, sapphire.EXPR_QUAL
    b.ne .cdm_nx
.cdm_eval:
    // Resolve target label to concrete address (reject unresolved/extern)
    mov x0, x24
    mov x1, x26
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .cdm_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_ADDR_DEF]
    cbz x1, .cdm_nx
    ldr x25, [x0, sapphire.SM_ADDR]       // target_addr

    // Compute orig_bytes across [cmp_start, span_end]
    ldr x6, [x23, sapphire.MAM_CMP_START]
    ldr x7, [x23, sapphire.MAM_HAS_EXIT]
    ldr x8, [x23, sapphire.MAM_EXIT_IDX]
    ldr x9, [x23, sapphire.MAM_BODY_END]
    sub x9, x9, 1
    cbnz x7, .cdm_se_ok
    mov x8, x9
.cdm_se_ok:
    mov x10, 0                          // orig_bytes
    mov x11, x6
.cdm_orig_lp:
    cmp x11, x8
    b.gt .cdm_orig_done
    stp x8, x10, [sp, -32]!
    str x11, [sp, 16]
    mov x0, x11
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_SIZE_B]
    ldr x11, [sp, 16]
    ldp x8, x10, [sp], 32
    add x10, x10, x1
    add x11, x11, 1
    b .cdm_orig_lp
.cdm_orig_done:
    str x10, [sp, 96]                   // orig_bytes

    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .cdm_chk_x86

    // AArch64: verify every conditional branch in [cmp_start, body_start) reaches target_addr within +-1 MiB
    ldr x11, [x23, sapphire.MAM_CMP_START]
    ldr x12, [x23, sapphire.MAM_BODY_START]
.cdm_a_lp:
    cmp x11, x12
    b.ge .cdm_a_sz
    stp x11, x12, [sp, -16]!
    mov x0, x11
    bl core.stmt_ptr
    mov x27, x0
    ldr x1, [x27, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cdm_a_nx
    ldr x2, [x27, sapphire.SN_ARG1]
    cbz x2, .cdm_a_nx
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, advise.m_cbz
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, advise.m_cbnz
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, d_m_beq
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, d_m_bne
    bl sys.streq
    cbz x0, .cdm_a_nx
.cdm_a_rng:
    ldr x3, [x28, sapphire.ST_ORG]
    ldr x4, [x27, sapphire.SN_OFFSET]
    add x3, x3, x4
    sub x5, x25, x3                     // delta = target_addr - cur_addr
    tst x5, 3
    b.ne .cdm_a_bad
    movi x6, 1048576
    cmn x5, x6
    b.lt .cdm_a_bad
    sub x6, x6, 4
    cmp x5, x6
    b.gt .cdm_a_bad
.cdm_a_nx:
    ldp x11, x12, [sp], 16
    add x11, x11, 1
    b .cdm_a_lp
.cdm_a_bad:
    add sp, sp, 16
    b .cdm_nx
.cdm_a_sz:
    ldr x1, [x23, sapphire.MAM_HAS_EXIT]
    add x1, x1, 1
    lsl x1, x1, 2                       // insns_saved * 4
    ldr x10, [sp, 96]
    cmp x10, x1
    b.le .cdm_nx
    b .cdm_emit

.cdm_chk_x86:
    // x86-64: measure cand_bytes across [cmp_start, body_start) (2B rel8 vs 6B rel32 per jz/jnz)
    ldr x0, [x23, sapphire.MAM_CMP_START]
    bl core.stmt_ptr
    ldr x3, [x28, sapphire.ST_ORG]
    ldr x4, [x0, sapphire.SN_OFFSET]
    add x3, x3, x4                      // base_addr
    str x3, [sp, 104]
    mov x13, 0                          // cand_bytes
    ldr x11, [x23, sapphire.MAM_CMP_START]
    ldr x12, [x23, sapphire.MAM_BODY_START]
.cdm_x_lp:
    cmp x11, x12
    b.ge .cdm_x_done
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]
    mov x0, x11
    bl core.stmt_ptr
    mov x27, x0
    ldr x1, [x27, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cdm_x_nins
    ldr x2, [x27, sapphire.SN_ARG1]
    cbz x2, .cdm_x_addsz
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jnz
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jz
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jne
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, sapphire.SN_ARG1]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_je
    bl sys.streq
    cbz x0, .cdm_x_addsz
.cdm_x_jcc:
    ldr x13, [sp, 16]
    ldr x3, [sp, 104 + 32]              // base_addr
    add x4, x3, x13
    add x4, x4, 2
    sub x5, x25, x4                     // rel_short
    cmn x5, 128
    b.lt .cdm_x_j6
    cmp x5, 127
    b.gt .cdm_x_j6
    mov x1, 2
    b .cdm_x_acc
.cdm_x_j6:
    mov x1, 6
    b .cdm_x_acc
.cdm_x_addsz:
    ldr x1, [x27, sapphire.SN_SIZE_B]
.cdm_x_acc:
    ldr x13, [sp, 16]
    add x13, x13, x1
    b .cdm_x_nx
.cdm_x_nins:
    ldr x13, [sp, 16]
.cdm_x_nx:
    ldp x11, x12, [sp], 32
    add x11, x11, 1
    b .cdm_x_lp
.cdm_x_done:
    ldr x10, [sp, 96]                   // orig_bytes
    cmp x13, x10
    b.ge .cdm_nx

.cdm_emit:
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_dm_m1
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_target_expr
    adr x0, d_s_dm_m2
    bl advise.sb_cstr
    ldr x1, [x23, sapphire.MAM_HAS_EXIT]
    add x0, x1, 1
    bl advise.sb_u64
    adr x0, d_s_dm_m3
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_dm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_dmd
    ldr x2, [x23, sapphire.MAM_FILE]
    ldr x3, [x23, sapphire.MAM_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_dm_act
    adr x6, d_s_dm_can
    adr x7, d_s_dm_evs
    bl advise.push_finding
    add sp, sp, 16

.cdm_nx:
    add x22, x22, 1
    b .cdm_lp
.cdm_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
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

