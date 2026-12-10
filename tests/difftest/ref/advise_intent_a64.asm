// Sapphire Advisor — Intent & Loop Optimization Rules (--intent)

// ============================================================================
// Batch 2 Intent Rules: paired-memory, indexed-memory, tail-call, leaf-frame
// ============================================================================

// check_paired_memory(x0=AdviseCtx*) — AArch64 --intent
align 4
check_paired_memory:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .cpm_ret
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .cpm_ret
    adr x0, d_r_pmem
    bl advise.is_rule_hidden
    cbnz x0, .cpm_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    mov x22, 0
.cpm_lp:
    cmp x22, x20
    b.ge .cpm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // s2
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cpm_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .cpm_nx
    ldr x24, [x23, sapphire.SN_ARG1]
    cbz x24, .cpm_nx
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .cpm_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, advise.m_ldr
    bl sys.streq
    mov x25, 1                  // is_ldr = 1
    cbnz x0, .cpm_op2
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, advise.m_str
    bl sys.streq
    mov x25, 0
    cbz x0, .cpm_nx
.cpm_op2:
    add x6, x24, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cpm_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MEM
    b.ne .cpm_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cbnz x1, .cpm_nx            // must be AMEM_OFF (0)

    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cpm_nx
    bl core.stmt_ptr
    mov x26, x0                 // s1
    ldr x1, [x26, sapphire.SN_SUGAR]
    cbnz x1, .cpm_nx
    ldr x27, [x26, sapphire.SN_ARG1]
    cbz x27, .cpm_nx
    ldr x1, [x27, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .cpm_nx
    ldr x0, [x27, a64_enc.AI_MNEM]
    ldr x1, [x24, a64_enc.AI_MNEM]
    bl sys.streq
    cbz x0, .cpm_nx

    add x6, x27, a64_enc.AI_OPS // ins1 ops
    add x7, x24, a64_enc.AI_OPS // ins2 ops
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cpm_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MEM
    b.ne .cpm_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cbnz x1, .cpm_nx

    ldr x8,  [x6, a64_enc.AO_A] // r1.cls
    ldr x9,  [x6, a64_enc.AO_B] // r1.num
    ldr x10, [x7, a64_enc.AO_A] // r2.cls
    ldr x11, [x7, a64_enc.AO_B] // r2.num
    cmp x8, x10
    b.ne .cpm_nx
    cmp x8, a64_enc.RCLS_X
    b.eq .cpm_rok
    cmp x8, a64_enc.RCLS_W
    b.ne .cpm_nx
.cpm_rok:
    cmp x9, 30
    b.hi .cpm_nx
    cmp x11, 30
    b.hi .cpm_nx
    // Same base register
    ldr x12, [x6, a64_enc.AO_SIZE + a64_enc.AO_B] // b1
    ldr x13, [x7, a64_enc.AO_SIZE + a64_enc.AO_B] // b2
    cmp x12, x13
    b.ne .cpm_nx
    cbz x25, .cpm_offs
    cmp x9, x11
    b.eq .cpm_nx                // ldp Rt1==Rt2 UNPREDICTABLE
    cmp x12, 31
    b.eq .cpm_offs
    cmp x9, x12
    b.eq .cpm_nx                // first load clobbers base
.cpm_offs:
    stp x8, x9, [sp, 88]        // r_cls, r1
    stp x11, x12, [sp, 104]     // r2, base
    // Evaluate off1, off2
    mov x0, 0
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_E]
    cbz x1, .cpm_o1ok
    mov x0, x26
    bl advise.eval_pure_i64
    cbz x1, .cpm_nx
.cpm_o1ok:
    str x0, [sp, 120]           // off1
    add x7, x24, a64_enc.AI_OPS
    mov x0, 0
    ldr x1, [x7, a64_enc.AO_SIZE + a64_enc.AO_E]
    cbz x1, .cpm_o2ok
    mov x0, x23
    bl advise.eval_pure_i64
    cbz x1, .cpm_nx
.cpm_o2ok:
    ldr x1, [sp, 120]           // off1
    ldr x8, [sp, 88]            // r_cls
    mov x2, 8
    mov x3, 4
    cmp x8, a64_enc.RCLS_X
    csel x2, x2, x3, eq         // elem = 8 or 4
    add x4, x1, x2
    cmp x0, x4
    b.ne .cpm_nx
    sub x5, x2, 1
    tst x1, x5
    b.ne .cpm_nx                // must be aligned to elem
    sdiv x6, x1, x2             // scaled
    cmn x6, 64
    b.lt .cpm_nx
    cmp x6, 63
    b.gt .cpm_nx

    ldr x0, [x26, sapphire.SN_FILE]
    ldr x1, [x26, sapphire.SN_LINE]
    adr x2, d_r_pmem
    bl advise.is_suppressed_at
    cbnz x0, .cpm_nx

    bl advise.sb_begin
    str x0, [sp, 128]
    adr x0, d_s_pm_m1
    bl advise.sb_cstr
    adr x0, advise.m_ldp
    adr x1, advise.m_stp
    cbnz x25, .cpm_mn
    mov x0, x1
.cpm_mn:
    bl advise.sb_cstr
    mov w0, ' '
    bl advise.sb_ch
    ldp x0, x1, [sp, 88]
    bl advise.sb_a64_reg
    adr x0, advise.s_cma
    bl advise.sb_cstr
    ldr x0, [sp, 88]
    ldr x1, [sp, 104]
    bl advise.sb_a64_reg
    adr x0, d_s_pm_m2
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_pm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_pmem
    ldr x2, [x26, sapphire.SN_FILE]
    ldr x3, [x26, sapphire.SN_LINE]
    ldr x4, [sp, 128 + 16]
    adr x5, d_s_pm_act
    adr x6, d_s_pm_can
    adr x7, d_s_pm_evs
    bl advise.push_finding
    add sp, sp, 16

.cpm_nx:
    add x22, x22, 1
    b .cpm_lp
.cpm_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
d_r_pmem:   byte "paired-memory", 0
d_s_pm_m1:  byte "Adjacent accesses can be written `", 0
d_s_pm_m2:  byte ", ...` to save 1 instruction (4 bytes here) if normal (non-MMIO) memory; performance is CPU-dependent.", 0
d_s_pm_act: byte "adjacent ldr/str pair (8 bytes)", 0
d_s_pm_can: byte "ldp/stp pair (4 bytes, code-size choice)", 0
d_s_pm_evs: byte "single-entry adjacent accesses on same base within imm7 range; merging changes fault granularity", 0
d_s_pm_cs:  byte "intent question: -1 instruction, -4 bytes (8 -> 4)", 0

// a64_is_basic_mem_mnem(x0=mnem) -> x0=1/0
align 4
a64_is_basic_mem_mnem:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    cbz x19, .bm_no
    adr x1, advise.m_ldr
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, advise.m_str
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, advise.m_ldrb
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, advise.m_strb
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, advise.m_ldrh
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, advise.m_strh
    bl sys.streq
    cbnz x0, .bm_yes
.bm_no:
    mov x0, 0
    b .bm_ret
.bm_yes:
    mov x0, 1
.bm_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// a64_extract_base_bump(x0=st, x1=A64Insn*) -> x0=ok(1/0), x1=base_num(0..31), x2=delta(-256..255, !=0)
align 4
a64_extract_base_bump:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0                 // st
    mov x20, x1                 // ins
    ldr x2, [x20, a64_enc.AI_NOPS]
    cmp x2, 3
    b.ne .ebb_no
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    mov x21, 0                  // is_sub = 0
    cbnz x0, .ebb_ops
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    mov x21, 1
    cbz x0, .ebb_no
.ebb_ops:
    add x6, x20, a64_enc.AI_OPS
    ldr x2, [x6, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ebb_no
    ldr x2, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ebb_no
    ldr x2, [x6, 2 * a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_IMM
    b.ne .ebb_no
    ldr x3, [x6, a64_enc.AO_A]  // cls
    ldr x4, [x6, a64_enc.AO_B]  // num
    ldr x5, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    ldr x7, [x6, a64_enc.AO_SIZE + a64_enc.AO_B]
    cmp x3, x5
    b.ne .ebb_no
    cmp x4, x7
    b.ne .ebb_no
    cmp x3, a64_enc.RCLS_SP
    b.eq .ebb_sp
    cmp x3, a64_enc.RCLS_X
    b.ne .ebb_no
    cmp x4, 30
    b.hi .ebb_no
    b .ebb_ev
.ebb_sp:
    mov x4, 31
.ebb_ev:
    str x4, [sp, -16]!
    mov x0, x19
    ldr x1, [x6, 2 * a64_enc.AO_SIZE + a64_enc.AO_E]
    bl advise.eval_pure_i64
    ldr x4, [sp], 16
    cbz x1, .ebb_no
    cbz x21, .ebb_pos
    neg x0, x0
.ebb_pos:
    cbz x0, .ebb_no
    cmn x0, 256
    b.lt .ebb_no
    cmp x0, 255
    b.gt .ebb_no
    mov x2, x0
    mov x1, x4
    mov x0, 1
    b .ebb_ret
.ebb_no:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ebb_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// check_indexed_memory(x0=AdviseCtx*) — AArch64 --intent
align 4
check_indexed_memory:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.ne .cim_ret
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .cim_ret
    adr x0, d_r_imem
    bl advise.is_rule_hidden
    cbnz x0, .cim_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    mov x22, 0
.cim_lp:
    cmp x22, x20
    b.ge .cim_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // s2
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cim_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .cim_nx
    mov x0, x19
    mov x1, x22
    bl advise.find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cim_nx
    bl core.stmt_ptr
    mov x24, x0                 // s1
    ldr x1, [x24, sapphire.SN_SUGAR]
    cbnz x1, .cim_nx
    ldr x25, [x24, sapphire.SN_ARG1]  // ins1
    ldr x26, [x23, sapphire.SN_ARG1]  // ins2
    cbz x25, .cim_nx
    cbz x26, .cim_nx

    // Case 1 (post-index): ins1 = mem, ins2 = base bump
    ldr x0, [x25, a64_enc.AI_MNEM]
    bl a64_is_basic_mem_mnem
    cbz x0, .cim_try_pre
    ldr x1, [x25, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .cim_try_pre
    mov x0, x23
    mov x1, x26
    bl a64_extract_base_bump
    cbz x0, .cim_try_pre
    str x1, [sp, 88]            // base_num
    str x2, [sp, 96]            // delta
    mov x27, 1                  // is_post = 1
    str x24, [sp, 104]          // mem_st = s1
    str x25, [sp, 112]          // mem_ins = ins1
    b .cim_chk_mem

.cim_try_pre:
    // Case 2 (pre-index): ins1 = base bump, ins2 = mem
    ldr x0, [x26, a64_enc.AI_MNEM]
    bl a64_is_basic_mem_mnem
    cbz x0, .cim_nx
    ldr x1, [x26, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .cim_nx
    mov x0, x24
    mov x1, x25
    bl a64_extract_base_bump
    cbz x0, .cim_nx
    str x1, [sp, 88]
    str x2, [sp, 96]
    mov x27, 0                  // is_post = 0
    str x23, [sp, 104]          // mem_st = s2
    str x26, [sp, 112]          // mem_ins = ins2

.cim_chk_mem:
    ldr x6, [sp, 112]           // mem_ins
    add x6, x6, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cim_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MEM
    b.ne .cim_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cbnz x1, .cim_nx            // must be AMEM_OFF
    ldr x2, [x6, a64_enc.AO_SIZE + a64_enc.AO_B] // mem base
    ldr x3, [sp, 88]            // bump base
    cmp x2, x3
    b.ne .cim_nx
    // Reject Rt == base for GP register transfers (writeback with Rt==Rn is UNPREDICTABLE)
    cmp x3, 31
    b.eq .cim_chk_off
    ldr x4, [x6, a64_enc.AO_A]  // Rt class
    cmp x4, a64_enc.RCLS_X
    b.eq .cim_rt_gp
    cmp x4, a64_enc.RCLS_W
    b.ne .cim_chk_off
.cim_rt_gp:
    ldr x4, [x6, a64_enc.AO_B]  // Rt num
    cmp x4, x3
    b.eq .cim_nx
.cim_chk_off:
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_E]
    cbz x1, .cim_emit
    ldr x0, [sp, 104]
    bl advise.eval_pure_i64
    cbz x1, .cim_nx
    cbnz x0, .cim_nx            // offset must be 0

.cim_emit:
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, d_r_imem
    bl advise.is_suppressed_at
    cbnz x0, .cim_nx

    bl advise.sb_begin
    str x0, [sp, 120]
    adr x0, d_s_im_m1
    bl advise.sb_cstr
    ldr x6, [sp, 112]
    ldr x0, [x6, a64_enc.AI_MNEM]
    bl advise.sb_cstr
    adr x0, d_s_im_m2
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_pm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_imem
    ldr x2, [x24, sapphire.SN_FILE]
    ldr x3, [x24, sapphire.SN_LINE]
    ldr x4, [sp, 120 + 16]
    adr x5, d_s_im_act
    adr x6, d_s_im_can
    adr x7, d_s_im_evs
    bl advise.push_finding
    add sp, sp, 16

.cim_nx:
    add x22, x22, 1
    b .cim_lp
.cim_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
d_r_imem:   byte "indexed-memory", 0
d_s_im_m1:  byte "Pointer update and `", 0
d_s_im_m2:  byte "` can be folded into pre/post-indexed addressing to save 1 instruction (4 bytes here) if fault-time base state is not relied on.", 0
d_s_im_act: byte "ldr/str + add/sub base (8 bytes)", 0
d_s_im_can: byte "pre/post-indexed ldr/str (4 bytes, code-size choice)", 0
d_s_im_evs: byte "single-entry base update + zero-offset access within imm9 [-256, 255]", 0

// check_tail_call(x0=AdviseCtx*) — Both architectures --intent
align 4
check_tail_call:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .ctc_ret
    adr x0, d_r_tcall
    bl advise.is_rule_hidden
    cbnz x0, .ctc_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 1
.ctc_lp:
    cmp x22, x20
    b.ge .ctc_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // rs (ret)
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .ctc_nx
    ldr x1, [x23, sapphire.SN_SUGAR]
    cbnz x1, .ctc_nx
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_RET
    b.eq .ctc_nx
    ldr x4, [x3, advise.CF_INBR]
    cbnz x4, .ctc_nx

    // Walk backward across anchors/private labels to find immediately preceding insn
    mov x24, x22
.ctc_bk:
    cbz x24, .ctc_nx
    sub x24, x24, 1
    mov x0, x24
    bl core.stmt_ptr
    mov x25, x0
    ldr x1, [x25, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_ANCHOR
    b.eq .ctc_bk
    cmp x1, sapphire.STMT_INSN
    b.eq .ctc_gotp
    cbnz x1, .ctc_nx            // not STMT_LABEL
    ldr x0, [x25, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .ctc_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_PRIVATE_LABEL
    b.ne .ctc_nx
    mov x2, advise.CF_SIZE
    madd x3, x24, x2, x21
    ldr x4, [x3, advise.CF_INBR]
    cbnz x4, .ctc_nx
    b .ctc_bk

.ctc_gotp:
    ldr x1, [x25, sapphire.SN_SUGAR]
    cbnz x1, .ctc_nx
    mov x2, advise.CF_SIZE
    madd x3, x24, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_CALL
    b.eq .ctc_nx
    ldr x26, [x3, advise.CF_BRTGT]
    cbz x26, .ctc_nx

    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, d_r_tcall
    bl advise.is_suppressed_at
    cbnz x0, .ctc_nx

    bl advise.sb_begin
    str x0, [sp, 88]
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.eq .ctc_xmsg
    adr x0, d_s_tc_a1
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_target_expr
    adr x0, d_s_tc_a2
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_target_expr
    adr x0, d_s_tc_a3
    bl advise.sb_cstr
    b .ctc_mdone
.ctc_xmsg:
    adr x0, d_s_tc_x1
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_target_expr
    adr x0, d_s_tc_x2
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_target_expr
    adr x0, d_s_tc_x3
    bl advise.sb_cstr
.ctc_mdone:
    bl advise.sb_end

    adr x0, d_s_tc_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_tcall
    ldr x2, [x25, sapphire.SN_FILE]
    ldr x3, [x25, sapphire.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_tc_act
    adr x6, d_s_tc_can
    adr x7, d_s_tc_evs
    bl advise.push_finding
    add sp, sp, 16

.ctc_nx:
    add x22, x22, 1
    b .ctc_lp
.ctc_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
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

// check_leaf_frame(x0=AdviseCtx*) — Both architectures --intent
align 4
check_leaf_frame:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .clf_ret
    adr x0, d_r_lfr
    bl advise.is_rule_hidden
    cbnz x0, .clf_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.clf_lp:
    cmp x22, x20
    b.ge .clf_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cbnz x1, .clf_nx            // must be STMT_LABEL (0)
    ldr x0, [x0, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_LABEL
    b.ne .clf_nx
    ldr x23, [x0, sapphire.SM_NAME]   // fn_name

    add x0, x22, 1
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x24, x0                 // first idx
    bl core.stmt_ptr
    mov x25, x0                 // f0
    ldr x1, [x25, sapphire.SN_BITS]
    cmp x1, 64
    b.ne .clf_nx
    ldr x1, [x25, sapphire.SN_SUGAR]
    cbnz x1, .clf_nx
    ldr x26, [x25, sapphire.SN_ARG1]
    cbz x26, .clf_nx

    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.eq .clf_x86

    // ---- AArch64: stp x29, x30, [sp, #-N]! ... ldp x29, x30, [sp], #N; ret ----
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, advise.m_stp
    bl sys.streq
    cbz x0, .clf_nx
    ldr x1, [x26, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .clf_nx
    add x6, x26, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_nx
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .clf_nx
    ldr x1, [x6, a64_enc.AO_B]
    cmp x1, 29
    b.ne .clf_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .clf_nx
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_B]
    cmp x1, 30
    b.ne .clf_nx
    add x7, x6, 2 * a64_enc.AO_SIZE
    ldr x1, [x7, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MEM
    b.ne .clf_nx
    ldr x1, [x7, a64_enc.AO_A]
    cmp x1, a64_enc.AMEM_PRE
    b.ne .clf_nx
    ldr x1, [x7, a64_enc.AO_B]
    cmp x1, 31                  // sp
    b.ne .clf_nx
    mov x0, x25
    ldr x1, [x7, a64_enc.AO_E]
    bl advise.eval_pure_i64
    cbz x1, .clf_nx
    neg x0, x0                  // frame_sz
    cmp x0, 0
    b.le .clf_nx
    str x0, [sp, 88]            // frame_sz

    add x27, x24, 1             // body_start
    mov x0, 2
    str x0, [sp, 96]            // frame_insns = 2
    // Optional `mov x29, sp`
    mov x0, x27
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clf_a_scan
    str x0, [sp, 104]
    mov x1, x0
    mov x0, x19
    bl advise.find_single_entry_prev_insn
    cmp x0, x24
    b.ne .clf_a_scan
    ldr x0, [sp, 104]
    bl core.stmt_ptr
    ldr x2, [x0, sapphire.SN_ARG1]
    cbz x2, .clf_a_scan
    str x2, [sp, 112]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, advise.m_mov
    bl sys.streq
    cbz x0, .clf_a_scan
    ldr x2, [sp, 112]
    ldr x1, [x2, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .clf_a_scan
    add x6, x2, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_a_scan
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .clf_a_scan
    ldr x1, [x6, a64_enc.AO_B]
    cmp x1, 29
    b.ne .clf_a_scan
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_a_scan
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_SP
    b.ne .clf_a_scan
    ldr x27, [sp, 104]
    add x27, x27, 1
    mov x0, 3
    str x0, [sp, 96]

.clf_a_scan:
    add x10, x27, 48
    cmp x10, x20
    csel x10, x20, x10, hi
    str x10, [sp, 104]          // scan_lim
.clf_a_lp:
    ldr x10, [sp, 104]
    cmp x27, x10
    b.ge .clf_nx
    mov x0, x27
    bl core.stmt_ptr
    mov x26, x0                 // sk
    ldr x1, [x26, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_ANCHOR
    b.eq .clf_a_snx
    cbnz x1, .clf_a_isn
    ldr x0, [x26, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cbz x1, .clf_nx
    b .clf_a_snx
.clf_a_isn:
    cmp x1, sapphire.STMT_INSN
    b.ne .clf_nx
    ldr x2, [x26, sapphire.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, advise.m_ldp
    bl sys.streq
    cbz x0, .clf_a_body
    ldr x2, [sp, 112]
    ldr x1, [x2, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .clf_a_body
    add x6, x2, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_a_body
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .clf_a_body
    ldr x1, [x6, a64_enc.AO_B]
    cmp x1, 29
    b.ne .clf_a_body
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .clf_a_body
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .clf_a_body
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_B]
    cmp x1, 30
    b.ne .clf_a_body
    add x7, x6, 2 * a64_enc.AO_SIZE
    ldr x1, [x7, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_MEM
    b.ne .clf_a_body
    ldr x1, [x7, a64_enc.AO_A]
    cmp x1, a64_enc.AMEM_POST
    b.ne .clf_a_body
    ldr x1, [x7, a64_enc.AO_B]
    cmp x1, 31
    b.ne .clf_a_body
    mov x0, x26
    ldr x1, [x7, a64_enc.AO_E]
    bl advise.eval_pure_i64
    cbz x1, .clf_nx
    ldr x3, [sp, 88]
    cmp x0, x3
    b.ne .clf_nx
    add x0, x27, 1
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x3, advise.CF_SIZE
    madd x4, x0, x3, x21
    ldr x5, [x4, advise.CF_META]
    tst x5, advise.CFM_RET
    b.eq .clf_nx
    mov x1, x0
    mov x0, x19
    bl advise.find_single_entry_prev_insn
    cmp x0, x27
    b.ne .clf_nx
    b .clf_emit_a
.clf_a_body:
    mov x3, advise.CF_SIZE
    madd x4, x27, x3, x21
    ldr x5, [x4, advise.CF_META]
    mov x6, advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
    tst x5, x6
    b.ne .clf_nx
    ldr x5, [x4, advise.CF_RREGS]
    ldr x6, [x4, advise.CF_WREGS]
    orr x5, x5, x6
    movi x7, (1 << 29) | (1 << 30) | (1 << 31)
    tst x5, x7
    b.ne .clf_nx
.clf_a_snx:
    add x27, x27, 1
    b .clf_a_lp

.clf_emit_a:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, d_r_lfr
    bl advise.is_suppressed_at
    cbnz x0, .clf_nx
    bl advise.sb_begin
    str x0, [sp, 120]
    adr x0, d_s_lf_m1
    bl advise.sb_cstr
    mov x0, x23
    bl advise.sb_cstr
    adr x0, d_s_lf_a2
    bl advise.sb_cstr
    ldr x0, [sp, 96]
    bl advise.sb_u64
    adr x0, d_s_lf_a3
    bl advise.sb_cstr
    bl advise.sb_end
    b .clf_push

    // ---- x86-64: push rbp; mov rbp, rsp ... pop rbp; ret ----
.clf_x86:
    ldr x0, [x26, x86_enc.XI_MNEM]
    adr x1, advise.xm_push
    bl sys.streq
    cbz x0, .clf_nx
    ldr x1, [x26, x86_enc.XI_NOPS]
    cmp x1, 1
    b.ne .clf_nx
    add x6, x26, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_RNUM]
    cmp x1, 5                   // rbp
    b.ne .clf_nx
    add x0, x24, 1
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x27, x0                 // second idx
    mov x1, x0
    mov x0, x19
    bl advise.find_single_entry_prev_insn
    cmp x0, x24
    b.ne .clf_nx
    mov x0, x27
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_SUGAR]
    cbnz x1, .clf_nx
    ldr x2, [x0, sapphire.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, advise.m_mov
    bl sys.streq
    cbz x0, .clf_nx
    ldr x2, [sp, 112]
    ldr x1, [x2, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .clf_nx
    add x6, x2, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_RNUM]
    cmp x1, 5
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .clf_nx
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_RNUM]
    cmp x1, 4                   // rsp
    b.ne .clf_nx

    add x27, x27, 1
    add x10, x27, 48
    cmp x10, x20
    csel x10, x20, x10, hi
    str x10, [sp, 104]
.clf_x_lp:
    ldr x10, [sp, 104]
    cmp x27, x10
    b.ge .clf_nx
    mov x0, x27
    bl core.stmt_ptr
    mov x26, x0
    ldr x1, [x26, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_ANCHOR
    b.eq .clf_x_snx
    cbnz x1, .clf_x_isn
    ldr x0, [x26, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cbz x1, .clf_nx
    b .clf_x_snx
.clf_x_isn:
    cmp x1, sapphire.STMT_INSN
    b.ne .clf_nx
    ldr x2, [x26, sapphire.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, advise.xm_pop
    bl sys.streq
    cbz x0, .clf_x_body
    ldr x2, [sp, 112]
    ldr x1, [x2, x86_enc.XI_NOPS]
    cmp x1, 1
    b.ne .clf_x_body
    add x6, x2, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .clf_x_body
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .clf_x_body
    ldr x1, [x6, x86_enc.XO_RNUM]
    cmp x1, 5
    b.ne .clf_x_body
    add x0, x27, 1
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x3, advise.CF_SIZE
    madd x4, x0, x3, x21
    ldr x5, [x4, advise.CF_META]
    tst x5, advise.CFM_RET
    b.eq .clf_nx
    mov x1, x0
    mov x0, x19
    bl advise.find_single_entry_prev_insn
    cmp x0, x27
    b.ne .clf_nx
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, d_r_lfr
    bl advise.is_suppressed_at
    cbnz x0, .clf_nx
    bl advise.sb_begin
    str x0, [sp, 120]
    adr x0, d_s_lf_m1
    bl advise.sb_cstr
    mov x0, x23
    bl advise.sb_cstr
    adr x0, d_s_lf_x2
    bl advise.sb_cstr
    bl advise.sb_end
    b .clf_push
.clf_x_body:
    mov x3, advise.CF_SIZE
    madd x4, x27, x3, x21
    ldr x5, [x4, advise.CF_META]
    mov x6, advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
    tst x5, x6
    b.ne .clf_nx
    ldr x5, [x4, advise.CF_RREGS]
    ldr x6, [x4, advise.CF_WREGS]
    orr x5, x5, x6
    tst x5, (1 << 4) | (1 << 5)
    b.ne .clf_nx
.clf_x_snx:
    add x27, x27, 1
    b .clf_x_lp

.clf_push:
    adr x0, d_s_lf_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_lfr
    ldr x2, [x25, sapphire.SN_FILE]
    ldr x3, [x25, sapphire.SN_LINE]
    ldr x4, [sp, 120 + 16]
    adr x5, d_s_lf_act
    adr x6, d_s_lf_can
    adr x7, d_s_lf_evs
    bl advise.push_finding
    add sp, sp, 16

.clf_nx:
    add x22, x22, 1
    b .clf_lp
.clf_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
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
// + Deterministic Finding Sort
// ============================================================================

// is_simple_loop_region(x0=AdviseCtx*, x1=head, x2=backedge, x3=max_insns, x4=allow_internal_br) -> x0=1/0
align 4
is_simple_loop_region:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    cmp x1, x2
    b.hs .slr_no
    ldr x19, [x0, advise.AC_CFG]
    mov x20, x1                 // k = head
    mov x21, x2                 // backedge
    mov x22, x3                 // max_insns
    mov x23, x4                 // allow_br
    mov x24, 0                  // icount = 0
.slr_lp:
    cmp x20, x21
    b.hi .slr_done
    mov x0, x20
    bl core.stmt_ptr
    ldr x5, [x0, sapphire.SN_KIND]
    cbz x5, .slr_nx             // STMT_LABEL
    cmp x5, sapphire.STMT_ANCHOR
    b.eq .slr_nx
    cmp x5, sapphire.STMT_INSN
    b.ne .slr_no
    add x24, x24, 1
    cmp x24, x22
    b.gt .slr_no
    mov x6, advise.CF_SIZE
    madd x7, x20, x6, x19
    ldr x8, [x7, advise.CF_META]
    mov x9, advise.CFM_ESCAPES | advise.CFM_CALL | advise.CFM_RET
    tst x8, x9
    b.ne .slr_no
    cmp x20, x21
    b.hs .slr_nx
    cbnz x23, .slr_nx
    mov x9, advise.CFM_UNCOND | advise.CFM_COND
    tst x8, x9
    b.ne .slr_no
.slr_nx:
    add x20, x20, 1
    b .slr_lp
.slr_done:
    cmp x24, 2
    cset x0, ge
    b .slr_ret
.slr_no:
    mov x0, 0
.slr_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// check_loop_backedge(x0=AdviseCtx*) — Both architectures --intent
align 4
check_loop_backedge:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .clb_ret
    adr x0, d_r_lbe
    bl advise.is_rule_hidden
    cbnz x0, .clb_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.clb_lp:
    cmp x22, x20
    b.ge .clb_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st
    ldr x1, [x23, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .clb_nx
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_UNCOND
    b.eq .clb_nx
    ldr x24, [x3, advise.CF_SUCC0]     // head
    cmp x24, 0
    b.lt .clb_nx
    cmp x24, x22
    b.ge .clb_nx

    mov x0, x24
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clb_nx
    cmp x0, x22
    b.ge .clb_nx
    mov x25, x0                 // h0
    mov x2, advise.CF_SIZE
    madd x3, x25, x2, x21
    ldr x4, [x3, advise.CF_META]
    mov x26, x25                // br
    tst x4, advise.CFM_COND
    b.ne .clb_chk_exit
    add x0, x25, 1
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .clb_nx
    cmp x0, x22
    b.ge .clb_nx
    mov x26, x0
    mov x2, advise.CF_SIZE
    madd x3, x26, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_COND
    b.eq .clb_nx
.clb_chk_exit:
    mov x2, advise.CF_SIZE
    madd x3, x26, x2, x21
    ldr x4, [x3, advise.CF_SUCC1]      // exit_tgt
    cmp x4, x22
    b.le .clb_nx

    ldr x0, [x23, sapphire.SN_FILE]
    ldr x1, [x23, sapphire.SN_LINE]
    adr x2, d_r_lbe
    bl advise.is_suppressed_at
    cbnz x0, .clb_nx

    mov x0, x25
    bl core.stmt_ptr
    ldr x27, [x0, sapphire.SN_LINE] // hdr_line
    bl advise.sb_begin
    str x0, [sp, 88]
    adr x0, d_s_lb_m1
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_u64
    adr x0, d_s_lb_m2
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_lb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_lbe
    ldr x2, [x23, sapphire.SN_FILE]
    ldr x3, [x23, sapphire.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_lb_act
    adr x6, d_s_lb_can
    adr x7, d_s_lb_evs
    bl advise.push_finding
    add sp, sp, 16

.clb_nx:
    add x22, x22, 1
    b .clb_lp
.clb_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
d_r_lbe:    byte "loop-backedge", 0
d_s_lb_m1:  byte "Loop backedge jumps unconditionally back to the header test at line ", 0
d_s_lb_m2:  byte " (2 branches per iteration). Guarding entry and using a bottom-tested `repeat ... until` executes 1 branch per iteration.", 0
d_s_lb_act: byte "top-tested loop: header exit branch + unconditional backedge", 0
d_s_lb_can: byte "guarded bottom-tested loop (`if ... then repeat ... until ... end`)", 0
d_s_lb_evs: byte "unconditional backward branch targets a loop header whose exit test branches past this jump", 0
d_s_lb_cs:  byte "intent question: trades duplicated entry guard for 1 fewer branch per iteration", 0

// check_accumulator_chain(x0=AdviseCtx*) — Both architectures --intent
align 4
check_accumulator_chain:
    stp x29, x30, [sp, -160]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp,  88] = counts_buf (32*8), [sp,  96] = op_buf (32*8)
    // [sp, 104] = first_buf (32*8),  [sp, 112] = clob_mask (u64)

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .cac_ret
    adr x0, d_r_acc
    bl advise.is_rule_hidden
    cbnz x0, .cac_ret

    mov x0, 32 * 8 * 3
    bl sys.alloc
    str x0, [sp, 88]
    add x1, x0, 32 * 8
    str x1, [sp, 96]
    add x1, x1, 32 * 8
    str x1, [sp, 104]

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.cac_lp:
    cmp x22, x20
    b.ge .cac_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cac_nx
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_META]
    mov x23, -1                 // head
    tst x4, advise.CFM_COND
    b.eq .cac_try_u
    ldr x5, [x3, advise.CF_SUCC1]
    cmp x5, 0
    b.lt .cac_try_u
    cmp x5, x22
    b.ge .cac_try_u
    mov x23, x5
    b .cac_got_h
.cac_try_u:
    tst x4, advise.CFM_UNCOND
    b.eq .cac_nx
    ldr x5, [x3, advise.CF_SUCC0]
    cmp x5, 0
    b.lt .cac_nx
    cmp x5, x22
    b.ge .cac_nx
    mov x23, x5
.cac_got_h:
    mov x0, x19
    mov x1, x23
    mov x2, x22
    mov x3, 32
    mov x4, 1
    bl is_simple_loop_region
    cbz x0, .cac_nx

    // Zero per-loop tracking arrays
    ldr x6, [sp, 88]
    mov x7, 0
.cac_z:
    cmp x7, 96
    b.ge .cac_zd
    str xzr, [x6, x7, lsl 3]
    add x7, x7, 1
    b .cac_z
.cac_zd:
    str xzr, [sp, 112]          // clob_mask = 0

    mov x24, x23                // k = head
.cac_klp:
    cmp x24, x22
    b.ge .cac_scan_r
    mov x0, x24
    bl core.stmt_ptr
    mov x25, x0                 // sk
    ldr x1, [x25, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cac_knx
    ldr x26, [x25, sapphire.SN_ARG1]
    cbz x26, .cac_knx

    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.eq .cac_x86_k

    // AArch64: add/eor/orr/and xR, xR, xSrc (3 ops)
    ldr x27, [x26, a64_enc.AI_MNEM]
    mov x0, x27
    adr x1, advise.m_add
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, advise.d_m_eor
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, advise.d_m_orr
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, advise.m_and
    bl sys.streq
    cbz x0, .cac_k_clob
.cac_a_okm:
    ldr x1, [x26, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .cac_k_clob
    add x6, x26, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cac_k_clob
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .cac_k_clob
    ldr x7, [x6, a64_enc.AO_B]  // r
    cmp x7, 30
    b.hi .cac_k_clob
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cac_k_clob
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.ne .cac_k_clob
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_B]
    cmp x1, x7
    b.ne .cac_k_clob
    ldr x1, [x6, 2 * a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cac_k_clob
    b .cac_k_rec

.cac_x86_k:
    ldr x27, [x26, x86_enc.XI_MNEM]
    mov x0, x27
    adr x1, advise.m_add
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, advise.d_xm_xor
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, advise.d_xm_or
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, advise.m_and
    bl sys.streq
    cbz x0, .cac_k_clob
.cac_x_okm:
    ldr x1, [x26, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .cac_k_clob
    ldr x2, [x26, x86_enc.XI_LOCK]
    ldr x3, [x26, x86_enc.XI_REP]
    orr x2, x2, x3
    ldr x3, [x26, x86_enc.XI_OSZ]
    orr x2, x2, x3
    ldr x3, [x26, x86_enc.XI_ASZ]
    orr x2, x2, x3
    cbnz x2, .cac_k_clob
    add x6, x26, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .cac_k_clob
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.ne .cac_k_clob
    ldr x7, [x6, x86_enc.XO_RNUM] // r
    cmp x7, 4
    b.eq .cac_k_clob
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.eq .cac_k_rec
    cmp x1, x86_enc.XOP_MEM
    b.ne .cac_k_clob

.cac_k_rec:
    // Record associative op x27 on reg x7
    ldr x8, [sp, 96]
    ldr x9, [x8, x7, lsl 3]
    cbnz x9, .cac_k_same
    str x27, [x8, x7, lsl 3]
    ldr x10, [sp, 104]
    str x24, [x10, x7, lsl 3]
    b .cac_k_inc
.cac_k_same:
    str x7, [sp, 120]
    mov x0, x9
    mov x1, x27
    bl sys.streq
    ldr x7, [sp, 120]
    cbz x0, .cac_k_clob_r
.cac_k_inc:
    ldr x8, [sp, 88]
    ldr x9, [x8, x7, lsl 3]
    add x9, x9, 1
    str x9, [x8, x7, lsl 3]
    b .cac_knx
.cac_k_clob_r:
    mov x10, 1
    lsl x10, x10, x7
    ldr x11, [sp, 112]
    orr x11, x11, x10
    str x11, [sp, 112]
    b .cac_knx
.cac_k_clob:
    mov x2, advise.CF_SIZE
    madd x3, x24, x2, x21
    ldr x10, [x3, advise.CF_WREGS]
    ldr x11, [sp, 112]
    orr x11, x11, x10
    // Also mark x86 ops[0] reg dest for non-cmp/test/push ops (e.g. xor/sub/inc/dec)
    ldr x1, [x28, sapphire.ST_ARCH]
    cbnz x1, .cac_k_clob_a64
    ldr x1, [x26, x86_enc.XI_NOPS]
    cbz x1, .cac_k_clob_st
    add x6, x26, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .cac_k_clob_st
    ldr x1, [x6, x86_enc.XO_RCLS]
    cmp x1, x86_enc.XR_GP64
    b.eq .cac_k_clob_xchk
    cmp x1, x86_enc.XR_GP32
    b.eq .cac_k_clob_xchk
    cmp x1, x86_enc.XR_GP16
    b.eq .cac_k_clob_xchk
    cmp x1, x86_enc.XR_GP8
    b.ne .cac_k_clob_st
.cac_k_clob_xchk:
    str x11, [sp, 120]
    mov x0, x27
    adr x1, advise.m_cmp
    bl sys.streq
    cbnz x0, .cac_k_clob_xrst
    mov x0, x27
    adr x1, advise.xm_test
    bl sys.streq
    cbnz x0, .cac_k_clob_xrst
    mov x0, x27
    adr x1, advise.xm_push
    bl sys.streq
    cbnz x0, .cac_k_clob_xrst
    ldr x11, [sp, 120]
    add x6, x26, x86_enc.XI_OPS
    ldr x7, [x6, x86_enc.XO_RNUM]
    cmp x7, 16
    b.hs .cac_k_clob_st
    mov x10, 1
    lsl x10, x10, x7
    orr x11, x11, x10
    b .cac_k_clob_st
.cac_k_clob_xrst:
    ldr x11, [sp, 120]
    b .cac_k_clob_st
.cac_k_clob_a64:
    ldr x1, [x26, a64_enc.AI_NOPS]
    cbz x1, .cac_k_clob_st
    add x6, x26, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cac_k_clob_st
    ldr x1, [x6, a64_enc.AO_A]
    cmp x1, a64_enc.RCLS_X
    b.eq .cac_k_clob_achk
    cmp x1, a64_enc.RCLS_W
    b.ne .cac_k_clob_st
.cac_k_clob_achk:
    str x11, [sp, 120]
    mov x0, x27
    adr x1, advise.d_m_movk
    bl sys.streq
    ldr x11, [sp, 120]
    cbz x0, .cac_k_clob_st
    add x6, x26, a64_enc.AI_OPS
    ldr x7, [x6, a64_enc.AO_B]
    cmp x7, 31
    b.hs .cac_k_clob_st
    mov x10, 1
    lsl x10, x10, x7
    orr x11, x11, x10
.cac_k_clob_st:
    str x11, [sp, 112]
.cac_knx:
    add x24, x24, 1
    b .cac_klp

.cac_scan_r:
    ldr x1, [x28, sapphire.ST_ARCH]
    mov x24, 31
    mov x2, 16
    cmp x1, sapphire.ARCH_X86
    csel x24, x2, x24, eq       // max_r
    mov x25, 0                  // r = 0
.cac_rlp:
    cmp x25, x24
    b.ge .cac_nx
    ldr x6, [sp, 88]
    ldr x26, [x6, x25, lsl 3]   // count
    cmp x26, 2
    b.lt .cac_rnx
    ldr x7, [sp, 112]
    lsr x7, x7, x25
    tbnz x7, 0, .cac_rnx
    ldr x8, [sp, 104]
    ldr x0, [x8, x25, lsl 3]    // first_idx
    bl core.stmt_ptr
    mov x27, x0                 // fs
    ldr x0, [x27, sapphire.SN_FILE]
    ldr x1, [x27, sapphire.SN_LINE]
    adr x2, d_r_acc
    bl advise.is_suppressed_at
    cbnz x0, .cac_rnx

    bl advise.sb_begin
    str x0, [sp, 128]
    adr x0, d_s_ac_m1
    bl advise.sb_cstr
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.eq .cac_rxn
    mov w0, 'x'
    bl advise.sb_ch
    mov x0, x25
    bl advise.sb_u64
    b .cac_rm2
.cac_rxn:
    mov x0, x25
    bl advise.x64_reg64_name
    bl advise.sb_cstr
.cac_rm2:
    adr x0, d_s_ac_m2
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_u64
    adr x0, d_s_ac_m3
    bl advise.sb_cstr
    ldr x8, [sp, 96]
    ldr x0, [x8, x25, lsl 3]
    bl advise.sb_cstr
    adr x0, d_s_ac_m4
    bl advise.sb_cstr
    bl advise.sb_end

    adr x0, d_s_ac_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_acc
    ldr x2, [x27, sapphire.SN_FILE]
    ldr x3, [x27, sapphire.SN_LINE]
    ldr x4, [sp, 128 + 16]
    adr x5, d_s_ac_act
    adr x6, d_s_ac_can
    adr x7, d_s_ac_evs
    bl advise.push_finding
    add sp, sp, 16
    b .cac_nx                   // primary chain per loop
.cac_rnx:
    add x25, x25, 1
    b .cac_rlp

.cac_nx:
    add x22, x22, 1
    b .cac_lp
.cac_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 160
    ret
d_r_acc:    byte "accumulator-chain", 0
d_s_ac_m1:  byte "Register `", 0
d_s_ac_m2:  byte "` carries a ", 0
d_s_ac_m3:  byte "-step serial `", 0
d_s_ac_m4:  byte "` dependency chain in this loop. Splitting across independent accumulators can expose ILP if spare registers are available.", 0
d_s_ac_act: byte "serial associative accumulator chain per iteration", 0
d_s_ac_can: byte "accumulate into 2+ independent registers and combine after the loop", 0
d_s_ac_evs: byte "call-free backward loop carries 2+ associative updates on one register without resetting it", 0
d_s_ac_cs:  byte "intent question: microarchitectural ILP vs. register pressure and code size", 0

// check_vectorization(x0=AdviseCtx*) — Both architectures --intent
align 4
check_vectorization:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88]=has_mem, [sp, 96]=has_ptr_bump, [sp, 104]=has_cnt_dec, [sp, 112]=mem_bases

    mov x19, x0
    ldr x1, [x28, sapphire.ST_ADV_FLAGS]
    tst x1, sapphire.ADVF_INTENT
    b.eq .cvc_ret
    adr x0, d_r_vec
    bl advise.is_rule_hidden
    cbnz x0, .cvc_ret

    ldr x20, [x28, sapphire.ST_STMT_LEN]
    ldr x21, [x19, advise.AC_CFG]
    mov x22, 0
.cvc_lp:
    cmp x22, x20
    b.ge .cvc_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cvc_nx
    mov x2, advise.CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, advise.CF_META]
    tst x4, advise.CFM_COND
    b.eq .cvc_nx
    ldr x23, [x3, advise.CF_SUCC1]     // head
    cmp x23, 0
    b.lt .cvc_nx
    cmp x23, x22
    b.ge .cvc_nx

    mov x0, x19
    mov x1, x23
    mov x2, x22
    mov x3, 24
    mov x4, 0                   // straight-line body (no internal branches)
    bl is_simple_loop_region
    cbz x0, .cvc_nx

    str xzr, [sp, 88]
    str xzr, [sp, 96]
    str xzr, [sp, 104]
    str xzr, [sp, 112]

    // Pass 1 over loop body: collect memory base regs & detect mem ops
    mov x24, x23
.cvc_p1:
    cmp x24, x22
    b.ge .cvc_p2_init
    mov x0, x24
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cvc_p1n
    ldr x25, [x0, sapphire.SN_ARG1]
    cbz x25, .cvc_p1n
    ldr x1, [x28, sapphire.ST_ARCH]
    cbz x1, .cvc_p1x
    ldr x6, [x25, a64_enc.AI_NOPS]
    add x7, x25, a64_enc.AI_OPS
    mov x8, 0
.cvc_p1a_op:
    cmp x8, x6
    b.ge .cvc_p1n
    ldr x9, [x7, a64_enc.AO_KIND]
    cmp x9, a64_enc.AOP_MEM
    b.ne .cvc_p1a_nx
    mov x10, 1
    str x10, [sp, 88]
    ldr x11, [x7, a64_enc.AO_B]
    cmp x11, 31
    b.hs .cvc_p1a_nx
    lsl x10, x10, x11
    ldr x12, [sp, 112]
    orr x12, x12, x10
    str x12, [sp, 112]
    // Also post/pre-index mem ops bump base directly!
    ldr x11, [x7, a64_enc.AO_A]
    cbz x11, .cvc_p1a_nx
    mov x10, 1
    str x10, [sp, 96]
.cvc_p1a_nx:
    add x7, x7, a64_enc.AO_SIZE
    add x8, x8, 1
    b .cvc_p1a_op
.cvc_p1x:
    ldr x6, [x25, x86_enc.XI_NOPS]
    add x7, x25, x86_enc.XI_OPS
    mov x8, 0
.cvc_p1x_op:
    cmp x8, x6
    b.ge .cvc_p1n
    ldr x9, [x7, x86_enc.XO_KIND]
    cmp x9, x86_enc.XOP_MEM
    b.ne .cvc_p1x_nx
    mov x10, 1
    str x10, [sp, 88]
    ldr x11, [x7, x86_enc.XO_BASE_CLS]
    cbz x11, .cvc_p1x_nx
    ldr x11, [x7, x86_enc.XO_BASE_NUM]
    cmp x11, 16
    b.hs .cvc_p1x_nx
    lsl x10, x10, x11
    ldr x12, [sp, 112]
    orr x12, x12, x10
    str x12, [sp, 112]
.cvc_p1x_nx:
    add x7, x7, x86_enc.XO_SIZE
    add x8, x8, 1
    b .cvc_p1x_op
.cvc_p1n:
    add x24, x24, 1
    b .cvc_p1

    // Pass 2: detect pointer bump (add base, 1..16) and counter decrement (sub/subs/dec cnt, 1)
.cvc_p2_init:
    ldr x0, [sp, 88]
    cbz x0, .cvc_nx
    mov x24, x23
.cvc_p2:
    cmp x24, x22
    b.ge .cvc_chk
    mov x0, x24
    bl core.stmt_ptr
    mov x26, x0
    ldr x1, [x26, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .cvc_p2n
    ldr x25, [x26, sapphire.SN_ARG1]
    cbz x25, .cvc_p2n
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_X86
    b.eq .cvc_p2x
    // AArch64: add/sub/subs r, r, imm
    ldr x1, [x25, a64_enc.AI_NOPS]
    cmp x1, 3
    b.ne .cvc_p2n
    add x6, x25, a64_enc.AI_OPS
    ldr x1, [x6, a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cvc_p2n
    ldr x1, [x6, a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_REG
    b.ne .cvc_p2n
    ldr x1, [x6, 2 * a64_enc.AO_SIZE + a64_enc.AO_KIND]
    cmp x1, a64_enc.AOP_IMM
    b.ne .cvc_p2n
    ldr x27, [x6, a64_enc.AO_B]
    ldr x2, [x6, a64_enc.AO_SIZE + a64_enc.AO_B]
    cmp x27, x2
    b.ne .cvc_p2n
    cmp x27, 31
    b.hs .cvc_p2n
    mov x0, x26
    ldr x1, [x6, 2 * a64_enc.AO_SIZE + a64_enc.AO_E]
    bl advise.eval_pure_u32
    cbz x1, .cvc_p2n
    str x0, [sp, 120]
    mov x10, 1
    lsl x10, x10, x27
    ldr x11, [sp, 112]
    tst x10, x11
    b.eq .cvc_p2a_cnt
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    cbz x0, .cvc_p2n
    ldr x2, [sp, 120]
    cmp x2, 1
    b.lo .cvc_p2n
    cmp x2, 16
    b.hi .cvc_p2n
    mov x10, 1
    str x10, [sp, 96]
    b .cvc_p2n
.cvc_p2a_cnt:
    ldr x2, [sp, 120]
    cmp x2, 1
    b.ne .cvc_p2n
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    cbnz x0, .cvc_set_cnt
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, advise.m_subs
    bl sys.streq
    cbz x0, .cvc_p2n
.cvc_set_cnt:
    mov x10, 1
    str x10, [sp, 104]
    b .cvc_p2n
.cvc_p2x:
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.d_xm_dec
    bl sys.streq
    cbz x0, .cvc_p2x_2op
    ldr x1, [x25, x86_enc.XI_NOPS]
    cmp x1, 1
    b.ne .cvc_p2n
    add x6, x25, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .cvc_p2n
    ldr x27, [x6, x86_enc.XO_RNUM]
    cmp x27, 16
    b.hs .cvc_p2n
    mov x10, 1
    lsl x10, x10, x27
    ldr x11, [sp, 112]
    tst x10, x11
    b.ne .cvc_p2n
    b .cvc_set_cnt
.cvc_p2x_2op:
    ldr x1, [x25, x86_enc.XI_NOPS]
    cmp x1, 2
    b.ne .cvc_p2n
    add x6, x25, x86_enc.XI_OPS
    ldr x1, [x6, x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_REG
    b.ne .cvc_p2n
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_KIND]
    cmp x1, x86_enc.XOP_IMM
    b.ne .cvc_p2n
    ldr x27, [x6, x86_enc.XO_RNUM]
    mov x0, x26
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_u32
    cbz x1, .cvc_p2n
    str x0, [sp, 120]
    mov x10, 1
    lsl x10, x10, x27
    ldr x11, [sp, 112]
    tst x10, x11
    b.eq .cvc_p2x_cnt
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.m_add
    bl sys.streq
    cbz x0, .cvc_p2n
    ldr x2, [sp, 120]
    cmp x2, 1
    b.lo .cvc_p2n
    cmp x2, 16
    b.hi .cvc_p2n
    mov x10, 1
    str x10, [sp, 96]
    b .cvc_p2n
.cvc_p2x_cnt:
    ldr x2, [sp, 120]
    cmp x2, 1
    b.ne .cvc_p2n
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, advise.m_sub
    bl sys.streq
    cbnz x0, .cvc_set_cnt
.cvc_p2n:
    add x24, x24, 1
    b .cvc_p2

.cvc_chk:
    ldr x0, [sp, 96]
    cbz x0, .cvc_nx
    ldr x0, [sp, 104]
    cbz x0, .cvc_nx
    mov x0, x23
    bl advise_rules.next_insn_idx
    cmp x0, 0
    b.lt .cvc_nx
    bl core.stmt_ptr
    mov x27, x0                 // hs
    ldr x0, [x27, sapphire.SN_FILE]
    ldr x1, [x27, sapphire.SN_LINE]
    adr x2, d_r_vec
    bl advise.is_suppressed_at
    cbnz x0, .cvc_nx

    adr x0, d_s_vc_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_vec
    ldr x2, [x27, sapphire.SN_FILE]
    ldr x3, [x27, sapphire.SN_LINE]
    adr x4, d_s_vc_msg
    adr x5, d_s_vc_act
    adr x6, d_s_vc_can
    adr x7, d_s_vc_evs
    bl advise.push_finding
    add sp, sp, 16

.cvc_nx:
    add x22, x22, 1
    b .cvc_lp
.cvc_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
d_r_vec:    byte "vectorization", 0
d_s_vc_msg: byte "Straight-line unit-stride scalar memory loop may benefit from SIMD vectorization (NEON/SSE/AVX) if inputs do not alias and trip counts are large.", 0
d_s_vc_act: byte "scalar unit-stride memory loop", 0
d_s_vc_can: byte "vectorized SIMD loop + scalar tail (requires non-aliasing buffers and sufficient trip count)", 0
d_s_vc_evs: byte "call-free straight-line bottom-tested loop with unit-stride pointer increment and countdown", 0
d_s_vc_cs:  byte "intent question: SIMD throughput vs. tail-loop overhead and aliasing contract", 0

// cmp_cstr_lex(x0=a, x1=b) -> x0 <0 / 0 / >0
