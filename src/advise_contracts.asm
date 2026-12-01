// Kyogre Advisor — Machine-Checkable Routine Contract Verifier

// ============================================================================
// Machine-Checkable Contract Verifier (1:1 with src/advise.c)
// ============================================================================

align 4
// find_contract_for_sym(x0=mod_idx, x1=sym_name) -> x0=ContractDecl* or 0
find_contract_for_sym:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // mod_idx
    mov x20, x1                 // sym_name
    ldr x21, [x28, kyogre.ST_CONTRACTS]
    ldr x22, [x28, kyogre.ST_CONTRACT_LEN]
    cbz x21, .fcf_no
    mov x23, 0
.fcf_lp:
    cmp x23, x22
    b.ge .fcf_no
    mov x3, kyogre.CT_SIZE
    madd x24, x23, x3, x21
    ldr x4, [x24, kyogre.CT_MOD]
    cmp x4, x19
    b.ne .fcf_nx
    ldr x0, [x24, kyogre.CT_NAME]
    mov x1, x20
    bl sys.streq
    cbnz x0, .fcf_yes
.fcf_nx:
    add x23, x23, 1
    b .fcf_lp
.fcf_yes:
    mov x0, x24
    b .fcf_ret
.fcf_no:
    mov x0, 0
.fcf_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
// find_call_contract_at(x0=file, x1=line, x2=mod_idx) -> x0=ContractDecl* or 0
// Parses `// advise:contract [mod.]name` on (file, line) and resolves to ContractDecl*.
find_call_contract_at:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    sub sp, sp, 256             // [sp+0..127]=mod/name buf1, [sp+128..255]=name buf2

    mov x19, x0                 // file
    mov x20, x1                 // line
    mov x21, x2                 // default mod_idx
    cbz x19, .fcc_no
    ldr x22, [x28, kyogre.ST_ADV_IGNORES]
    ldr x23, [x28, kyogre.ST_ADV_IGNORE_LEN]
    cbz x22, .fcc_no
    mov x24, 0
.fcc_lp:
    cmp x24, x23
    b.ge .fcc_no
    mov x3, kyogre.AI_IGN_SIZE
    madd x25, x24, x3, x22
    ldr x5, [x25, kyogre.AI_IGN_LINE]
    cmp x5, x20
    b.ne .fcc_nx
    ldr x0, [x25, kyogre.AI_IGN_FILE]
    mov x1, x19
    bl sys.streq
    cbz x0, .fcc_nx

    // Check if text starts with optional ws + "advise:contract" + ws
    ldr x26, [x25, kyogre.AI_IGN_TEXT]
.fcc_ws1:
    ldrb w1, [x26]
    cmp w1, ' '
    b.eq .fcc_ws1_n
    cmp w1, 9
    b.ne .fcc_chk_kw
.fcc_ws1_n:
    add x26, x26, 1
    b .fcc_ws1
.fcc_chk_kw:
    adr x27, .s_adv_ct_kw
    mov x9, 0
.fcc_kw_lp:
    cmp x9, 15
    b.ge .fcc_kw_ok
    ldrb w1, [x26, x9]
    ldrb w2, [x27, x9]
    cmp w1, w2
    b.ne .fcc_nx
    add x9, x9, 1
    b .fcc_kw_lp
.fcc_kw_ok:
    add x26, x26, 15
    ldrb w1, [x26]
    cmp w1, ' '
    b.eq .fcc_ws2
    cmp w1, 9
    b.ne .fcc_nx
.fcc_ws2:
    ldrb w1, [x26]
    cmp w1, ' '
    b.eq .fcc_ws2_n
    cmp w1, 9
    b.ne .fcc_parse_id
.fcc_ws2_n:
    add x26, x26, 1
    b .fcc_ws2
.fcc_parse_id:
    // Copy first identifier into [sp+0..126]
    mov x9, 0
.fcc_id1:
    cmp x9, 126
    b.ge .fcc_nx
    ldrb w1, [x26]
    cmp w1, '_'
    b.eq .fcc_id1_c
    cmp w1, '0'
    b.lt .fcc_id1_end
    cmp w1, '9'
    b.le .fcc_id1_c
    cmp w1, 'A'
    b.lt .fcc_id1_end
    cmp w1, 'Z'
    b.le .fcc_id1_c
    cmp w1, 'a'
    b.lt .fcc_id1_end
    cmp w1, 'z'
    b.gt .fcc_id1_end
.fcc_id1_c:
    strb w1, [sp, x9]
    add x9, x9, 1
    add x26, x26, 1
    b .fcc_id1
.fcc_id1_end:
    cbz x9, .fcc_nx
    strb wzr, [sp, x9]

    // Check for '.' -> mod.sym
    ldrb w1, [x26]
    cmp w1, '.'
    b.ne .fcc_unqual
    add x26, x26, 1
    mov x9, 0
    add x10, sp, 128
.fcc_id2:
    cmp x9, 126
    b.ge .fcc_nx
    ldrb w1, [x26]
    cmp w1, '_'
    b.eq .fcc_id2_c
    cmp w1, '0'
    b.lt .fcc_id2_end
    cmp w1, '9'
    b.le .fcc_id2_c
    cmp w1, 'A'
    b.lt .fcc_id2_end
    cmp w1, 'Z'
    b.le .fcc_id2_c
    cmp w1, 'a'
    b.lt .fcc_id2_end
    cmp w1, 'z'
    b.gt .fcc_id2_end
.fcc_id2_c:
    strb w1, [x10, x9]
    add x9, x9, 1
    add x26, x26, 1
    b .fcc_id2
.fcc_id2_end:
    cbz x9, .fcc_nx
    strb wzr, [x10, x9]
    ldr x1, [x28, kyogre.ST_CUR_MOD]
    str x1, [sp, -16]!
    str x21, [x28, kyogre.ST_CUR_MOD]
    add x0, sp, 16
    bl core.find_mod_by_name
    ldr x1, [sp], 16
    str x1, [x28, kyogre.ST_CUR_MOD]
    cmp x0, 0
    b.lt .fcc_nx
    add x1, sp, 128
    bl find_contract_for_sym
    cbnz x0, .fcc_ret
    b .fcc_nx

.fcc_unqual:
    mov x0, x21
    mov x1, sp
    bl find_contract_for_sym
    cbnz x0, .fcc_ret

.fcc_nx:
    add x24, x24, 1
    b .fcc_lp
.fcc_no:
    mov x0, 0
.fcc_ret:
    add sp, sp, 256
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.s_adv_ct_kw: byte "advise:contract", 0
align 4

// cstate_invalidate_slot(x0=ContractState*, x1=frame_off)
cstate_invalidate_slot:
    ldr x2, [x0, advise.CS_NSLOTS]
    add x3, x0, advise.CS_SLOTS
    mov x4, 0
.cis_lp:
    cmp x4, x2
    b.ge .cis_ret
    lsl x5, x4, 4
    ldr x6, [x3, x5]
    cmp x6, x1
    b.ne .cis_nx
    sub x2, x2, 1
    str x2, [x0, advise.CS_NSLOTS]
    lsl x7, x2, 4
    add x8, x3, x7
    ldp x9, x10, [x8]
    add x8, x3, x5
    stp x9, x10, [x8]
    ret
.cis_nx:
    add x4, x4, 1
    b .cis_lp
.cis_ret:
    ret

// cstate_save_slot(x0=ContractState*, x1=frame_off, x2=reg_num)
cstate_save_slot:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl cstate_invalidate_slot
    cmp x21, 0
    b.lt .css_ret
    cmp x21, 100
    b.ge .css_vec
    cmp x21, 32
    b.ge .css_ret
    ldr x3, [x19, advise.CS_MREGS]
    mov x4, 1
    lsl x4, x4, x21
    tst x3, x4
    b.ne .css_ret
    b .css_ins
.css_vec:
    sub x5, x21, 100
    cmp x5, 32
    b.ge .css_ret
    ldr x3, [x19, advise.CS_MVECS]
    mov x4, 1
    lsl x4, x4, x5
    tst x3, x4
    b.ne .css_ret
.css_ins:
    ldr x6, [x19, advise.CS_NSLOTS]
    cmp x6, 32
    b.ge .css_ret
    add x7, x19, advise.CS_SLOTS
    add x7, x7, x6, lsl 4
    stp x20, x21, [x7]
    add x6, x6, 1
    str x6, [x19, advise.CS_NSLOTS]
.css_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// cstate_try_restore(x0=ContractState*, x1=frame_off, x2=reg_num) -> x0=1/0
cstate_try_restore:
    ldr x3, [x0, advise.CS_NSLOTS]
    add x4, x0, advise.CS_SLOTS
    mov x5, 0
.ctr_lp:
    cmp x5, x3
    b.ge .ctr_no
    add x6, x4, x5, lsl 4
    ldp x7, x8, [x6]
    cmp x7, x1
    b.ne .ctr_nx
    cmp x8, x2
    b.ne .ctr_nx
    cmp x2, 100
    b.ge .ctr_vec
    ldr x9, [x0, advise.CS_MREGS]
    mov x10, 1
    lsl x10, x10, x2
    bic x9, x9, x10
    str x9, [x0, advise.CS_MREGS]
    ldr x9, [x0, advise.CS_VAL_GP]
    orr x9, x9, x10
    str x9, [x0, advise.CS_VAL_GP]
    ldr x9, [x0, advise.CS_PRES_GP]
    orr x9, x9, x10
    str x9, [x0, advise.CS_PRES_GP]
    ldr x9, [x0, advise.CS_UNSP_GP]
    bic x9, x9, x10
    str x9, [x0, advise.CS_UNSP_GP]
    mov x0, 1
    ret
.ctr_vec:
    sub x11, x2, 100
    ldr x9, [x0, advise.CS_MVECS]
    mov x10, 1
    lsl x10, x10, x11
    bic x9, x9, x10
    str x9, [x0, advise.CS_MVECS]
    ldr x9, [x0, advise.CS_VAL_VEC]
    orr x9, x9, x10
    str x9, [x0, advise.CS_VAL_VEC]
    ldr x9, [x0, advise.CS_PRES_VEC]
    orr x9, x9, x10
    str x9, [x0, advise.CS_PRES_VEC]
    ldr x9, [x0, advise.CS_UNSP_VEC]
    bic x9, x9, x10
    str x9, [x0, advise.CS_UNSP_VEC]
    mov x0, 1
    ret
.ctr_nx:
    add x5, x5, 1
    b .ctr_lp
.ctr_no:
    mov x0, 0
    ret

// cstate_copy(x0=dst, x1=src) — copies CS_SIZE (560) bytes
cstate_copy:
    mov x2, advise.CS_SIZE
.csc_lp:
    cbz x2, .csc_ret
    ldp x3, x4, [x1], 16
    stp x3, x4, [x0], 16
    sub x2, x2, 16
    b .csc_lp
.csc_ret:
    ret

// cstate_define(x0=state, x1=gp_write_mask, x2=vec_write_mask)
cstate_define:
    ldr x3, [x0, advise.CS_VAL_GP]
    orr x3, x3, x1
    str x3, [x0, advise.CS_VAL_GP]
    ldr x3, [x0, advise.CS_PRES_GP]
    bic x3, x3, x1
    str x3, [x0, advise.CS_PRES_GP]
    ldr x3, [x0, advise.CS_UNSP_GP]
    bic x3, x3, x1
    str x3, [x0, advise.CS_UNSP_GP]
    ldr x3, [x0, advise.CS_VAL_VEC]
    orr x3, x3, x2
    str x3, [x0, advise.CS_VAL_VEC]
    ldr x3, [x0, advise.CS_PRES_VEC]
    bic x3, x3, x2
    str x3, [x0, advise.CS_PRES_VEC]
    ldr x3, [x0, advise.CS_UNSP_VEC]
    bic x3, x3, x2
    str x3, [x0, advise.CS_UNSP_VEC]
    ret

// cstate_clobber(x0=state, x1=gp_mask, x2=vec_mask)
cstate_clobber:
    ldr x3, [x0, advise.CS_VAL_GP]
    bic x3, x3, x1
    str x3, [x0, advise.CS_VAL_GP]
    ldr x3, [x0, advise.CS_PRES_GP]
    bic x3, x3, x1
    str x3, [x0, advise.CS_PRES_GP]
    ldr x3, [x0, advise.CS_UNSP_GP]
    orr x3, x3, x1
    str x3, [x0, advise.CS_UNSP_GP]
    ldr x3, [x0, advise.CS_VAL_VEC]
    bic x3, x3, x2
    str x3, [x0, advise.CS_VAL_VEC]
    ldr x3, [x0, advise.CS_PRES_VEC]
    bic x3, x3, x2
    str x3, [x0, advise.CS_PRES_VEC]
    ldr x3, [x0, advise.CS_UNSP_VEC]
    orr x3, x3, x2
    str x3, [x0, advise.CS_UNSP_VEC]
    ret

// check_unsp_a64_reads(x0=state, x1=Insn*) -> x0=mask of unspecified registers meaningfully read
check_unsp_a64_reads:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x21, [x20, a64_enc.AI_NOPS]
    mov x22, 1                  // destination operand 0 is not read for ordinary forms
    mov x0, 0
.cur_lp:
    cmp x22, x21
    b.ge .cur_done
    mov x1, a64_enc.AO_SIZE
    madd x2, x22, x1, x20
    add x2, x2, a64_enc.AI_OPS
    ldr x3, [x2, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_REG
    b.ne .cur_nx
    ldr x3, [x2, a64_enc.AO_A]
    cmp x3, a64_enc.RCLS_X
    b.eq .cur_reg
    cmp x3, a64_enc.RCLS_W
    b.ne .cur_nx
.cur_reg:
    ldr x3, [x2, a64_enc.AO_B]
    cmp x3, 31
    b.ge .cur_nx
    mov x4, 1
    lsl x4, x4, x3
    ldr x5, [x19, advise.CS_UNSP_GP]
    tst x5, x4
    b.eq .cur_nx
    orr x0, x0, x4
.cur_nx:
    add x22, x22, 1
    b .cur_lp
.cur_done:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// check_unsp_x86_reads(x0=state, x1=Insn*) -> x0=unspecified GPRs read
check_unsp_x86_reads:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x21, [x20, x86_enc.XI_NOPS]
    // xor r32/r64, same_r32/r64 is a zero-idiom (does not read prior register value)
    cmp x21, 2
    b.ne .cux_start
    ldr x0, [x20, x86_enc.XI_MNEM]
    adr x1, advise.d_xm_xor
    bl sys.streq
    cbz x0, .cux_start
    add x2, x20, x86_enc.XI_OPS
    add x3, x2, x86_enc.XO_SIZE
    ldr x4, [x2, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .cux_start
    ldr x4, [x3, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .cux_start
    ldr x4, [x2, x86_enc.XO_RCLS]
    ldr x5, [x3, x86_enc.XO_RCLS]
    cmp x4, x5
    b.ne .cux_start
    ldr x5, [x2, x86_enc.XO_RNUM]
    ldr x6, [x3, x86_enc.XO_RNUM]
    cmp x5, x6
    b.ne .cux_start
    cmp x4, x86_enc.XR_GP32
    b.eq .cux_zero_ret
    cmp x4, x86_enc.XR_GP64
    b.ne .cux_start
.cux_zero_ret:
    mov x0, 0
    b .cux_done
.cux_start:
    mov x22, 1
    mov x0, 0
.cux_lp:
    cmp x22, x21
    b.ge .cux_done
    mov x1, x86_enc.XO_SIZE
    madd x2, x22, x1, x20
    add x2, x2, x86_enc.XI_OPS
    ldr x3, [x2, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_REG
    b.ne .cux_mem
    ldr x3, [x2, x86_enc.XO_RCLS]
    ldr x4, [x2, x86_enc.XO_RNUM]
    mov x5, x0
    mov x0, x3
    mov x1, x4
    bl advise.x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, advise.CS_UNSP_GP]
    tst x5, x4
    b.eq .cux_nx
    orr x0, x0, x4
    b .cux_nx
.cux_mem:
    cmp x3, x86_enc.XOP_MEM
    b.ne .cux_nx
    ldr x3, [x2, x86_enc.XO_BASE_CLS]
    ldr x4, [x2, x86_enc.XO_BASE_NUM]
    mov x5, x0
    mov x0, x3
    mov x1, x4
    bl advise.x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, advise.CS_UNSP_GP]
    tst x5, x4
    b.eq .cux_idx
    orr x0, x0, x4
.cux_idx:
    ldr x3, [x2, x86_enc.XO_IDX_CLS]
    ldr x4, [x2, x86_enc.XO_IDX_NUM]
    cbz x3, .cux_nx
    mov x5, x0
    mov x0, x3
    mov x1, x4
    bl advise.x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, advise.CS_UNSP_GP]
    tst x5, x4
    b.eq .cux_nx
    orr x0, x0, x4
.cux_nx:
    add x22, x22, 1
    b .cux_lp
.cux_done:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// apply_callee_state(x0=state, x1=contract) -> x0=missing input GP, x1=missing input vectors
apply_callee_state:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x2, [x20, kyogre.CT_IN_MASK]
    ldr x3, [x19, advise.CS_VAL_GP]
    bic x21, x2, x3
    ldr x2, [x20, kyogre.CT_IN_VEC]
    ldr x3, [x19, advise.CS_VAL_VEC]
    bic x4, x2, x3
    str x4, [sp, -16]!
    ldr x1, [x20, kyogre.CT_CLOB_MASK]
    ldr x2, [x20, kyogre.CT_OUT_MASK]
    bic x1, x1, x2
    ldr x2, [x20, kyogre.CT_CLOB_VEC]
    ldr x3, [x20, kyogre.CT_OUT_VEC]
    bic x2, x2, x3
    mov x0, x19
    bl cstate_clobber
    ldr x1, [x20, kyogre.CT_OUT_MASK]
    ldr x2, [x20, kyogre.CT_OUT_VEC]
    mov x0, x19
    bl cstate_define
    ldr x1, [sp], 16
    mov x0, x21
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
align 4

// cstate_merge(x0=dst, x1=src) -> x0=changed(1/0), x1=stack_conflict(1/0)
cstate_merge:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // dst
    mov x20, x1                 // src
    ldr x2, [x19, advise.CS_VISITED]
    cbnz x2, .csm_have
    bl cstate_copy
    mov x2, 1
    str x2, [x19, advise.CS_VISITED]
    mov x0, 1
    mov x1, 0
    b .csm_ret
.csm_have:
    ldr x2, [x19, advise.CS_SDEPTH]
    ldr x3, [x20, advise.CS_SDEPTH]
    cmp x2, x3
    b.eq .csm_union
    mov x0, 0
    mov x1, 1
    b .csm_ret
.csm_union:
    mov x21, 0                  // changed
    ldr x2, [x19, advise.CS_MREGS]
    ldr x3, [x20, advise.CS_MREGS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_u2
    str x4, [x19, advise.CS_MREGS]
    mov x21, 1
.csm_u2:
    ldr x2, [x19, advise.CS_MVECS]
    ldr x3, [x20, advise.CS_MVECS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_u3
    str x4, [x19, advise.CS_MVECS]
    mov x21, 1
.csm_u3:
    ldr x2, [x19, advise.CS_MFLAGS]
    ldr x3, [x20, advise.CS_MFLAGS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_isect
    str x4, [x19, advise.CS_MFLAGS]
    mov x21, 1
.csm_isect:
    // Merge value provenance: defined/preserved must hold on every path;
    // unspecified propagates if any path clobbers the value.
    mov x10, 0
.csm_val_lp:
    cmp x10, 4
    b.ge .csm_unsp
    mov x11, advise.CS_VAL_GP
    add x11, x11, x10, lsl 3
    cmp x10, 2
    b.lt .csm_val_off
    mov x11, advise.CS_VAL_VEC
    sub x12, x10, 2
    add x11, x11, x12, lsl 3
.csm_val_off:
    ldr x2, [x19, x11]
    ldr x3, [x20, x11]
    and x4, x2, x3
    cmp x4, x2
    b.eq .csm_val_nx
    str x4, [x19, x11]
    mov x21, 1
.csm_val_nx:
    add x10, x10, 1
    b .csm_val_lp
.csm_unsp:
    ldr x2, [x19, advise.CS_UNSP_GP]
    ldr x3, [x20, advise.CS_UNSP_GP]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_uv
    str x4, [x19, advise.CS_UNSP_GP]
    mov x21, 1
.csm_uv:
    ldr x2, [x19, advise.CS_UNSP_VEC]
    ldr x3, [x20, advise.CS_UNSP_VEC]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_slots
    str x4, [x19, advise.CS_UNSP_VEC]
    mov x21, 1
.csm_slots:
    // Intersect dst->slots with src->slots
    ldr x22, [x19, advise.CS_NSLOTS]   // old_ns
    ldr x5, [x20, advise.CS_NSLOTS]    // src_ns
    add x6, x19, advise.CS_SLOTS
    add x7, x20, advise.CS_SLOTS
    mov x8, 0                   // out = 0
    mov x9, 0                   // i = 0
.csm_ilp:
    cmp x9, x22
    b.ge .csm_idn
    add x10, x6, x9, lsl 4
    ldp x11, x12, [x10]
    mov x13, 0                  // j = 0
.csm_jlp:
    cmp x13, x5
    b.ge .csm_inx
    add x14, x7, x13, lsl 4
    ldp x15, x4, [x14]
    cmp x11, x15
    b.ne .csm_jnx
    cmp x12, x4
    b.ne .csm_jnx
    // keep
    add x14, x6, x8, lsl 4
    stp x11, x12, [x14]
    add x8, x8, 1
    b .csm_inx
.csm_jnx:
    add x13, x13, 1
    b .csm_jlp
.csm_inx:
    add x9, x9, 1
    b .csm_ilp
.csm_idn:
    str x8, [x19, advise.CS_NSLOTS]
    cmp x8, x22
    b.eq .csm_done
    mov x21, 1
.csm_done:
    mov x0, x21
    mov x1, 0
.csm_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// print_contract_line(x0=ctx, x1=status_str, x2=mod_name, x3=sym_name, x4=file, x5=line, x6=detail)
print_contract_line:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    ldr x9, [x28, kyogre.ST_ADV_FLAGS]
    tst x9, kyogre.ADVF_CONTRACTS
    b.eq .pcl_ret
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    mov x23, x5
    mov x24, x6
    ldr x9, [x0, advise.AC_CT_HDR]
    cbnz x9, .pcl_body
    mov x9, 1
    str x9, [x0, advise.AC_CT_HDR]
    adr x0, d_s_ct_hdr
    bl sys.out_cstr
.pcl_body:
    mov x0, x19
    bl sys.out_cstr
    mov x0, x20
    bl sys.out_cstr
    mov w0, '.'
    bl sys.out_push_byte
    mov x0, x21
    bl sys.out_cstr
    adr x0, d_s_lp
    bl sys.out_cstr
    mov x0, x22
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    mov x0, x23
    bl sys.out_dec
    adr x0, d_s_rp_em
    bl sys.out_cstr
    mov x0, x24
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte
.pcl_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
d_s_ct_hdr:  byte "# Kyogre Contract Verification\n", 0
s_st_prov: byte "[PROVEN  ] ", 0
s_st_viol: byte "[VIOLATED] ", 0
s_st_unpr: byte "[UNPROVEN] ", 0
d_s_lp:      byte " (", 0
d_s_rp_em:   byte ") ", 0xe2, 0x80, 0x94, " ", 0

// ---- check_contracts(x0=AdviseCtx*) ----
// Local frame variables for a single contract verification:
//   [sp+96]  = ci (contract index)
//   [sp+104] = cd (ContractDecl*)
//   [sp+112] = sym_idx
//   [sp+120] = entry_idx
//   [sp+128] = states array
//   [sp+136] = wl array
//   [sp+144] = wl_head
//   [sp+152] = wl_tail
//   [sp+160] = wl_cap
//   [sp+168] = actual_regs
//   [sp+176] = actual_vecs
//   [sp+184] = actual_flags
//   [sp+192] = peak_stack
//   [sp+200] = saw_ret
//   [sp+208] = net_mismatch
//   [sp+216] = actual_net
//   [sp+224] = any_unproven
//   [sp+232] = unproven_reason (cstr)
//   [sp+240] = ret_in_noreturn
//   [sp+248] = steps
//   [sp+256] = falls_through
//   [sp+264] = branch_target_idx
//   [sp+272] = expected_net
//   [sp+280] = cur_stmt_idx
//   [sp+288] = unproven_stmt
//   [sp+296..903] = cur ContractState (608B)
align 4
check_contracts:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    sub sp, sp, 912             // frame locals [sp+0 .. sp+911]

    mov x19, x0                 // ctx
    ldr x20, [x28, kyogre.ST_CONTRACT_LEN]
    cbz x20, .cc_done
    ldr x21, [x28, kyogre.ST_CONTRACTS]
    ldr x22, [x28, kyogre.ST_STMT_LEN]
    ldr x23, [x28, kyogre.ST_ARCH]
    ldr x24, [x19, advise.AC_SYM2STMT]

    // Pre-allocate reusable states[stmt_len+1] and wl[stmt_len*4+16]
    add x0, x22, 1
    mov x1, advise.CS_SIZE
    mul x0, x0, x1
    bl sys.alloc
    str x0, [sp, 128]           // states
    lsl x0, x22, 2
    add x0, x0, 16
    str x0, [sp, 160]           // wl_cap
    lsl x0, x0, 3
    bl sys.alloc
    str x0, [sp, 136]           // wl

    str xzr, [sp, 96]           // ci = 0
.cc_outer:
    ldr x1, [sp, 96]
    cmp x1, x20
    b.ge .cc_done
    mov x2, kyogre.CT_SIZE
    madd x25, x1, x2, x21       // cd
    str x25, [sp, 104]

    // Abstract callback signature contracts have no body to verify
    ldr x2, [x25, kyogre.CT_FLAGS]
    tst x2, kyogre.CT_FLG_CALLBACK
    b.ne .cc_next

    // Look up ordinary symbol (following canonical aliases)
    ldr x0, [x25, kyogre.CT_MOD]
    ldr x1, [x25, kyogre.CT_NAME]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .cc_not_placed
    bl core.resolve_alias_sym
    str x0, [sp, 112]
    cmp x0, 0
    b.lt .cc_not_placed
    bl core.sym_ptr
    ldr x2, [x0, kyogre.SM_KIND]
    cbnz x2, .cc_not_placed     // SYM_LABEL == 0
    ldr x2, [x0, kyogre.SM_ADDR_DEF]
    cbnz x2, .cc_is_placed
    // Under --gc, silently skip pruned imported library contracts
    ldr x3, [x28, kyogre.ST_GC_ENABLED]
    cbz x3, .cc_chk_unem
    ldr x3, [x0, kyogre.SM_MOD]
    cbnz x3, .cc_next
.cc_chk_unem:
    // If inside an unemitted region, skip silently
    ldr x3, [x0, kyogre.SM_REG_IDX]
    cmp x3, 0
    b.lt .cc_not_placed
    mov x0, x3
    bl core.reg_ptr
    ldr x4, [x0, kyogre.RG_EMITTED]
    cbz x4, .cc_next
.cc_not_placed:
    bl advise.sb_begin
    mov x26, x0
    adr x0, d_s_ct_unpl1
    bl advise.sb_cstr
    ldr x0, [x25, kyogre.CT_NAME]
    bl advise.sb_cstr
    adr x0, d_s_ct_unpl2
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_end
    mov x27, x0
    ldr x0, [x25, kyogre.CT_MOD]
    bl core.mod_ptr
    ldr x2, [x0, kyogre.MOD_NAME]
    mov x0, x19
    adr x1, s_st_unpr
    ldr x3, [x25, kyogre.CT_NAME]
    ldr x4, [x25, kyogre.CT_FILE]
    ldr x5, [x25, kyogre.CT_LINE]
    mov x6, x27
    bl print_contract_line
    b .cc_next

.cc_is_placed:
    ldr x0, [sp, 112]
    ldr x26, [x24, x0, lsl 3]   // entry_idx
    cmp x26, 0
    b.lt .cc_next
    str x26, [sp, 120]

    // Zero states[0..stmt_len]
    ldr x0, [sp, 128]
    add x1, x22, 1
    mov x2, advise.CS_SIZE
    mul x1, x1, x2
.cc_z_lp:
    cbz x1, .cc_z_dn
    stp xzr, xzr, [x0], 16
    sub x1, x1, 16
    b .cc_z_lp
.cc_z_dn:
    // Mark states[entry_idx].visited = 1; push entry_idx on wl
    ldr x0, [sp, 128]
    mov x1, advise.CS_SIZE
    madd x0, x26, x1, x0
    mov x2, 1
    str x2, [x0, advise.CS_VISITED]
    ldr x3, [x25, kyogre.CT_IN_MASK]
    str x3, [x0, advise.CS_VAL_GP]
    str x3, [x0, advise.CS_PRES_GP]
    ldr x3, [x25, kyogre.CT_IN_VEC]
    str x3, [x0, advise.CS_VAL_VEC]
    str x3, [x0, advise.CS_PRES_VEC]
    ldr x0, [sp, 136]
    str x26, [x0]
    str xzr, [sp, 144]          // wl_head = 0
    mov x2, 1
    str x2, [sp, 152]           // wl_tail = 1
    str xzr, [sp, 168]          // actual_regs
    str xzr, [sp, 176]          // actual_vecs
    str xzr, [sp, 184]          // actual_flags
    str xzr, [sp, 192]          // peak_stack
    str xzr, [sp, 200]          // saw_ret
    str xzr, [sp, 208]          // net_mismatch
    str xzr, [sp, 216]          // actual_net
    str xzr, [sp, 224]          // any_unproven
    adr x2, d_s_empty
    str x2, [sp, 232]           // unproven_reason
    str xzr, [sp, 240]          // ret_in_noreturn
    str xzr, [sp, 248]          // steps
    str xzr, [sp, 904]          // value-read violation
    str x26, [sp, 288]          // unproven_stmt = entry_idx
    // expected_net
    ldr x3, [x25, kyogre.CT_FLAGS]
    tst x3, kyogre.CT_FLG_HAS_SNET
    ldr x4, [x25, kyogre.CT_STACK_NET]
    csel x4, x4, xzr, ne
    str x4, [sp, 272]

    // ---- Worklist Loop ----
.cc_wl:
    ldr x1, [sp, 144]           // wl_head
    ldr x2, [sp, 152]           // wl_tail
    cmp x1, x2
    b.eq .cc_wl_done
    ldr x3, [sp, 248]           // steps
    cmp x3, 8192
    b.ge .cc_wl_done
    add x3, x3, 1
    str x3, [sp, 248]

    ldr x4, [sp, 136]
    ldr x26, [x4, x1, lsl 3]    // idx
    str x26, [sp, 280]
    add x1, x1, 1
    ldr x5, [sp, 160]
    cmp x1, x5
    csel x1, xzr, x1, eq
    str x1, [sp, 144]

    // cur = states[idx]
    add x0, sp, 296
    ldr x1, [sp, 128]
    mov x2, advise.CS_SIZE
    madd x1, x26, x2, x1
    bl cstate_copy
    ldr x1, [sp, 296 + advise.CS_MREGS]
    ldr x2, [sp, 296 + advise.CS_MVECS]
    stp x1, x2, [sp]

    // Update peak_stack
    ldr x1, [sp, 296 + advise.CS_SDEPTH]
    cmp x1, 0
    b.lt .cc_get_st
    ldr x2, [sp, 192]
    cmp x1, x2
    b.ls .cc_get_st
    str x1, [sp, 192]

.cc_get_st:
    mov x0, x26
    bl core.stmt_ptr
    mov x27, x0                 // st
    ldr x1, [x27, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.eq .cc_is_insn
    // Non-insn
    cmp x1, kyogre.STMT_DATA
    b.eq .cc_fall_data
    cmp x1, kyogre.STMT_FILL
    b.eq .cc_fall_data
    cmp x1, kyogre.STMT_PADTO
    b.eq .cc_fall_data
    // Label / anchor / align -> fall through to idx+1
    mov x1, 1
    str x1, [sp, 256]
    mov x1, -1
    str x1, [sp, 264]
    b .cc_propagate

.cc_fall_data:
    ldr x1, [sp, 224]
    cbnz x1, .cc_wl
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_data
    str x1, [sp, 232]
    b .cc_wl

.cc_is_insn:
    mov x1, 1
    str x1, [sp, 256]           // falls_through = 1
    mov x1, -1
    str x1, [sp, 264]           // branch_target_idx = -1

    cmp x23, kyogre.ARCH_AARCH64
    b.ne .cc_x86_step

    // ======== AArch64 Contract Step ========
    ldr x9, [x27, kyogre.SN_ARG1]
    cbz x9, .cc_propagate
    ldr x10, [x9, a64_enc.AI_MNEM]
    cbz x10, .cc_propagate
    // Save ins=x9, mnem=x10 in stack slots? Easier: push/pop around calls or keep in callee-saved?
    // Let's keep ins in [sp+16], mnem in [sp+24], nops in [sp+32], ops in [sp+40]
    str x9, [sp, 16]
    str x10, [sp, 24]
    ldr x11, [x9, a64_enc.AI_NOPS]
    str x11, [sp, 32]
    add x12, x9, a64_enc.AI_OPS
    str x12, [sp, 40]

    ldr x0, [sp, 24]
    adr x1, advise.m_stp
    bl sys.streq
    cbnz x0, .ca_after_read
    ldr x0, [sp, 24]
    adr x1, advise.m_str
    bl sys.streq
    cbnz x0, .ca_after_read
    ldr x0, [sp, 24]
    adr x1, advise.m_ldp
    bl sys.streq
    cbnz x0, .ca_after_read
    add x0, sp, 296
    mov x1, x9
    bl check_unsp_a64_reads
    cbz x0, .ca_after_read
    mov x1, 1
    str x1, [sp, 904]
.ca_after_read:

    // 1. ret
    mov x0, x10
    adr x1, advise.m_ret
    bl sys.streq
    cbz x0, .ca_svc
    b .cc_do_ret

.ca_svc:
    ldr x0, [sp, 24]
    adr x1, d_cm_svc
    bl sys.streq
    cbz x0, .ca_br
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1
    str x1, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x25, kyogre.CT_FLAGS]
    tst x2, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate

.ca_br:
    ldr x0, [sp, 24]
    adr x1, d_cm_br
    bl sys.streq
    cbz x0, .ca_chk_blr
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    cbnz x4, .ca_mech
    b .ca_indir
.ca_chk_blr:
    ldr x0, [sp, 24]
    adr x1, d_cm_blr
    bl sys.streq
    cbz x0, .ca_bl
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    cbnz x4, .ca_mech
    ldr x0, [x27, kyogre.SN_FILE]
    ldr x1, [x27, kyogre.SN_LINE]
    ldr x2, [x27, kyogre.SN_MOD]
    bl find_call_contract_at
    cbz x0, .ca_indir
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1 << 30         // LR clobbered
    str x1, [sp, 296 + advise.CS_MREGS]
    b .ca_bl_have_ct
.ca_mech:
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x1, [x4, 8]            // target Expr*
    mov x0, x27
    str x4, [sp, 48]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_mech_unp
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_mech_unp
    str x0, [sp, 264]
    mov x1, x0
    add x0, sp, 296
    bl apply_callee_state
    orr x1, x0, x1
    cbz x1, .ca_mech_effects
    mov x1, 2
    str x1, [sp, 904]
.ca_mech_effects:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MVECS]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .ca_mech_net
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, x7
    ldr x8, [sp, 192]
    cmp x6, x8
    csel x8, x6, x8, hi
    str x8, [sp, 192]
.ca_mech_net:
    tst x5, kyogre.CT_FLG_HAS_SNET
    b.eq .ca_mech_kind
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + advise.CS_SDEPTH]
.ca_mech_kind:
    ldr x4, [sp, 48]
    ldr x5, [x4]                // 1=call, 2=tail
    cmp x5, 1
    b.ne .ca_mech_tail
    mov x1, 1
    str x1, [sp, 256]
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, 1 << 30
    str x6, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate
.ca_mech_tail:
    str xzr, [sp, 256]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_NORETURN
    b.ne .cc_propagate
    b .cc_do_ret
.ca_mech_unp:
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_uncon
    str x1, [sp, 232]
    b .cc_propagate
.ca_indir:
    str xzr, [sp, 256]
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_indir
    str x1, [sp, 232]
    b .cc_propagate

.ca_bl:
    ldr x0, [sp, 24]
    adr x1, advise.m_bl
    bl sys.streq
    cbz x0, .ca_b
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1 << 30         // LR clobbered
    str x1, [sp, 296 + advise.CS_MREGS]
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_bl_unp
    ldr x12, [sp, 40]
    ldr x3, [x12, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .ca_bl_unp
    mov x0, x27
    ldr x1, [x12, a64_enc.AO_E]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_bl_unp
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_bl_unp
.ca_bl_have_ct:
    // Apply callee contract and distinguish defined outputs from unspecified clobbers.
    str x0, [sp, 264]           // preserve callee ptr
    mov x1, x0
    add x0, sp, 296
    bl apply_callee_state
    orr x1, x0, x1
    cbz x1, .ca_bl_effects
    mov x1, 2
    str x1, [sp, 904]           // unavailable call input
.ca_bl_effects:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .ca_bl_sm
    mov x4, 1
    str x4, [sp, 296 + advise.CS_MFLAGS]
.ca_bl_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .ca_bl_sn
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    cmp x6, 0
    b.lt .ca_bl_sn
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, x7
    ldr x8, [sp, 192]
    cmp x6, x8
    b.ls .ca_bl_sn
    str x6, [sp, 192]
.ca_bl_sn:
    tst x5, kyogre.CT_FLG_HAS_SNET
    b.eq .ca_bl_nr
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + advise.CS_SDEPTH]
.ca_bl_nr:
    tst x5, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate
.ca_bl_unp:
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_uncon
    str x1, [sp, 232]
    b .cc_propagate

.ca_b:
    ldr x0, [sp, 24]
    adr x1, advise.m_b
    bl sys.streq
    cbz x0, .ca_cond_br
    str xzr, [sp, 256]
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_b_unp
    ldr x12, [sp, 40]
    ldr x3, [x12, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .ca_b_unp
    mov x0, x27
    ldr x1, [x12, a64_enc.AO_E]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    mov x13, x0                 // tsid
    ldr x14, [sp, 112]          // sym_idx
    cmp x13, x14
    b.eq .ca_b_int
    str x13, [sp, 48]
    bl core.sym_ptr
    ldr x2, [x0, kyogre.SM_KIND]
    cbnz x2, .ca_b_int_r        // SYM_LABEL == 0
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_b_int_r
    // Tail-call to contracted routine
    b .cc_tail_call
.ca_b_int_r:
    ldr x13, [sp, 48]
.ca_b_int:
    ldr x1, [x24, x13, lsl 3]
    str x1, [sp, 264]
    b .cc_propagate
.ca_b_unp:
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_unres
    str x1, [sp, 232]
    b .cc_propagate

.ca_cond_br:
    ldr x10, [sp, 24]
    ldrb w2, [x10]
    cmp w2, 'b'
    b.ne .ca_cb_chk
    ldrb w2, [x10, 1]
    cmp w2, '.'
    b.eq .ca_is_cbr
.ca_cb_chk:
    mov x0, x10
    adr x1, advise.m_cbz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, advise.m_cbnz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, advise.m_tbz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, advise.m_tbnz
    bl sys.streq
    cbz x0, .ca_stp
.ca_is_cbr:
    ldr x11, [sp, 32]
    cbz x11, .ca_b_unp
    sub x11, x11, 1
    mov x2, a64_enc.AO_SIZE
    ldr x12, [sp, 40]
    madd x12, x11, x2, x12
    ldr x3, [x12, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .ca_b_unp
    mov x0, x27
    ldr x1, [x12, a64_enc.AO_E]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    ldr x1, [x24, x0, lsl 3]
    str x1, [sp, 264]
    b .cc_propagate

.ca_stp:
    ldr x0, [sp, 24]
    adr x1, advise.m_stp
    bl sys.streq
    cbz x0, .ca_ldp
    ldr x11, [sp, 32]
    cmp x11, 3
    b.ne .ca_gen
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .ca_gen
    ldr x2, [x13, a64_enc.AO_B]
    cmp x2, 31                  // SP base?
    b.ne .ca_gen
    // stp r0, r1, [sp, ...]
    ldr x1, [x13, a64_enc.AO_E]
    mov x0, 0
    cbz x1, .ca_stp_off_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_stp_off_ok:
    mov x9, x0                  // off
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A] // mem_mode
    ldr x11, [sp, 296 + advise.CS_SDEPTH] // eff_depth
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_stp_regs
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    mov x9, 0
.ca_stp_regs:
    // Determine r0, r1, step (8 or 16 for Q)
    mov x14, -1                 // r0
    mov x15, -1                 // r1
    mov x5, 8                   // step
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_stp_r1
    ldr x3, [x12, a64_enc.AO_A]
    ldr x4, [x12, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_X
    b.ne .ca_stp_r0d
    cmp x4, 31
    b.ge .ca_stp_r1
    mov x14, x4
    b .ca_stp_r1
.ca_stp_r0d:
    cmp x3, a64_enc.RCLS_D
    b.ne .ca_stp_r0q
    add x14, x4, 100
    b .ca_stp_r1
.ca_stp_r0q:
    cmp x3, a64_enc.RCLS_Q
    b.ne .ca_stp_r1
    add x14, x4, 100
    mov x5, 16
.ca_stp_r1:
    add x6, x12, a64_enc.AO_SIZE
    ldr x2, [x6, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_stp_save
    ldr x3, [x6, a64_enc.AO_A]
    ldr x4, [x6, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_X
    b.ne .ca_stp_r1d
    cmp x4, 31
    b.ge .ca_stp_save
    mov x15, x4
    b .ca_stp_save
.ca_stp_r1d:
    cmp x3, a64_enc.RCLS_D
    b.ne .ca_stp_r1q
    add x15, x4, 100
    b .ca_stp_save
.ca_stp_r1q:
    cmp x3, a64_enc.RCLS_Q
    b.ne .ca_stp_save
    add x15, x4, 100
    mov x5, 16
.ca_stp_save:
    // save slot (eff_depth - off, r0) and (eff_depth - off - step, r1)
    sub x6, x11, x9             // slot0_off
    sub x7, x6, x5              // slot1_off
    stp x7, x15, [sp, 48]
    stp x9, x10, [sp, 64]
    add x0, sp, 296
    mov x1, x6
    mov x2, x14
    bl cstate_save_slot
    add x0, sp, 296
    ldp x1, x2, [sp, 48]
    bl cstate_save_slot
    ldp x9, x10, [sp, 64]
    cmp x10, a64_enc.AMEM_POST
    b.ne .cc_propagate
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate

.ca_ldp:
    ldr x0, [sp, 24]
    adr x1, advise.m_ldp
    bl sys.streq
    cbz x0, .ca_str
    ldr x11, [sp, 32]
    cmp x11, 3
    b.ne .ca_gen
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .ca_gen
    ldr x2, [x13, a64_enc.AO_B]
    cmp x2, 31
    b.ne .ca_gen
    ldr x1, [x13, a64_enc.AO_E]
    mov x0, 0
    cbz x1, .ca_ldp_off_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_ldp_off_ok:
    mov x9, x0                  // off
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A] // mem_mode
    ldr x11, [sp, 296 + advise.CS_SDEPTH] // access_depth
    mov x14, x9                 // access_off
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_ldp_post_chk
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    mov x14, 0
    b .ca_ldp_step
.ca_ldp_post_chk:
    cmp x10, a64_enc.AMEM_POST
    b.ne .ca_ldp_step
    mov x14, 0
.ca_ldp_step:
    mov x5, 8
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_ldp_loop_init
    ldr x3, [x12, a64_enc.AO_A]
    cmp x3, a64_enc.RCLS_Q
    b.ne .ca_ldp_loop_init
    mov x5, 16
.ca_ldp_loop_init:
    sub x6, x11, x14            // base_slot_off = access_depth - access_off
    stp x9, x10, [sp, 48]       // save off, mem_mode
    stp x6, x5, [sp, 64]        // save base_slot_off, step
    str xzr, [sp, 80]           // k = 0
.ca_ldp_klp:
    ldr x7, [sp, 80]
    cmp x7, 2
    b.ge .ca_ldp_post_upd
    ldr x12, [sp, 40]
    mov x2, a64_enc.AO_SIZE
    madd x13, x7, x2, x12
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_ldp_knx
    ldr x3, [x13, a64_enc.AO_A]
    ldr x4, [x13, a64_enc.AO_B]
    ldp x6, x5, [sp, 64]
    mul x8, x7, x5
    sub x1, x6, x8              // slot_off = base - k*step
    cmp x3, a64_enc.RCLS_X
    b.eq .ca_ldp_x
    cmp x3, a64_enc.RCLS_W
    b.eq .ca_ldp_w
    cmp x3, a64_enc.RCLS_D
    b.eq .ca_ldp_dq
    cmp x3, a64_enc.RCLS_Q
    b.eq .ca_ldp_dq
    cmp x3, a64_enc.RCLS_S
    b.ne .ca_ldp_knx
    mov x8, 1
    lsl x8, x8, x4
    ldr x9, [sp, 296 + advise.CS_MVECS]
    orr x9, x9, x8
    str x9, [sp, 296 + advise.CS_MVECS]
    b .ca_ldp_knx
.ca_ldp_x:
    cmp x4, 31
    b.ge .ca_ldp_knx
    add x0, sp, 296
    mov x2, x4
    str x4, [sp, 88]
    bl cstate_try_restore
    cbnz x0, .ca_ldp_knx
    ldr x4, [sp, 88]
.ca_ldp_w:
    cmp x4, 31
    b.ge .ca_ldp_knx
    mov x8, 1
    lsl x8, x8, x4
    ldr x9, [sp, 296 + advise.CS_MREGS]
    orr x9, x9, x8
    str x9, [sp, 296 + advise.CS_MREGS]
    mov x1, x8
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .ca_ldp_knx
.ca_ldp_dq:
    add x0, sp, 296
    add x2, x4, 100
    str x4, [sp, 88]
    bl cstate_try_restore
    cbnz x0, .ca_ldp_knx
    ldr x4, [sp, 88]
    mov x8, 1
    lsl x8, x8, x4
    ldr x9, [sp, 296 + advise.CS_MVECS]
    orr x9, x9, x8
    str x9, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x8
    add x0, sp, 296
    bl cstate_define
.ca_ldp_knx:
    ldr x7, [sp, 80]
    add x7, x7, 1
    str x7, [sp, 80]
    b .ca_ldp_klp
.ca_ldp_post_upd:
    ldp x9, x10, [sp, 48]
    cmp x10, a64_enc.AMEM_POST
    b.ne .cc_propagate
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate

.ca_str:
    ldr x0, [sp, 24]
    adr x1, advise.m_str
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, advise.m_strb
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, advise.m_strh
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, advise.m_stur
    bl sys.streq
    cbz x0, .ca_ldr
.ca_is_str:
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .ca_gen
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .ca_gen
    ldr x2, [x13, a64_enc.AO_B]
    cmp x2, 31
    b.ne .ca_str_nonsp
    ldr x1, [x13, a64_enc.AO_E]
    mov x0, 0
    cbz x1, .ca_str_off_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_str_off_ok:
    mov x9, x0
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A]
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    mov x14, x9
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_str_chk
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    mov x14, 0
.ca_str_chk:
    sub x15, x11, x14           // slot_off
    stp x9, x10, [sp, 48]
    str x15, [sp, 64]
    ldr x0, [sp, 24]
    adr x1, advise.m_str
    bl sys.streq
    cbz x0, .ca_str_inv
    ldr x12, [sp, 40]
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_str_inv
    ldr x3, [x12, a64_enc.AO_A]
    ldr x4, [x12, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_X
    b.ne .ca_str_dq
    cmp x4, 31
    b.ge .ca_str_inv
    add x0, sp, 296
    ldr x1, [sp, 64]
    mov x2, x4
    bl cstate_save_slot
    b .ca_str_post
.ca_str_dq:
    cmp x3, a64_enc.RCLS_D
    b.eq .ca_str_isdq
    cmp x3, a64_enc.RCLS_Q
    b.ne .ca_str_inv
.ca_str_isdq:
    add x0, sp, 296
    ldr x1, [sp, 64]
    add x2, x4, 100
    bl cstate_save_slot
    b .ca_str_post
.ca_str_inv:
    add x0, sp, 296
    ldr x1, [sp, 64]
    bl cstate_invalidate_slot
.ca_str_post:
    ldp x9, x10, [sp, 48]
    cmp x10, a64_enc.AMEM_POST
    b.ne .cc_propagate
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate
.ca_str_nonsp:
    ldr x3, [x13, a64_enc.AO_A]
    cmp x3, a64_enc.AMEM_PRE
    b.eq .ca_str_wb
    cmp x3, a64_enc.AMEM_POST
    b.ne .cc_propagate
.ca_str_wb:
    mov x4, 1
    lsl x4, x4, x2
    ldr x5, [sp, 296 + advise.CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate

.ca_ldr:
    ldr x0, [sp, 24]
    adr x1, advise.m_ldr
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, advise.m_ldrb
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, advise.m_ldrh
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, advise.m_ldrsw
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, advise.m_ldur
    bl sys.streq
    cbz x0, .ca_ld1
.ca_is_ldr:
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .ca_gen
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .ca_gen
    // Determine rn (-1), vn (-1), rcls
    mov x14, -1
    mov x15, -1
    mov x3, 0
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_ldr_chksp
    ldr x3, [x12, a64_enc.AO_A]
    ldr x4, [x12, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_X
    b.eq .ca_ldr_rn
    cmp x3, a64_enc.RCLS_W
    b.eq .ca_ldr_rn
    cmp x3, a64_enc.RCLS_B
    b.lt .ca_ldr_chksp
    cmp x3, a64_enc.RCLS_Q
    b.gt .ca_ldr_chksp
    mov x15, x4
    b .ca_ldr_chksp
.ca_ldr_rn:
    cmp x4, 31
    b.ge .ca_ldr_chksp
    mov x14, x4
.ca_ldr_chksp:
    stp x14, x15, [sp, 48]      // rn, vn
    str x3, [sp, 64]            // rcls
    str xzr, [sp, 72]           // restored = 0
    ldr x2, [x13, a64_enc.AO_B]
    cmp x2, 31
    b.ne .ca_ldr_nonsp
    ldr x1, [x13, a64_enc.AO_E]
    mov x0, 0
    cbz x1, .ca_ldr_off_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_ldr_off_ok:
    mov x9, x0
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A]
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    mov x5, x9
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_ldr_pchk
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    mov x5, 0
    b .ca_ldr_rest
.ca_ldr_pchk:
    cmp x10, a64_enc.AMEM_POST
    b.ne .ca_ldr_rest
    mov x5, 0
.ca_ldr_rest:
    sub x6, x11, x5             // slot_off
    stp x9, x10, [sp, 80]       // off, mem_mode
    str x6, [sp, 88]
    ldr x0, [sp, 24]
    adr x1, advise.m_ldr
    bl sys.streq
    cbz x0, .ca_ldr_post
    ldp x14, x15, [sp, 48]
    ldr x3, [sp, 64]
    cmp x14, 0
    b.lt .ca_ldr_rv
    cmp x3, a64_enc.RCLS_X
    b.ne .ca_ldr_post
    add x0, sp, 296
    ldr x1, [sp, 88]
    mov x2, x14
    bl cstate_try_restore
    str x0, [sp, 72]
    b .ca_ldr_post
.ca_ldr_rv:
    cmp x15, 0
    b.lt .ca_ldr_post
    cmp x3, a64_enc.RCLS_D
    b.eq .ca_ldr_rv_go
    cmp x3, a64_enc.RCLS_Q
    b.ne .ca_ldr_post
.ca_ldr_rv_go:
    add x0, sp, 296
    ldr x1, [sp, 88]
    add x2, x15, 100
    bl cstate_try_restore
    str x0, [sp, 72]
.ca_ldr_post:
    ldp x9, x10, [sp, 80]
    cmp x10, a64_enc.AMEM_POST
    b.ne .ca_ldr_mark
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .ca_ldr_mark
.ca_ldr_nonsp:
    ldr x3, [x13, a64_enc.AO_A]
    cmp x3, a64_enc.AMEM_PRE
    b.eq .ca_ldr_wb
    cmp x3, a64_enc.AMEM_POST
    b.ne .ca_ldr_mark
.ca_ldr_wb:
    mov x4, 1
    lsl x4, x4, x2
    ldr x5, [sp, 296 + advise.CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + advise.CS_MREGS]
.ca_ldr_mark:
    ldr x0, [sp, 72]
    cbnz x0, .cc_propagate
    ldp x14, x15, [sp, 48]
    cmp x14, 0
    b.lt .ca_ldr_mv
    mov x4, 1
    lsl x4, x4, x14
    ldr x5, [sp, 296 + advise.CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + advise.CS_MREGS]
    mov x1, x4
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
.ca_ldr_mv:
    cmp x15, 0
    b.lt .cc_propagate
    mov x4, 1
    lsl x4, x4, x15
    ldr x5, [sp, 296 + advise.CS_MVECS]
    orr x5, x5, x4
    str x5, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x4
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate

.ca_ld1:
    ldr x0, [sp, 24]
    adr x1, d_cm_ld1
    bl sys.streq
    cbnz x0, .ca_is_ldst1
    ldr x0, [sp, 24]
    adr x1, d_cm_st1
    bl sys.streq
    cbz x0, .ca_sp_adj
.ca_is_ldst1:
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .ca_gen
    ldr x12, [sp, 40]
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_VLIST
    b.ne .ca_gen
    ldr x0, [sp, 24]
    adr x1, d_cm_ld1
    bl sys.streq
    cbz x0, .ca_ld1_wb
    ldr x12, [sp, 40]
    ldr x3, [x12, a64_enc.AO_A] // first
    ldr x4, [x12, a64_enc.AO_B] // count
    ldr x5, [sp, 296 + advise.CS_MVECS]
    mov x8, 0
.ca_ld1_lp:
    cbz x4, .ca_ld1_st
    and x6, x3, 31
    mov x7, 1
    lsl x7, x7, x6
    orr x5, x5, x7
    orr x8, x8, x7
    add x3, x3, 1
    sub x4, x4, 1
    b .ca_ld1_lp
.ca_ld1_st:
    str x5, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x8
    add x0, sp, 296
    bl cstate_define
.ca_ld1_wb:
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .cc_propagate
    ldr x3, [x13, a64_enc.AO_A]
    cmp x3, a64_enc.AMEM_POST
    b.eq .ca_ld1_wb_ok
    cmp x3, a64_enc.AMEM_POST_REG
    b.ne .cc_propagate
.ca_ld1_wb_ok:
    ldr x4, [x13, a64_enc.AO_B]
    cmp x4, 31
    b.ge .cc_propagate
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate

.ca_sp_adj:
    ldr x0, [sp, 24]
    adr x1, advise.m_add
    bl sys.streq
    cbnz x0, .ca_is_spadj
    ldr x0, [sp, 24]
    adr x1, advise.m_sub
    bl sys.streq
    cbz x0, .ca_gen
.ca_is_spadj:
    ldr x11, [sp, 32]
    cmp x11, 3
    b.ne .ca_gen
    ldr x12, [sp, 40]
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_gen
    ldr x3, [x12, a64_enc.AO_A]
    cmp x3, a64_enc.RCLS_SP
    b.ne .ca_gen
    // add/sub sp, sp, #imm
    add x13, x12, a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_dyn_sp
    ldr x3, [x13, a64_enc.AO_A]
    cmp x3, a64_enc.RCLS_SP
    b.ne .ca_dyn_sp
    add x14, x12, 2 * a64_enc.AO_SIZE
    ldr x2, [x14, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_IMM
    b.ne .ca_dyn_sp
    mov x0, x27
    ldr x1, [x14, a64_enc.AO_E]
    bl advise.eval_pure_i64
    cbz x1, .ca_dyn_sp
    mov x9, x0
    ldr x0, [sp, 24]
    adr x1, advise.m_sub
    bl sys.streq
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    cbz x0, .ca_sp_add
    add x11, x11, x9
    b .ca_sp_st
.ca_sp_add:
    sub x11, x11, x9
.ca_sp_st:
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate

.ca_dyn_sp:
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_dynsp
    str x1, [sp, 232]
    b .cc_propagate
.ca_nonconst_sp:
    ldr x1, [sp, 224]
    cbnz x1, .cc_propagate
    mov x1, 1
    str x1, [sp, 224]
    str x26, [sp, 288]
    adr x1, d_s_ct_ncsp
    str x1, [sp, 232]
    b .cc_propagate

.ca_gen:
    // Flag-setting AArch64 instructions
    adr x9, d_ca_flg_tbl
.ca_fl_lp:
    ldr x1, [x9], 8
    cbz x1, .ca_gen_dst
    ldr x0, [sp, 24]
    str x9, [sp, 48]
    bl sys.streq
    ldr x9, [sp, 48]
    cbz x0, .ca_fl_lp
    mov x2, 1
    str x2, [sp, 296 + advise.CS_MFLAGS]

.ca_gen_dst:
    // Skip dst write for cmp/cmn/tst/ccmp/fcmp/fcmpe/nop/dmb/dsb/isb/stp/stnp
    adr x9, d_ca_nodst_tbl
.ca_nd_lp:
    ldr x1, [x9], 8
    cbz x1, .ca_do_dst
    ldr x0, [sp, 24]
    str x9, [sp, 48]
    bl sys.streq
    ldr x9, [sp, 48]
    cbnz x0, .ca_pair_chk
    b .ca_nd_lp
.ca_do_dst:
    ldr x11, [sp, 32]
    cbz x11, .ca_pair_chk
    ldr x12, [sp, 40]
    ldr x2, [x12, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_pair_chk
    ldr x3, [x12, a64_enc.AO_A]
    ldr x4, [x12, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_SP
    b.eq .ca_dyn_sp
    cmp x3, a64_enc.RCLS_WSP
    b.eq .ca_dyn_sp
    cmp x3, a64_enc.RCLS_X
    b.eq .ca_dst_gp
    cmp x3, a64_enc.RCLS_W
    b.eq .ca_dst_gp
    cmp x3, a64_enc.RCLS_B
    b.lt .ca_pair_chk
    cmp x3, a64_enc.RCLS_V
    b.gt .ca_pair_chk
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x5
    add x0, sp, 296
    bl cstate_define
    b .ca_pair_chk
.ca_dst_gp:
    cmp x4, 31
    b.ge .ca_pair_chk
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define

.ca_pair_chk:
    // Non-SP stp/ldp/ldnp pre/post base update & 2nd loaded reg
    ldr x0, [sp, 24]
    adr x1, advise.m_stp
    bl sys.streq
    cbnz x0, .ca_pc_wb
    ldr x0, [sp, 24]
    adr x1, advise.m_ldp
    bl sys.streq
    cbnz x0, .ca_pc_ld
    ldr x0, [sp, 24]
    adr x1, d_cm_ldnp
    bl sys.streq
    cbz x0, .cc_propagate
.ca_pc_ld:
    ldr x11, [sp, 32]
    cmp x11, 2
    b.lt .ca_pc_wb
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .ca_pc_wb
    ldr x3, [x13, a64_enc.AO_A]
    ldr x4, [x13, a64_enc.AO_B]
    cmp x3, a64_enc.RCLS_X
    b.eq .ca_pc_lgp
    cmp x3, a64_enc.RCLS_W
    b.eq .ca_pc_lgp
    cmp x3, a64_enc.RCLS_S
    b.lt .ca_pc_wb
    cmp x3, a64_enc.RCLS_Q
    b.gt .ca_pc_wb
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x5
    add x0, sp, 296
    bl cstate_define
    b .ca_pc_wb
.ca_pc_lgp:
    cmp x4, 31
    b.ge .ca_pc_wb
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
.ca_pc_wb:
    ldr x11, [sp, 32]
    cmp x11, 3
    b.ne .cc_propagate
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x2, [x13, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_MEM
    b.ne .cc_propagate
    ldr x3, [x13, a64_enc.AO_A]
    cmp x3, a64_enc.AMEM_PRE
    b.eq .ca_pc_wb2
    cmp x3, a64_enc.AMEM_POST
    b.ne .cc_propagate
.ca_pc_wb2:
    ldr x4, [x13, a64_enc.AO_B]
    cmp x4, 31
    b.ge .cc_propagate
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate

    // ======== x86-64 Contract Step ========
.cc_x86_step:
    ldr x9, [x27, kyogre.SN_ARG1]
    cbz x9, .cc_propagate
    ldr x10, [x9, x86_enc.XI_MNEM]
    cbz x10, .cc_propagate
    str x9, [sp, 16]
    str x10, [sp, 24]
    ldr x11, [x9, x86_enc.XI_NOPS]
    str x11, [sp, 32]
    add x12, x9, x86_enc.XI_OPS
    str x12, [sp, 40]

    add x0, sp, 296
    mov x1, x9
    bl check_unsp_x86_reads
    cbz x0, .cx_after_read
    mov x1, 1
    str x1, [sp, 904]
.cx_after_read:

    // 1. ret
    mov x0, x10
    adr x1, advise.m_ret
    bl sys.streq
    cbnz x0, .cc_do_ret

    // 2. syscall
    ldr x0, [sp, 24]
    adr x1, d_xm_syscall
    bl sys.streq
    cbz x0, .cx_call
    ldr x1, [sp, 296 + advise.CS_MREGS]
    mov x2, (1 << 0) | (1 << 1) | (1 << 11)
    orr x1, x1, x2
    str x1, [sp, 296 + advise.CS_MREGS]
    mov x1, 1
    str x1, [sp, 296 + advise.CS_MFLAGS]
    ldr x2, [x25, kyogre.CT_FLAGS]
    tst x2, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate

.cx_call:
    ldr x0, [sp, 24]
    adr x1, advise.xm_call
    bl sys.streq
    cbz x0, .cx_jmp
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    cbnz x4, .cx_mech_call
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_call_indir
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .cx_call_indir
    mov x0, x27
    ldr x1, [x12, x86_enc.XO_BASE_CLS]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_bl_unp
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_bl_unp
    b .cx_call_have_ct
.cx_call_indir:
    ldr x0, [x27, kyogre.SN_FILE]
    ldr x1, [x27, kyogre.SN_LINE]
    ldr x2, [x27, kyogre.SN_MOD]
    bl find_call_contract_at
    cbz x0, .ca_indir
.cx_call_have_ct:
    str x0, [sp, 264]
    mov x1, x0
    add x0, sp, 296
    bl apply_callee_state
    orr x1, x0, x1
    cbz x1, .cx_apply_effects
    mov x1, 2
    str x1, [sp, 904]
.cx_apply_effects:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .cx_c_sm
    mov x4, 1
    str x4, [sp, 296 + advise.CS_MFLAGS]
.cx_c_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cx_c_sn
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    cmp x6, 0
    b.lt .cx_c_sn
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, 8               // return address pushed by x86 call
    add x6, x6, x7
    ldr x8, [sp, 192]
    cmp x6, x8
    b.ls .cx_c_sn
    str x6, [sp, 192]
.cx_c_sn:
    tst x5, kyogre.CT_FLG_HAS_SNET
    b.eq .cx_c_nr
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + advise.CS_SDEPTH]
.cx_c_nr:
    tst x5, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate

.cx_mech_call:
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x1, [x4, 8]
    mov x0, x27
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_bl_unp
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_bl_unp
    str x0, [sp, 264]
    mov x1, x0
    add x0, sp, 296
    bl apply_callee_state
    orr x1, x0, x1
    cbz x1, .cx_mc_fx
    mov x1, 2
    str x1, [sp, 904]
.cx_mc_fx:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MVECS]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cx_mc_net
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, x7
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x4, [x4]
    cmp x4, 1
    b.ne .cx_mc_peak
    add x6, x6, 8
.cx_mc_peak:
    ldr x8, [sp, 192]
    cmp x6, x8
    csel x8, x6, x8, hi
    str x8, [sp, 192]
.cx_mc_net:
    tst x5, kyogre.CT_FLG_HAS_SNET
    b.eq .cx_mc_kind
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + advise.CS_SDEPTH]
.cx_mc_kind:
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x4, [x4]
    cmp x4, 1
    b.eq .cx_mc_call_ret
    str xzr, [sp, 256]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_NORETURN
    b.ne .cc_propagate
    b .cc_do_ret
.cx_mc_call_ret:
    mov x1, 1
    str x1, [sp, 256]
    b .cc_propagate

.cx_jmp:
    ldr x0, [sp, 24]
    adr x1, advise.xm_jmp
    bl sys.streq
    cbz x0, .cx_jcc
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    cbnz x4, .cx_mech_call
    str xzr, [sp, 256]
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_indir
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .ca_indir
    mov x0, x27
    ldr x1, [x12, x86_enc.XO_BASE_CLS]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    mov x13, x0
    ldr x14, [sp, 112]
    cmp x13, x14
    b.eq .ca_b_int
    str x13, [sp, 48]
    bl core.sym_ptr
    ldr x2, [x0, kyogre.SM_KIND]
    cbnz x2, .ca_b_int_r
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_b_int_r
    b .cc_tail_call

.cx_jcc:
    ldr x10, [sp, 24]
    ldrb w2, [x10]
    cmp w2, 'j'
    b.ne .cx_push
    add x0, x10, 1
    bl advise.x86_cc_read_flags
    cbz x0, .cx_push
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_b_unp
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .ca_b_unp
    mov x0, x27
    ldr x1, [x12, x86_enc.XO_BASE_CLS]
    bl advise.resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    ldr x1, [x24, x0, lsl 3]
    str x1, [sp, 264]
    b .cc_propagate

.cx_push:
    ldr x0, [sp, 24]
    adr x1, advise.xm_push
    bl sys.streq
    cbz x0, .cx_pop
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_gen
    ldr x1, [sp, 296 + advise.CS_SDEPTH]
    add x1, x1, 8
    str x1, [sp, 296 + advise.CS_SDEPTH]
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cc_propagate
    ldr x3, [x12, x86_enc.XO_RCLS]
    cmp x3, x86_enc.XR_GP64
    b.ne .cc_propagate
    ldr x2, [x12, x86_enc.XO_RNUM]
    cmp x2, 4
    b.eq .cc_propagate
    add x0, sp, 296
    bl cstate_save_slot
    b .cc_propagate

.cx_pop:
    ldr x0, [sp, 24]
    adr x1, advise.xm_pop
    bl sys.streq
    cbz x0, .cx_rsp_adj
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_gen
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cx_pop_dec
    ldr x3, [x12, x86_enc.XO_RCLS]
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_pop_dec
    ldr x4, [x12, x86_enc.XO_RNUM]
    cmp x4, 4
    b.eq .ca_dyn_sp
    str x4, [sp, 48]
    add x0, sp, 296
    ldr x1, [sp, 296 + advise.CS_SDEPTH]
    mov x2, x4
    bl cstate_try_restore
    cbnz x0, .cx_pop_dec
    ldr x4, [sp, 48]
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
.cx_pop_dec:
    ldr x1, [sp, 296 + advise.CS_SDEPTH]
    sub x1, x1, 8
    str x1, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate

.cx_rsp_adj:
    ldr x0, [sp, 24]
    adr x1, advise.m_sub
    bl sys.streq
    cbnz x0, .cx_is_ra
    ldr x0, [sp, 24]
    adr x1, advise.m_add
    bl sys.streq
    cbz x0, .cx_spec
.cx_is_ra:
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .cx_gen
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cx_gen
    ldr x3, [x12, x86_enc.XO_RCLS]
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_gen
    ldr x4, [x12, x86_enc.XO_RNUM]
    cmp x4, 4
    b.ne .cx_gen
    mov x2, 1
    str x2, [sp, 296 + advise.CS_MFLAGS]
    add x13, x12, x86_enc.XO_SIZE
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .ca_dyn_sp
    mov x0, x27
    ldr x1, [x13, x86_enc.XO_BASE_CLS]
    bl advise.eval_pure_i64
    cbz x1, .ca_dyn_sp
    mov x9, x0
    ldr x0, [sp, 24]
    adr x1, advise.m_sub
    bl sys.streq
    ldr x11, [sp, 296 + advise.CS_SDEPTH]
    cbz x0, .cx_ra_add
    add x11, x11, x9
    b .cx_ra_st
.cx_ra_add:
    sub x11, x11, x9
.cx_ra_st:
    str x11, [sp, 296 + advise.CS_SDEPTH]
    b .cc_propagate

.cx_spec:
    // movsb, stosb, cpuid, xgetbv, div/idiv/1-op mul, xchg, mov [rsp+off]/mov r64,[rsp+off]
    ldr x0, [sp, 24]
    adr x1, d_xm_movsb
    bl sys.streq
    cbz x0, .cx_stosb
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, (1 << 6) | (1 << 7)
    ldr x9, [sp, 16]
    ldr x2, [x9, x86_enc.XI_REP]
    cbz x2, .cx_ms_st
    orr x1, x1, 1 << 1
.cx_ms_st:
    str x1, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate
.cx_stosb:
    ldr x0, [sp, 24]
    adr x1, d_xm_stosb
    bl sys.streq
    cbz x0, .cx_cpuid
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1 << 7
    ldr x9, [sp, 16]
    ldr x2, [x9, x86_enc.XI_REP]
    cbz x2, .cx_sb_st
    orr x1, x1, 1 << 1
.cx_sb_st:
    str x1, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate
.cx_cpuid:
    ldr x0, [sp, 24]
    adr x1, d_xm_cpuid
    bl sys.streq
    cbz x0, .cx_xgetbv
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 15              // rax,rcx,rdx,rbx
    str x1, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate
.cx_xgetbv:
    ldr x0, [sp, 24]
    adr x1, d_xm_xgetbv
    bl sys.streq
    cbz x0, .cx_div
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1
    orr x1, x1, 4
    str x1, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate
.cx_div:
    ldr x0, [sp, 24]
    adr x1, d_xm_div
    bl sys.streq
    cbnz x0, .cx_is_div
    ldr x0, [sp, 24]
    adr x1, d_xm_idiv
    bl sys.streq
    cbnz x0, .cx_is_div
    ldr x0, [sp, 24]
    adr x1, advise.m_mul
    bl sys.streq
    cbz x0, .cx_xchg
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_xchg
.cx_is_div:
    ldr x1, [sp, 296 + advise.CS_MREGS]
    orr x1, x1, 1
    orr x1, x1, 4
    str x1, [sp, 296 + advise.CS_MREGS]
    mov x1, 1
    str x1, [sp, 296 + advise.CS_MFLAGS]
    b .cc_propagate
.cx_xchg:
    ldr x0, [sp, 24]
    adr x1, d_xm_xchg
    bl sys.streq
    cbz x0, .cx_mov_rsp
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .cx_gen
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cx_xc1
    ldr x0, [x12, x86_enc.XO_RCLS]
    ldr x1, [x12, x86_enc.XO_RNUM]
    bl advise.x86_reg_bit
    ldr x2, [sp, 296 + advise.CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + advise.CS_MREGS]
.cx_xc1:
    ldr x12, [sp, 40]
    add x13, x12, x86_enc.XO_SIZE
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cc_propagate
    ldr x0, [x13, x86_enc.XO_RCLS]
    ldr x1, [x13, x86_enc.XO_RNUM]
    bl advise.x86_reg_bit
    ldr x2, [sp, 296 + advise.CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + advise.CS_MREGS]
    b .cc_propagate

.cx_mov_rsp:
    // Track GP spill/restore (`mov`) AND XMM spill/restore (`movdqu`/`movdqa`/`movups`/`movaps`)
    mov x14, 0                  // is_xmm_mov = 0
    ldr x0, [sp, 24]
    adr x1, advise.m_mov
    bl sys.streq
    cbnz x0, .cx_mr_go
    mov x14, 1
    ldr x0, [sp, 24]
    adr x1, d_xm_movdqu
    bl sys.streq
    cbnz x0, .cx_mr_go
    ldr x0, [sp, 24]
    adr x1, d_xm_movdqa
    bl sys.streq
    cbnz x0, .cx_mr_go
    ldr x0, [sp, 24]
    adr x1, d_xm_movups
    bl sys.streq
    cbnz x0, .cx_mr_go
    ldr x0, [sp, 24]
    adr x1, d_xm_movaps
    bl sys.streq
    cbz x0, .cx_gen
.cx_mr_go:
    str x14, [sp, 56]           // save is_xmm_mov
    ldr x11, [sp, 32]
    cmp x11, 2
    b.ne .cx_gen
    ldr x12, [sp, 40]
    add x13, x12, x86_enc.XO_SIZE
    // mov/movdqu [rsp+off], r64/xmm?
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_MEM
    b.ne .cx_mr_ld
    ldr x3, [x12, x86_enc.XO_BASE_CLS]
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_gen
    ldr x4, [x12, x86_enc.XO_BASE_NUM]
    cmp x4, 4
    b.ne .cx_gen
    ldr x5, [x12, x86_enc.XO_IDX_CLS]
    cbnz x5, .cx_gen
    ldr x1, [x12, x86_enc.XO_DISP]
    mov x0, 0
    cbz x1, .cx_mrs_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .cc_propagate
.cx_mrs_ok:
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    sub x1, x6, x0
    ldr x12, [sp, 40]
    add x13, x12, x86_enc.XO_SIZE
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cx_mrs_inv
    ldr x14, [sp, 56]
    ldr x3, [x13, x86_enc.XO_RCLS]
    cbnz x14, .cx_mrs_xmm
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_mrs_inv
    ldr x2, [x13, x86_enc.XO_RNUM]
    b .cx_mrs_save
.cx_mrs_xmm:
    cmp x3, x86_enc.XR_XMM
    b.ne .cx_mrs_inv
    ldr x2, [x13, x86_enc.XO_RNUM]
    add x2, x2, 100
.cx_mrs_save:
    add x0, sp, 296
    bl cstate_save_slot
    b .cc_propagate
.cx_mrs_inv:
    add x0, sp, 296
    bl cstate_invalidate_slot
    b .cc_propagate
.cx_mr_ld:
    cmp x2, x86_enc.XOP_REG
    b.ne .cx_gen
    ldr x14, [sp, 56]
    ldr x3, [x12, x86_enc.XO_RCLS]
    cbnz x14, .cx_mrl_chkx
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_gen
    b .cx_mrl_mem
.cx_mrl_chkx:
    cmp x3, x86_enc.XR_XMM
    b.ne .cx_gen
.cx_mrl_mem:
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_MEM
    b.ne .cx_gen
    ldr x3, [x13, x86_enc.XO_BASE_CLS]
    cmp x3, x86_enc.XR_GP64
    b.ne .cx_gen
    ldr x4, [x13, x86_enc.XO_BASE_NUM]
    cmp x4, 4
    b.ne .cx_gen
    ldr x5, [x13, x86_enc.XO_IDX_CLS]
    cbnz x5, .cx_gen
    ldr x15, [x12, x86_enc.XO_RNUM]
    str x15, [sp, 48]
    ldr x1, [x13, x86_enc.XO_DISP]
    mov x0, 0
    cbz x1, .cx_mrl_ok
    mov x0, x27
    bl advise.eval_pure_i64
    cbz x1, .cx_mrl_fail
.cx_mrl_ok:
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    sub x1, x6, x0
    add x0, sp, 296
    ldr x2, [sp, 48]
    ldr x14, [sp, 56]
    cbz x14, .cx_mrl_rst
    add x2, x2, 100
.cx_mrl_rst:
    bl cstate_try_restore
    cbnz x0, .cc_propagate
.cx_mrl_fail:
    ldr x15, [sp, 48]
    mov x5, 1
    lsl x5, x5, x15
    ldr x14, [sp, 56]
    cbnz x14, .cx_mrl_fxmm
    ldr x6, [sp, 296 + advise.CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate
.cx_mrl_fxmm:
    ldr x6, [sp, 296 + advise.CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    mov x2, x5
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate

.cx_gen:
    // Detect SIMD (mnem[0] == 'v' or any op is XMM/YMM)
    ldr x10, [sp, 24]
    ldrb w2, [x10]
    cmp w2, 'v'
    b.eq .cx_simd
    ldr x11, [sp, 32]
    ldr x12, [sp, 40]
    mov x3, 0
.cx_sscan:
    cmp x3, x11
    b.ge .cx_gp_gen
    mov x4, x86_enc.XO_SIZE
    madd x5, x3, x4, x12
    ldr x6, [x5, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_REG
    b.ne .cx_ss_nx
    ldr x7, [x5, x86_enc.XO_RCLS]
    cmp x7, x86_enc.XR_XMM
    b.eq .cx_simd
    cmp x7, x86_enc.XR_YMM
    b.eq .cx_simd
.cx_ss_nx:
    add x3, x3, 1
    b .cx_sscan

.cx_simd:
    ldr x10, [sp, 24]
    ldrb w2, [x10]
    cmp w2, 'v'
    add x9, x10, 1
    csel x9, x9, x10, eq        // bm = mnem[0]=='v' ? mnem+1 : mnem
    str x9, [sp, 48]
    // Check simd_flags: ucomiss, ucomisd, comiss, comisd, ptest
    mov x0, x9
    adr x1, d_xm_ucomiss
    bl sys.streq
    cbnz x0, .cx_sflg
    ldr x0, [sp, 48]
    adr x1, d_xm_ucomisd
    bl sys.streq
    cbnz x0, .cx_sflg
    ldr x0, [sp, 48]
    adr x1, d_xm_comiss
    bl sys.streq
    cbnz x0, .cx_sflg
    ldr x0, [sp, 48]
    adr x1, d_xm_comisd
    bl sys.streq
    cbnz x0, .cx_sflg
    ldr x0, [sp, 48]
    adr x1, xm_ptest
    bl sys.streq
    cbz x0, .cx_s_vza
.cx_sflg:
    mov x1, 1
    str x1, [sp, 296 + advise.CS_MFLAGS]
    b .cc_propagate
.cx_s_vza:
    ldr x0, [sp, 24]
    adr x1, d_xm_vzeroall
    bl sys.streq
    cbz x0, .cx_s_vzu
    ldr x1, [sp, 296 + advise.CS_MVECS]
    mov x2, 0xFFFF
    orr x1, x1, x2
    str x1, [sp, 296 + advise.CS_MVECS]
    b .cc_propagate
.cx_s_vzu:
    ldr x0, [sp, 24]
    adr x1, d_xm_vzeroupper
    bl sys.streq
    cbnz x0, .cc_propagate
    ldr x11, [sp, 32]
    cbz x11, .cc_propagate
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cc_propagate
    ldr x0, [x12, x86_enc.XO_RCLS]
    ldr x1, [x12, x86_enc.XO_RNUM]
    cmp x0, x86_enc.XR_XMM
    b.eq .cx_s_mv
    cmp x0, x86_enc.XR_YMM
    b.eq .cx_s_mv
    bl advise.x86_reg_bit
    ldr x2, [sp, 296 + advise.CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + advise.CS_MREGS]
    mov x1, x0
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate
.cx_s_mv:
    mov x2, 1
    lsl x2, x2, x1
    ldr x3, [sp, 296 + advise.CS_MVECS]
    orr x3, x3, x2
    str x3, [sp, 296 + advise.CS_MVECS]
    mov x1, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate

.cx_gp_gen:
    // writes_flags unless mov/movzx/movsx/movsxd/lea/nop/bswap/cmov*/set*
    ldr x10, [sp, 24]
    mov x0, x10
    adr x1, advise.xm_cmov
    bl advise.str_has_prefix
    cbnz x0, .cx_gp_dst
    ldr x0, [sp, 24]
    adr x1, advise.xm_set
    bl advise.str_has_prefix
    cbnz x0, .cx_gp_dst
    adr x9, d_cx_noflg_tbl
.cx_nf_lp:
    ldr x1, [x9], 8
    cbz x1, .cx_set_flg
    ldr x0, [sp, 24]
    str x9, [sp, 48]
    bl sys.streq
    ldr x9, [sp, 48]
    cbnz x0, .cx_gp_dst
    b .cx_nf_lp
.cx_set_flg:
    mov x1, 1
    str x1, [sp, 296 + advise.CS_MFLAGS]
.cx_gp_dst:
    // writes_dst unless cmp/test/nop/cld/std
    adr x9, d_cx_nodst_tbl
.cx_nd_lp:
    ldr x1, [x9], 8
    cbz x1, .cx_do_dst
    ldr x0, [sp, 24]
    str x9, [sp, 48]
    bl sys.streq
    ldr x9, [sp, 48]
    cbnz x0, .cc_propagate
    b .cx_nd_lp
.cx_do_dst:
    ldr x11, [sp, 32]
    cbz x11, .cc_propagate
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cc_propagate
    ldr x0, [x12, x86_enc.XO_RCLS]
    ldr x1, [x12, x86_enc.XO_RNUM]
    bl advise.x86_reg_bit
    cmp x0, 1 << 4
    b.eq .ca_dyn_sp
    ldr x2, [sp, 296 + advise.CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + advise.CS_MREGS]
    mov x1, x0
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate

    // ---- Shared tail-call & ret handlers ----
.cc_tail_call:
    // x0 = callee ContractDecl*
    str x0, [sp, 264]
    mov x1, x0
    add x0, sp, 296
    bl apply_callee_state
    orr x1, x0, x1
    cbz x1, .cc_tc_fx
    mov x1, 1
    str x1, [sp, 904]
.cc_tc_fx:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + advise.CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + advise.CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .cc_tc_sm
    mov x4, 1
    str x4, [sp, 296 + advise.CS_MFLAGS]
.cc_tc_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cc_tc_nr
    ldr x6, [sp, 296 + advise.CS_SDEPTH]
    cmp x6, 0
    b.lt .cc_tc_nr
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, x7
    ldr x8, [sp, 192]
    cmp x6, x8
    b.ls .cc_tc_nr
    str x6, [sp, 192]
.cc_tc_nr:
    tst x5, kyogre.CT_FLG_NORETURN
    b.ne .cc_propagate
.cc_do_ret:
    ldr x1, [x25, kyogre.CT_OUT_MASK]
    ldr x2, [sp, 296 + advise.CS_VAL_GP]
    bic x1, x1, x2
    ldr x2, [x25, kyogre.CT_OUT_VEC]
    ldr x3, [sp, 296 + advise.CS_VAL_VEC]
    bic x2, x2, x3
    orr x1, x1, x2
    cbz x1, .cc_ret_values
    ldr x2, [sp, 904]
    cbnz x2, .cc_ret_values
    mov x1, 3
    str x1, [sp, 904]
.cc_ret_values:
    mov x1, 1
    str x1, [sp, 200]           // saw_ret = 1
    ldr x2, [sp, 168]
    ldr x3, [sp, 296 + advise.CS_MREGS]
    orr x2, x2, x3
    str x2, [sp, 168]
    ldr x2, [sp, 176]
    ldr x3, [sp, 296 + advise.CS_MVECS]
    orr x2, x2, x3
    str x2, [sp, 176]
    ldr x2, [sp, 184]
    ldr x3, [sp, 296 + advise.CS_MFLAGS]
    orr x2, x2, x3
    str x2, [sp, 184]
    ldr x4, [x25, kyogre.CT_FLAGS]
    tst x4, kyogre.CT_FLG_NORETURN
    b.eq .cc_ret_net
    mov x1, 1
    str x1, [sp, 240]
.cc_ret_net:
    ldr x2, [sp, 296 + advise.CS_SDEPTH]
    ldr x3, [sp, 272]
    cmp x2, x3
    b.eq .cc_ret_net_ok
    mov x1, 1
    str x1, [sp, 208]
    str x2, [sp, 216]
    b .cc_ret_done
.cc_ret_net_ok:
    ldr x1, [sp, 208]
    cbnz x1, .cc_ret_done
    str x2, [sp, 216]
.cc_ret_done:
    str xzr, [sp, 256]

    // ---- Propagate state to branch_target & fallthrough ----
.cc_propagate:
    // Any newly modified register is defined unless a callee marked it unspecified.
    ldr x1, [sp, 296 + advise.CS_MREGS]
    ldp x2, x3, [sp]           // prior modified GP/vector
    bic x1, x1, x2
    ldr x4, [sp, 296 + advise.CS_UNSP_GP]
    bic x1, x1, x4
    ldr x5, [sp, 296 + advise.CS_MVECS]
    bic x2, x5, x3
    ldr x4, [sp, 296 + advise.CS_UNSP_VEC]
    bic x2, x2, x4
    add x0, sp, 296
    bl cstate_define
    ldr x1, [sp, 296 + advise.CS_SDEPTH]
    cmp x1, 0
    b.lt .cc_prop_br
    ldr x2, [sp, 192]
    cmp x1, x2
    b.ls .cc_prop_br
    str x1, [sp, 192]

.cc_prop_br:
    ldr x9, [sp, 264]           // branch_target_idx
    cmp x9, 0
    b.lt .cc_prop_ft
    cmp x9, x22
    b.ge .cc_prop_ft
    ldr x0, [sp, 128]
    mov x2, advise.CS_SIZE
    madd x0, x9, x2, x0
    add x1, sp, 296
    str x9, [sp, 48]
    bl cstate_merge
    ldr x9, [sp, 48]
    cbz x0, .cc_pbr_conf
    // Enqueue x9
    ldr x4, [sp, 136]
    ldr x5, [sp, 152]
    str x9, [x4, x5, lsl 3]
    add x5, x5, 1
    ldr x6, [sp, 160]
    cmp x5, x6
    csel x5, xzr, x5, eq
    str x5, [sp, 152]
.cc_pbr_conf:
    cbz x1, .cc_prop_ft
    ldr x2, [sp, 224]
    cbnz x2, .cc_prop_ft
    mov x2, 1
    str x2, [sp, 224]
    str x9, [sp, 288]
    adr x2, d_s_ct_sconf
    str x2, [sp, 232]

.cc_prop_ft:
    ldr x1, [sp, 256]
    cbz x1, .cc_wl
    ldr x9, [sp, 280]
    add x9, x9, 1
    cmp x9, x22
    b.ge .cc_wl
    ldr x0, [sp, 128]
    mov x2, advise.CS_SIZE
    madd x0, x9, x2, x0
    add x1, sp, 296
    str x9, [sp, 48]
    bl cstate_merge
    ldr x9, [sp, 48]
    cbz x0, .cc_pft_conf
    ldr x4, [sp, 136]
    ldr x5, [sp, 152]
    str x9, [x4, x5, lsl 3]
    add x5, x5, 1
    ldr x6, [sp, 160]
    cmp x5, x6
    csel x5, xzr, x5, eq
    str x5, [sp, 152]
.cc_pft_conf:
    cbz x1, .cc_wl
    ldr x2, [sp, 224]
    cbnz x2, .cc_wl
    mov x2, 1
    str x2, [sp, 224]
    str x9, [sp, 288]
    adr x2, d_s_ct_sconf
    str x2, [sp, 232]
    b .cc_wl

    // ---- Evaluate Contract Result ----
.cc_wl_done:
    ldr x1, [sp, 248]
    cmp x1, 8192
    b.lt .cc_chk_nr
    ldr x2, [sp, 224]
    cbnz x2, .cc_chk_nr
    mov x2, 1
    str x2, [sp, 224]
    adr x2, d_s_ct_steps
    str x2, [sp, 232]

.cc_chk_nr:
    ldr x3, [x25, kyogre.CT_FLAGS]
    tst x3, kyogre.CT_FLG_NORETURN
    b.eq .cc_eval
    ldr x4, [sp, 200]
    cbnz x4, .cc_eval
    // Accumulate visited states for noreturn
    ldr x5, [sp, 128]
    mov x6, 0
    ldr x7, [sp, 168]
    ldr x8, [sp, 176]
    ldr x9, [sp, 184]
.cc_nr_lp:
    cmp x6, x22
    b.ge .cc_nr_dn
    mov x10, advise.CS_SIZE
    madd x11, x6, x10, x5
    ldr x12, [x11, advise.CS_VISITED]
    cbz x12, .cc_nr_nx
    ldr x13, [x11, advise.CS_MREGS]
    orr x7, x7, x13
    ldr x13, [x11, advise.CS_MVECS]
    orr x8, x8, x13
    ldr x13, [x11, advise.CS_MFLAGS]
    orr x9, x9, x13
.cc_nr_nx:
    add x6, x6, 1
    b .cc_nr_lp
.cc_nr_dn:
    str x7, [sp, 168]
    str x8, [sp, 176]
    str x9, [sp, 184]

.cc_eval:
    // Compute permitted masks & violations
    ldr x1, [x25, kyogre.CT_OUT_MASK]
    ldr x2, [x25, kyogre.CT_CLOB_MASK]
    orr x9, x1, x2              // permitted_regs
    ldr x1, [x25, kyogre.CT_OUT_VEC]
    ldr x2, [x25, kyogre.CT_CLOB_VEC]
    orr x10, x1, x2             // permitted_vecs
    ldr x11, [x25, kyogre.CT_FLAGS]

    ldr x12, [sp, 168]          // actual_regs
    ldr x13, [sp, 176]          // actual_vecs
    ldr x14, [sp, 184]          // actual_flags
    bic x1, x12, x9             // bad_regs
    bic x2, x13, x10            // bad_vecs
    tst x11, kyogre.CT_FLG_CLOB_FLAGS
    csel x3, xzr, x14, ne       // bad_flags
    mov x4, 0                   // bad_stack_max
    tst x11, kyogre.CT_FLG_HAS_SMAX
    b.eq .cc_ev_v
    ldr x5, [sp, 192]
    ldr x6, [x25, kyogre.CT_STACK_MAX]
    cmp x5, x6
    cset x4, hi
.cc_ev_v:
    ldr x5, [sp, 208]           // net_mismatch
    ldr x6, [sp, 240]           // ret_in_noreturn
    stp x9, x10, [sp, 48]       // save permitted_regs, permitted_vecs
    stp x1, x2, [sp, 64]        // save bad_regs, bad_vecs
    stp x3, x4, [sp, 80]        // save bad_flags, bad_stack_max
    orr x7, x1, x2
    orr x7, x7, x3
    orr x7, x7, x4
    orr x7, x7, x5
    orr x7, x7, x6
    ldr x8, [sp, 224]           // value errors are secondary to unresolved proof
    cbnz x8, .cc_unresolved_value
    ldr x8, [sp, 904]
    orr x7, x7, x8
.cc_unresolved_value:
    cbnz x7, .cc_violated

    // Check UNPROVEN
    ldr x7, [sp, 224]
    cbnz x7, .cc_unproven
    tst x11, kyogre.CT_FLG_NORETURN
    b.ne .cc_proven
    ldr x7, [sp, 200]
    cbz x7, .cc_unproven

.cc_proven:
    bl advise.sb_begin
    mov x26, x0
    adr x0, d_s_ct_p1
    bl advise.sb_cstr
    ldr x0, [sp, 168]
    ldr x1, [sp, 176]
    ldr x2, [sp, 184]
    bl advise.sb_reg_mask
    adr x0, d_s_ct_p2
    bl advise.sb_cstr
    ldp x0, x1, [sp, 48]
    ldr x2, [x25, kyogre.CT_FLAGS]
    and x2, x2, kyogre.CT_FLG_CLOB_FLAGS
    bl advise.sb_reg_mask
    adr x0, d_s_ct_p3
    bl advise.sb_cstr
    ldr x0, [sp, 192]
    bl advise.sb_u64
    adr x0, d_s_ct_p4
    bl advise.sb_cstr
    ldr x0, [sp, 216]
    bl advise.sb_i64
    mov x0, x26
    bl advise.sb_end
    mov x27, x0
    ldr x0, [x25, kyogre.CT_MOD]
    bl core.mod_ptr
    ldr x2, [x0, kyogre.MOD_NAME]
    mov x0, x19
    adr x1, s_st_prov
    ldr x3, [x25, kyogre.CT_NAME]
    ldr x4, [x25, kyogre.CT_FILE]
    ldr x5, [x25, kyogre.CT_LINE]
    mov x6, x27
    bl print_contract_line
    b .cc_next

.cc_violated:
    bl advise.sb_begin
    mov x26, x0
    mov x27, 0                  // has_part
    ldp x1, x2, [sp, 64]        // bad_regs, bad_vecs
    orr x3, x1, x2
    cbz x3, .cc_v_flg
    adr x0, d_s_ct_vreg1
    bl advise.sb_cstr
    ldp x0, x1, [sp, 64]
    mov x2, 0
    bl advise.sb_reg_mask
    mov w0, ')'
    bl advise.sb_ch
    mov x27, 1
.cc_v_flg:
    ldp x3, x4, [sp, 80]
    cbz x3, .cc_v_smax
    cbz x27, .cc_vf_nc
    adr x0, d_s_semi
    bl advise.sb_cstr
.cc_vf_nc:
    adr x0, d_s_ct_vflg
    bl advise.sb_cstr
    mov x27, 1
.cc_v_smax:
    ldp x3, x4, [sp, 80]
    cbz x4, .cc_v_snet
    cbz x27, .cc_vs_nc
    adr x0, d_s_semi
    bl advise.sb_cstr
.cc_vs_nc:
    adr x0, d_s_ct_vsm1
    bl advise.sb_cstr
    ldr x0, [sp, 192]
    bl advise.sb_u64
    adr x0, d_s_ct_vsm2
    bl advise.sb_cstr
    ldr x0, [x25, kyogre.CT_STACK_MAX]
    bl advise.sb_u64
    mov x27, 1
.cc_v_snet:
    ldr x5, [sp, 208]
    cbz x5, .cc_v_nr
    cbz x27, .cc_vn_nc
    adr x0, d_s_semi
    bl advise.sb_cstr
.cc_vn_nc:
    adr x0, d_s_ct_vsn1
    bl advise.sb_cstr
    ldr x0, [sp, 216]
    bl advise.sb_i64
    adr x0, d_s_ct_vsn2
    bl advise.sb_cstr
    ldr x0, [sp, 272]
    bl advise.sb_i64
    mov x27, 1
.cc_v_nr:
    ldr x6, [sp, 240]
    cbz x6, .cc_v_fin
    cbz x27, .cc_vnr_nc
    adr x0, d_s_semi
    bl advise.sb_cstr
.cc_vnr_nc:
    adr x0, d_s_ct_vnr
    bl advise.sb_cstr
.cc_v_fin:
    ldr x6, [sp, 904]
    cbz x6, .cc_v_real_fin
    cbz x27, .cc_vv_nc
    adr x0, d_s_semi
    bl advise.sb_cstr
.cc_vv_nc:
    cmp x6, 1
    b.ne .cc_vv_call
    adr x0, d_s_ct_read_unspec
    b .cc_vv_emit
.cc_vv_call:
    cmp x6, 2
    b.ne .cc_vv_output
    adr x0, d_s_ct_call_input
    b .cc_vv_emit
.cc_vv_output:
    adr x0, d_s_ct_output_missing
.cc_vv_emit:
    bl advise.sb_cstr
.cc_v_real_fin:
    mov x0, x26
    bl advise.sb_end
    mov x27, x0                 // det
    ldr x0, [x25, kyogre.CT_MOD]
    bl core.mod_ptr
    ldr x26, [x0, kyogre.MOD_NAME]
    mov x0, x19
    adr x1, s_st_viol
    mov x2, x26
    ldr x3, [x25, kyogre.CT_NAME]
    ldr x4, [x25, kyogre.CT_FILE]
    ldr x5, [x25, kyogre.CT_LINE]
    mov x6, x27
    bl print_contract_line

    // Emit contract-violation finding unless hidden/suppressed
    adr x0, d_r_cviol
    bl advise.is_rule_hidden
    cbnz x0, .cc_next
    ldr x0, [x25, kyogre.CT_FILE]
    ldr x1, [x25, kyogre.CT_LINE]
    adr x2, d_r_cviol
    bl advise.is_suppressed_at
    cbnz x0, .cc_next

    bl advise.sb_begin
    str x0, [sp, 16]
    adr x0, d_s_cv_m1
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_cstr
    mov w0, '.'
    bl advise.sb_ch
    ldr x0, [x25, kyogre.CT_NAME]
    bl advise.sb_cstr
    adr x0, d_s_cv_m2
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_cstr
    mov w0, '.'
    bl advise.sb_ch
    ldr x0, [sp, 16]
    bl advise.sb_end
    str x0, [sp, 16]            // msg

    bl advise.sb_begin
    str x0, [sp, 24]
    ldr x0, [sp, 168]
    ldr x1, [sp, 176]
    ldr x2, [sp, 184]
    bl advise.sb_reg_mask
    ldr x0, [sp, 24]
    bl advise.sb_end
    str x0, [sp, 24]            // act

    bl advise.sb_begin
    str x0, [sp, 32]
    ldp x0, x1, [sp, 48]
    ldr x2, [x25, kyogre.CT_FLAGS]
    and x2, x2, kyogre.CT_FLG_CLOB_FLAGS
    bl advise.sb_reg_mask
    ldr x0, [sp, 32]
    bl advise.sb_end
    str x0, [sp, 32]            // can

    adr x0, d_s_cv_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cviol
    ldr x2, [x25, kyogre.CT_FILE]
    ldr x3, [x25, kyogre.CT_LINE]
    ldr x4, [sp, 16 + 16]
    ldr x5, [sp, 24 + 16]
    ldr x6, [sp, 32 + 16]
    mov x7, x27
    bl advise.push_finding
    add sp, sp, 16
    b .cc_next

.cc_unproven:
    ldr x7, [sp, 224]
    ldr x27, [sp, 232]
    adr x8, d_s_ct_noret
    cbnz x7, .cc_unp_have
    mov x27, x8
.cc_unp_have:
    ldr x0, [x25, kyogre.CT_MOD]
    bl core.mod_ptr
    ldr x26, [x0, kyogre.MOD_NAME]
    mov x0, x19
    adr x1, s_st_unpr
    mov x2, x26
    ldr x3, [x25, kyogre.CT_NAME]
    ldr x4, [x25, kyogre.CT_FILE]
    ldr x5, [x25, kyogre.CT_LINE]
    mov x6, x27
    bl print_contract_line

    adr x0, d_r_cunpr
    bl advise.is_rule_hidden
    cbnz x0, .cc_next
    ldr x0, [x25, kyogre.CT_FILE]
    ldr x1, [x25, kyogre.CT_LINE]
    adr x2, d_r_cunpr
    bl advise.is_suppressed_at
    cbnz x0, .cc_next

    bl advise.sb_begin
    str x0, [sp, 16]
    adr x0, d_s_cu_m1
    bl advise.sb_cstr
    mov x0, x26
    bl advise.sb_cstr
    mov w0, '.'
    bl advise.sb_ch
    ldr x0, [x25, kyogre.CT_NAME]
    bl advise.sb_cstr
    adr x0, d_s_cv_m2
    bl advise.sb_cstr
    mov x0, x27
    bl advise.sb_cstr
    mov w0, '.'
    bl advise.sb_ch
    ldr x0, [sp, 16]
    bl advise.sb_end
    str x0, [sp, 16]

    adr x0, d_s_cu_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cunpr
    ldr x2, [x25, kyogre.CT_FILE]
    ldr x3, [x25, kyogre.CT_LINE]
    ldr x4, [sp, 16 + 16]
    mov x5, x27
    adr x6, d_s_cu_can
    mov x7, x27
    bl advise.push_finding
    add sp, sp, 16

.cc_next:
    ldr x1, [sp, 96]
    add x1, x1, 1
    str x1, [sp, 96]
    b .cc_outer

.cc_done:
    add sp, sp, 912
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

align 8
d_ca_flg_tbl:
    qword advise.m_cmp, advise.m_cmn, advise.m_tst, advise.m_adds, advise.m_subs, advise.m_ands, advise.m_negs
    qword d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe, 0
d_ca_nodst_tbl:
    qword advise.m_cmp, advise.m_cmn, advise.m_tst, d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe
    qword advise.m_nop, d_cm_dmb, d_cm_dsb, d_cm_isb, advise.m_stp, d_cm_stnp, 0
d_cx_noflg_tbl:
    qword advise.m_mov, advise.xm_movzx, advise.xm_movsx, advise.xm_movsxd, advise.xm_lea, advise.m_nop, d_xm_bswap, 0
d_cx_nodst_tbl:
    qword advise.m_cmp, advise.xm_test, advise.m_nop, d_xm_cld, d_xm_std, 0

d_cm_svc:   byte "svc",0
d_cm_br:    byte "br",0
d_cm_blr:   byte "blr",0
d_cm_ld1:   byte "ld1",0
d_cm_st1:   byte "st1",0
d_cm_ccmp:  byte "ccmp",0
d_cm_fcmp:  byte "fcmp",0
d_cm_fcmpe: byte "fcmpe",0
d_cm_dmb:   byte "dmb",0
d_cm_dsb:   byte "dsb",0
d_cm_isb:   byte "isb",0
d_cm_stnp:  byte "stnp",0
d_cm_ldnp:  byte "ldnp",0
d_xm_syscall:    byte "syscall",0
d_xm_movsb:      byte "movsb",0
d_xm_stosb:      byte "stosb",0
d_xm_cpuid:      byte "cpuid",0
d_xm_xgetbv:     byte "xgetbv",0
d_xm_div:        byte "div",0
d_xm_idiv:       byte "idiv",0
d_xm_xchg:       byte "xchg",0
d_xm_movdqu:     byte "movdqu",0
d_xm_movdqa:     byte "movdqa",0
d_xm_movups:     byte "movups",0
d_xm_movaps:     byte "movaps",0
d_xm_ucomiss:    byte "ucomiss",0
d_xm_ucomisd:    byte "ucomisd",0
d_xm_comiss:     byte "comiss",0
d_xm_comisd:     byte "comisd",0
xm_ptest:      byte "ptest",0
d_xm_vzeroall:   byte "vzeroall",0
d_xm_vzeroupper: byte "vzeroupper",0
d_xm_bswap:      byte "bswap",0
d_xm_cld:        byte "cld",0
d_xm_std:        byte "std",0

d_r_cviol:   byte "contract-violation", 0
d_r_cunpr:   byte "contract-unproven", 0
d_s_empty:   byte "", 0
d_s_semi:    byte "; ", 0
d_s_ct_unpl1: byte "contract target label '", 0
d_s_ct_unpl2: byte "' is not placed in the assembled image", 0
d_s_ct_data:  byte "control flow falls into non-instruction data/padding", 0
d_s_ct_indir: byte "indirect control transfer cannot be statically verified", 0
d_s_ct_uncon: byte "calls uncontracted routine", 0
d_s_ct_unres: byte "unresolvable branch target", 0
d_s_ct_dynsp: byte "dynamic stack pointer adjustment", 0
d_s_ct_ncsp:  byte "non-constant stack offset", 0
d_s_ct_sconf: byte "inconsistent stack depth at control-flow merge", 0
d_s_ct_steps: byte "analysis step limit reached", 0
d_s_ct_noret: byte "no reachable `ret` observed along modeled paths", 0
d_s_ct_p1:    byte "actual clobbers {", 0
d_s_ct_p2:    byte "} subset of permitted {", 0
d_s_ct_p3:    byte "}; stack peak=", 0
d_s_ct_p4:    byte ", net=", 0
d_s_ct_vreg1: byte "unpermitted register clobber (", 0
d_s_ct_vflg:  byte "unpermitted flags clobber", 0
d_s_ct_vsm1:  byte "peak stack ", 0
d_s_ct_vsm2:  byte " exceeds stack_max ", 0
d_s_ct_vsn1:  byte "net stack displacement ", 0
d_s_ct_vsn2:  byte " != expected ", 0
d_s_ct_vnr:   byte "noreturn routine reaches `ret`", 0
d_s_ct_read_unspec: byte "meaningful read of undefined or unspecified register", 0
d_s_ct_call_input: byte "call reads an unavailable contract input", 0
d_s_ct_output_missing: byte "contract output lacks a defined or preserved value on return", 0
d_s_cv_m1:    byte "Contract VIOLATED for `", 0
d_s_cu_m1:    byte "Contract UNPROVEN for `", 0
d_s_cv_m2:    byte "`: ", 0
d_s_cv_cs:    byte "contract verification: VIOLATED (0 bytes emitted)", 0
d_s_cu_cs:    byte "contract verification: UNPROVEN (distinct from PROVEN and VIOLATED)", 0
d_s_cu_can:   byte "add contracts to direct callees or simplify dynamic stack/indirect transfers", 0

