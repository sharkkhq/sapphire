// Sapphire Assembler Core — Contracts, ABI Register Roles/Constants & PE32+ dll_import

// ============================================================================
// Machine-Checkable Contract Declaration Parser (0-byte advisory directive)
// ============================================================================

align 4
// parse_contract_reg_num(x0=name) -> x0=ok(1/0), x1=reg_num, x2=is_vec(1/0)
parse_contract_reg_num:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x3, [x28, sapphire.ST_ARCH]
    cmp x3, sapphire.ARCH_AARCH64
    b.ne .pcr_x86
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X
    b.eq .pcr_a_gp
    cmp x0, a64_enc.RCLS_W
    b.eq .pcr_a_gp
    cmp x0, a64_enc.RCLS_B
    b.lt .pcr_fail
    cmp x0, a64_enc.RCLS_V
    b.gt .pcr_fail
    cmp x1, 32
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 1
    b .pcr_ret
.pcr_a_gp:
    cmp x1, 31
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 0
    b .pcr_ret
.pcr_x86:
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP8
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP16
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP32
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP64
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_XMM
    b.eq .pcr_x_vec
    cmp x0, x86_enc.XR_YMM
    b.ne .pcr_fail
.pcr_x_vec:
    cmp x1, 16
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 1
    b .pcr_ret
.pcr_x_gp:
    cmp x1, 16
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 0
    b .pcr_ret
.pcr_fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.pcr_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
// parse_contract_reg_list(x0=allow_flags, x1=toks, x2=ntoks, x3=pos_ptr, x4=file, x5=line, x6=gp_ptr, x7=vec_ptr) -> x0=flags_seen(0/1)
parse_contract_reg_list:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // x6=gp_ptr at [sp,88]
    str x7, [sp, 96]            // x7=vec_ptr at [sp,96]

    mov x19, x0                 // allow_flags
    mov x20, x1                 // toks
    mov x21, x2                 // ntoks
    mov x22, x3                 // pos_ptr
    mov x23, x4                 // file
    mov x24, x5                 // line
    mov x27, 0                  // flags_seen = 0

    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_err
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pcrl_err
    ldr x26, [x0, sapphire.TK_TEXT]
    mov x0, x26
    adr x1, pc_none
    bl sys.strcaseeq
    cbz x0, .pcrl_loop
    add x25, x25, 1
    str x25, [x22]
    b .pcrl_ret

.pcrl_loop:
    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_err
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pcrl_err
    ldr x26, [x0, sapphire.TK_TEXT]
    add x25, x25, 1
    str x25, [x22]

    cbz x19, .pcrl_reg
    mov x0, x26
    adr x1, pc_flags
    bl sys.strcaseeq
    cbz x0, .pcrl_reg
    mov x27, 1
    b .pcrl_comma

.pcrl_reg:
    // Check abi.<role> when active ABI is set
    mov x0, x26
    adr x1, pc_abi_ns
    bl sys.streq
    cbz x0, .pcrl_phys
    ldr x25, [x22]
    add x4, x25, 1
    cmp x4, x21
    b.ge .pcrl_phys
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_DOT
    b.ne .pcrl_phys
    mov x0, x20
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .pcrl_err
    ldr x0, [x0, sapphire.TK_TEXT]
    add x25, x25, 2
    str x25, [x22]
    bl abi_resolve_role
    cbz x0, .pcrl_err
    cmp x0, 4                   // abi.lr no-op on x86-64
    b.eq .pcrl_comma
    cmp x0, 3                   // mask (x1=gp_mask, x2=vec_mask, x3=flags_bit)
    b.eq .pcrl_abi_mask
    // Single GP (x0==1) or Vec (x0==2) register in x1
    mov x11, 1
    lsl x11, x11, x1
    cmp x0, 2
    b.eq .pcrl_abi_vec
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x11
    str x8, [x6]
    b .pcrl_comma
.pcrl_abi_vec:
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x11
    str x8, [x7]
    b .pcrl_comma
.pcrl_abi_mask:
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x1
    str x8, [x6]
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x2
    str x8, [x7]
    cbz x3, .pcrl_comma
    cbz x19, .pcrl_comma        // flags bit only set when allow_flags=1 (clobbers)
    mov x27, 1
    b .pcrl_comma

.pcrl_phys:
    // Check declared pin name first
    mov x0, x26
    bl pin_find
    cbz x0, .pcrl_phys_raw
    bl pin_active_reg
    cmp x0, 0
    b.lt .pcrl_pin_unmap
    mov x11, 1
    lsl x11, x11, x0
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x11
    str x8, [x6]
    b .pcrl_comma
.pcrl_pin_unmap:
    mov x0, x23
    mov x1, x24
    mov x2, x26
    bl err_pin_unmapped
    b .pcrl_ret
.pcrl_phys_raw:
    mov x0, x26
    bl parse_contract_reg_num
    cbz x0, .pcrl_err
    mov x9, x1                  // r0
    mov x10, x2                 // v0
    stp x9, x10, [sp, -16]!

    // Check optional range: TOK_DOT + TOK_DOT_IDENT
    ldr x25, [x22]
    add x4, x25, 1
    cmp x4, x21
    b.ge .pcrl_single
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_DOT
    b.ne .pcrl_single
    mov x0, x20
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_DOT_IDENT
    b.ne .pcrl_single
    ldr x0, [x0, sapphire.TK_TEXT]
    add x0, x0, 1               // skip leading '.'
    bl parse_contract_reg_num
    cbz x0, .pcrl_err_pop
    ldp x9, x10, [sp], 16
    cmp x2, x10
    b.ne .pcrl_err
    cmp x1, x9
    b.lt .pcrl_err
    add x25, x25, 2
    str x25, [x22]
    // Set bits r0..r1
    ldr x6, [sp, 88]
    ldr x7, [sp, 96]
    cbnz x10, .pcrl_r_vec
    ldr x8, [x6]
    b .pcrl_r_lp
.pcrl_r_vec:
    ldr x8, [x7]
.pcrl_r_lp:
    cmp x9, x1
    b.gt .pcrl_r_st
    mov x11, 1
    lsl x11, x11, x9
    orr x8, x8, x11
    add x9, x9, 1
    b .pcrl_r_lp
.pcrl_r_st:
    cbnz x10, .pcrl_r_stv
    str x8, [x6]
    b .pcrl_comma
.pcrl_r_stv:
    str x8, [x7]
    b .pcrl_comma

.pcrl_single:
    ldp x9, x10, [sp], 16
    mov x11, 1
    lsl x11, x11, x9
    cbnz x10, .pcrl_s_vec
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x11
    str x8, [x6]
    b .pcrl_comma
.pcrl_s_vec:
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x11
    str x8, [x7]

.pcrl_comma:
    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_ret
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pcrl_ret
    add x25, x25, 1
    str x25, [x22]
    b .pcrl_loop

.pcrl_err_pop:
    add sp, sp, 16
.pcrl_err:
    mov x0, x23
    mov x1, x24
    adr x2, m_pc_reg
    bl sys.diag_err
.pcrl_ret:
    mov x0, x27
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

align 4
// parse_contract_decl(x0=mod_idx, x1=cur_scope, x2=toks, x3=ntoks, x4=pos_ptr, x5=file, x6=line)
parse_contract_decl:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // x6=kw_line at [sp,88]

    mov x19, x0                 // mod_idx
    mov x20, x1                 // cur_scope
    mov x21, x2                 // toks
    mov x22, x3                 // ntoks
    mov x23, x4                 // pos_ptr
    mov x24, x5                 // file

    // Expect routine label name
    ldr x25, [x23]
    cmp x25, x22
    b.ge .pcd_bad_name
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pcd_bad_name
    ldr x26, [x0, sapphire.TK_TEXT]
    ldr x4, [x0, sapphire.TK_LINE]
    str x4, [sp, 96]            // contract decl line
    add x25, x25, 1
    str x25, [x23]
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl core.expect_eol

    // Allocate ContractDecl slot in ST_CONTRACTS
    ldr x1, [x28, sapphire.ST_CONTRACTS]
    cbnz x1, .pcd_have_arr
    movz x0, (2048 * sapphire.CT_SIZE) & 0xffff
    movk x0, ((2048 * sapphire.CT_SIZE) >> 16) & 0xffff, lsl 16
    bl sys.alloc
    mov x1, x0
    str x1, [x28, sapphire.ST_CONTRACTS]
.pcd_have_arr:
    ldr x2, [x28, sapphire.ST_CONTRACT_LEN]
    cmp x2, 2048
    b.ge .pcd_skip_rest
    mov x3, sapphire.CT_SIZE
    madd x27, x2, x3, x1        // x27 = ContractDecl*
    str x19, [x27, sapphire.CT_MOD]
    str x26, [x27, sapphire.CT_NAME]
    str x24, [x27, sapphire.CT_FILE]
    ldr x4, [sp, 96]
    str x4, [x27, sapphire.CT_LINE]

.pcd_lp:
    ldr x25, [x23]
    cmp x25, x22
    b.ge .pcd_eof
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0
    ldr x4, [x26, sapphire.TK_KIND]
    cbz x4, .pcd_eof
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .pcd_tok
    add x25, x25, 1
    str x25, [x23]
    b .pcd_lp
.pcd_tok:
    cmp x4, sapphire.TOK_IDENT
    b.ne .pcd_bad_clause
    ldr x9, [x26, sapphire.TK_TEXT]
    // Check 'end'
    mov x0, x9
    adr x1, .pc_end
    bl sys.streq
    cbnz x0, .pcd_close

    // Advance past clause keyword
    add x25, x25, 1
    str x25, [x23]

    mov x0, x9
    adr x1, .pc_inputs
    bl sys.strcaseeq
    cbnz x0, .pcd_inputs

    mov x0, x9
    adr x1, .pc_outputs
    bl sys.strcaseeq
    cbnz x0, .pcd_outputs

    mov x0, x9
    adr x1, .pc_clobbers
    bl sys.strcaseeq
    cbnz x0, .pcd_clobbers

    mov x0, x9
    adr x1, .pc_stack_max
    bl sys.strcaseeq
    cbnz x0, .pcd_smax

    mov x0, x9
    adr x1, .pc_stack_net
    bl sys.strcaseeq
    cbnz x0, .pcd_snet

    mov x0, x9
    adr x1, .pc_noreturn
    bl sys.strcaseeq
    cbnz x0, .pcd_noret

    mov x0, x9
    adr x1, .pc_callback
    bl sys.strcaseeq
    cbnz x0, .pcd_callback

.pcd_bad_clause:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_pc_clause
    bl sys.diag_err
.pcd_skip_ln:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl core.skip_eol
    b .pcd_lp

.pcd_inputs:
    mov x0, 0
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    add x6, x27, sapphire.CT_IN_MASK
    add x7, x27, sapphire.CT_IN_VEC
    bl parse_contract_reg_list
    b .pcd_eol

.pcd_outputs:
    mov x0, 0
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    add x6, x27, sapphire.CT_OUT_MASK
    add x7, x27, sapphire.CT_OUT_VEC
    bl parse_contract_reg_list
    b .pcd_eol

.pcd_clobbers:
    mov x0, 1
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    add x6, x27, sapphire.CT_CLOB_MASK
    add x7, x27, sapphire.CT_CLOB_VEC
    bl parse_contract_reg_list
    cbz x0, .pcd_eol
    ldr x4, [x27, sapphire.CT_FLAGS]
    orr x4, x4, sapphire.CT_FLG_CLOB_FLAGS
    str x4, [x27, sapphire.CT_FLAGS]
    b .pcd_eol

.pcd_smax:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expr.parse
    cbz x0, .pcd_eol
    mov x1, x19
    mov x2, x20
    bl core.eval_layout_int
    cbz x2, .pcd_eol
    str x0, [x27, sapphire.CT_STACK_MAX]
    ldr x4, [x27, sapphire.CT_FLAGS]
    orr x4, x4, sapphire.CT_FLG_HAS_SMAX
    str x4, [x27, sapphire.CT_FLAGS]
    b .pcd_eol

.pcd_snet:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expr.parse
    cbz x0, .pcd_eol
    mov x1, x19
    mov x2, x20
    bl core.eval_layout_int
    cbz x2, .pcd_eol
    str x0, [x27, sapphire.CT_STACK_NET]
    ldr x4, [x27, sapphire.CT_FLAGS]
    orr x4, x4, sapphire.CT_FLG_HAS_SNET
    str x4, [x27, sapphire.CT_FLAGS]
    b .pcd_eol

.pcd_noret:
    ldr x4, [x27, sapphire.CT_FLAGS]
    orr x4, x4, sapphire.CT_FLG_NORETURN
    str x4, [x27, sapphire.CT_FLAGS]
    b .pcd_eol

.pcd_callback:
    ldr x4, [x27, sapphire.CT_FLAGS]
    orr x4, x4, sapphire.CT_FLG_CALLBACK
    str x4, [x27, sapphire.CT_FLAGS]

.pcd_eol:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl core.expect_eol
    b .pcd_lp

.pcd_close:
    add x25, x25, 1
    str x25, [x23]
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl core.expect_eol
    ldr x2, [x28, sapphire.ST_CONTRACT_LEN]
    add x2, x2, 1
    str x2, [x28, sapphire.ST_CONTRACT_LEN]
    b .pcd_ret

.pcd_skip_rest:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl core.skip_eol
    b .pcd_ret

.pcd_bad_name:
    mov x0, x24
    ldr x1, [sp, 88]
    adr x2, .m_pc_name
    bl sys.diag_err
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl core.skip_eol
    b .pcd_ret

.pcd_eof:
    mov x0, x24
    ldr x1, [sp, 88]
    adr x2, .m_pc_eof
    bl sys.diag_err

.pcd_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.pc_end:       byte "end", 0
.pc_inputs:    byte "inputs", 0
.pc_outputs:   byte "outputs", 0
.pc_clobbers:  byte "clobbers", 0
.pc_stack_max: byte "stack_max", 0
.pc_stack_net: byte "stack_net", 0
.pc_noreturn:  byte "noreturn", 0
.pc_callback:  byte "callback", 0
.m_pc_name:    byte "expected routine label name after 'contract'", 0
.m_pc_clause:  byte "unknown clause in 'contract' block", 0
.m_pc_eof:     byte "unterminated 'contract' block before EOF", 0
pc_none:       byte "none", 0
pc_flags:      byte "flags", 0
pc_abi_ns:     byte "abi", 0
m_pc_reg:      byte "invalid register or register range in contract clause", 0

align 4
// abi_lookup_const(x0=member_name) -> x0=val, x1=found(1/0)
// Purely assembly-time ABI profile constants (0 bytes emitted).
abi_lookup_const:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // member_name
    ldr x20, [x28, sapphire.ST_ABI]
    cbz x20, .alc_no

    mov x0, x19
    adr x1, .ac_shadow
    bl sys.strcaseeq
    cbnz x0, .alc_shadow

    mov x0, x19
    adr x1, .ac_salign
    bl sys.strcaseeq
    cbnz x0, .alc_16

    mov x0, x19
    adr x1, .ac_ptrsz
    bl sys.strcaseeq
    cbnz x0, .alc_8

    mov x0, x19
    adr x1, .ac_longsz
    bl sys.strcaseeq
    cbnz x0, .alc_longsz

    mov x0, x19
    adr x1, .ac_intargs
    bl sys.strcaseeq
    cbnz x0, .alc_intargs

    mov x0, x19
    adr x1, .ac_fpargs
    bl sys.strcaseeq
    cbnz x0, .alc_fpargs

    mov x0, x19
    adr x1, .ac_redzone
    bl sys.strcaseeq
    cbnz x0, .alc_redzone

    mov x0, x19
    adr x1, .ac_iswin
    bl sys.strcaseeq
    cbnz x0, .alc_iswin

    mov x0, x19
    adr x1, .ac_islp64
    bl sys.strcaseeq
    cbnz x0, .alc_islp64

.alc_no:
    mov x0, 0
    mov x1, 0
    b .alc_ret

.alc_shadow:
    mov x0, 0
    cmp x20, sapphire.ABI_WIN64_X64
    mov x2, 32
    csel x0, x2, x0, eq
    mov x1, 1
    b .alc_ret
.alc_16:
    mov x0, 16
    mov x1, 1
    b .alc_ret
.alc_8:
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_longsz:
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .alc_4
    cmp x20, sapphire.ABI_WIN64_A64
    b.eq .alc_4
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_4:
    mov x0, 4
    mov x1, 1
    b .alc_ret
.alc_intargs:
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .alc_4
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .alc_6
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .alc_6
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_6:
    mov x0, 6
    mov x1, 1
    b .alc_ret
.alc_fpargs:
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .alc_4
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_redzone:
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .alc_128
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .alc_128
    cmp x20, sapphire.ABI_DARWIN_A64
    b.eq .alc_128
    mov x0, 0
    mov x1, 1
    b .alc_ret
.alc_128:
    mov x0, 128
    mov x1, 1
    b .alc_ret
.alc_iswin:
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .alc_1
    cmp x20, sapphire.ABI_WIN64_A64
    b.eq .alc_1
    mov x0, 0
    mov x1, 1
    b .alc_ret
.alc_islp64:
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .alc_0
    cmp x20, sapphire.ABI_WIN64_A64
    b.eq .alc_0
.alc_1:
    mov x0, 1
    mov x1, 1
    b .alc_ret
.alc_0:
    mov x0, 0
    mov x1, 1
.alc_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.ac_shadow:  byte "SHADOW_SIZE", 0
.ac_salign:  byte "STACK_ALIGN", 0
.ac_ptrsz:   byte "PTR_SIZE", 0
.ac_longsz:  byte "LONG_SIZE", 0
.ac_intargs: byte "INT_ARGS", 0
.ac_fpargs:  byte "FP_ARGS", 0
.ac_redzone: byte "RED_ZONE", 0
.ac_iswin:   byte "IS_WINDOWS", 0
.ac_islp64:  byte "IS_LP64", 0

align 4
// gpu_lookup_const(x0=member_name) -> x0=val, x1=found(1/0)
// Assembly-time GPU target constants (0 bytes emitted).
gpu_lookup_const:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_GPU]
    cbz x20, .glc_no
    adr x2, .glc_tbl
.glc_lp:
    ldr x1, [x2, 0]
    cbz x1, .glc_no
    str x2, [sp, -16]!
    mov x0, x19
    bl sys.strcaseeq
    ldr x2, [sp], 16
    cbnz x0, .glc_hit
    add x2, x2, 16
    b .glc_lp
.glc_hit:
    ldr x3, [x2, 8]             // kind 0..10
    cmp x3, 10
    b.eq .glc_tid
    cmp x3, 5
    b.eq .glc_1024
    // Check family: is_amd = (x20 == 2 || x20 == 3), is_adreno = (x20 == 1)
    mov x4, 0
    cmp x20, sapphire.GPU_AMD_RDNA2
    b.eq .glc_amd1
    cmp x20, sapphire.GPU_AMD_RDNA3
    b.ne .glc_chk_k
.glc_amd1:
    mov x4, 1
.glc_chk_k:
    cmp x3, 7                   // IS_AMD
    b.eq .glc_ret_x4
    cmp x3, 8                   // IS_ADRENO
    b.eq .glc_is_adr
    cmp x3, 9                   // IS_SPIRV
    b.eq .glc_is_spv
    // Per-GPU numeric tables indexed by (x20 - 1) in 0..4 (a7xx, rdna2, rdna3, spirv10, shader_ir)
    sub x5, x20, 1
    // Table of 5x u32 per kind (0..6): SHADER_ALIGN, TEX_PITCH_ALIGN, DEPTH_ALIGN, MIN_BUF_ALIGN, WAVE_SIZE, MAX_WG, TEX_SLOT_BYTES
    mov x6, 20
    adr x7, .glc_vals
    madd x7, x3, x6, x7
    ldr w0, [x7, x5, lsl 2]
    mov x1, 1
    b .glc_ret
.glc_tid:
    mov x0, x20
    mov x1, 1
    b .glc_ret
.glc_1024:
    mov x0, 1024
    mov x1, 1
    b .glc_ret
.glc_ret_x4:
    mov x0, x4
    mov x1, 1
    b .glc_ret
.glc_is_adr:
    cmp x20, sapphire.GPU_ADRENO_A7XX
    cset x0, eq
    mov x1, 1
    b .glc_ret
.glc_is_spv:
    cmp x20, sapphire.GPU_SPIRV10
    cset x0, eq
    mov x1, 1
    b .glc_ret
.glc_no:
    mov x0, 0
    mov x1, 0
.glc_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.gc_shal:   byte "SHADER_ALIGN", 0
.gc_tpal:   byte "TEX_PITCH_ALIGN", 0
.gc_dal:    byte "DEPTH_ALIGN", 0
.gc_bal:    byte "MIN_BUF_ALIGN", 0
.gc_wave:   byte "WAVE_SIZE", 0
.gc_wg:     byte "MAX_WG_SIZE", 0
.gc_tslot:  byte "TEX_SLOT_BYTES", 0
.gc_isamd:  byte "IS_AMD", 0
.gc_isadr:  byte "IS_ADRENO", 0
.gc_isspv:  byte "IS_SPIRV", 0
.gc_tid:    byte "TARGET_ID", 0
align 8
.glc_tbl:
    qword .gc_shal, 0, .gc_tpal, 1, .gc_dal, 2, .gc_bal, 3
    qword .gc_wave, 4, .gc_wg, 5, .gc_tslot, 6
    qword .gc_isamd, 7, .gc_isadr, 8, .gc_isspv, 9, .gc_tid, 10, 0, 0
align 4
.glc_vals:
    // a7xx, rdna2, rdna3, spirv10, shader_ir
    dword 128, 256, 256, 4, 4               // 0: SHADER_ALIGN
    dword 64, 256, 256, 4, 4                // 1: TEX_PITCH_ALIGN
    dword 4096, 65536, 65536, 4096, 4096    // 2: DEPTH_ALIGN
    dword 4, 256, 256, 16, 4                // 3: MIN_BUF_ALIGN
    dword 64, 32, 32, 32, 32                // 4: WAVE_SIZE
    dword 1024, 1024, 1024, 1024, 1024      // 5: MAX_WG_SIZE
    dword 80, 48, 48, 0, 0                  // 6: TEX_SLOT_BYTES

align 4
// abi_resolve_role(x0=role_name) -> x0=kind(0=err, 1=gp_reg, 2=vec_reg, 3=mask, 4=lr_noop), x1=val1, x2=val2, x3=flags_bit
abi_resolve_role:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // role_name
    ldr x20, [x28, sapphire.ST_ABI]
    cbz x20, .arr_err

    // Special named masks / lr
    mov x0, x19
    adr x1, .ar_vol
    bl sys.strcaseeq
    cbnz x0, .arr_vol

    mov x0, x19
    adr x1, .ar_vol_gp
    bl sys.strcaseeq
    cbnz x0, .arr_vol_gp

    mov x0, x19
    adr x1, .ar_cs_gp
    bl sys.strcaseeq
    cbnz x0, .arr_cs_gp

    mov x0, x19
    adr x1, .ar_cs_vec
    bl sys.strcaseeq
    cbnz x0, .arr_cs_vec

    mov x0, x19
    adr x1, .ar_lr
    bl sys.strcaseeq
    cbnz x0, .arr_lr

    // arg0..arg7
    ldrb w2, [x19, 0]
    orr w2, w2, 32
    cmp w2, 'a'
    b.ne .arr_chk_ret
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'r'
    b.ne .arr_err
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'g'
    b.ne .arr_err
    ldrb w3, [x19, 3]
    sub w3, w3, '0'
    cmp w3, 7
    b.hi .arr_err
    ldrb w4, [x19, 4]
    cbnz w4, .arr_err
    // x3 = idx (0..7)
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_arg_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_arg_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_arg_sysv
    // AArch64: x0..x7
    mov x0, 1
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_arg_w64:
    cmp x3, 4
    b.hs .arr_err
    adr x4, .tbl_arg_w64
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_arg_sysv:
    cmp x3, 6
    b.hs .arr_err
    adr x4, .tbl_arg_sysv
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_ret:
    // ret0, ret1
    cmp w2, 'r'
    b.ne .arr_chk_f
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'e'
    b.ne .arr_err
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 3]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 4]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_ret_sysv
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_ret_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_ret_sysv
    // AArch64: x0, x1
    mov x0, 1
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_ret_w64:
    cbnz x3, .arr_err           // Win64 has only rax for scalar return
    mov x0, 1
    mov x1, 0                   // rax
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_ret_sysv:
    mov x0, 1
    mov x1, 0                   // rax
    mov x4, 2                   // rdx
    cmp x3, 0
    csel x1, x1, x4, eq
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_f:
    // farg0..farg7, fret0..fret1, fs0..fs9
    cmp w2, 'f'
    b.ne .arr_chk_s
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'a'
    b.eq .arr_farg
    cmp w2, 'r'
    b.eq .arr_fret
    cmp w2, 's'
    b.eq .arr_fs
    b .arr_err

.arr_farg:
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'r'
    b.ne .arr_err
    ldrb w2, [x19, 3]
    orr w2, w2, 32
    cmp w2, 'g'
    b.ne .arr_err
    ldrb w3, [x19, 4]
    sub w3, w3, '0'
    cmp w3, 7
    b.hi .arr_err
    ldrb w4, [x19, 5]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_WIN64_X64
    b.ne .arr_farg_ok
    cmp x3, 4
    b.hs .arr_err
.arr_farg_ok:
    mov x0, 2                   // vec_reg
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_fret:
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'e'
    b.ne .arr_err
    ldrb w2, [x19, 3]
    orr w2, w2, 32
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 4]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 5]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_WIN64_X64
    b.ne .arr_fret_ok
    cbnz x3, .arr_err
.arr_fret_ok:
    mov x0, 2
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_fs:
    ldrb w3, [x19, 2]
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .arr_err
    ldrb w4, [x19, 3]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_fs_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_err               // SysV x64 has no callee-saved XMM regs
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_err
    // AArch64: d8..d15 (0..7 -> 8..15)
    cmp x3, 8
    b.hs .arr_err
    add x1, x3, 8
    mov x0, 2
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_fs_w64:
    // Win64 x64: xmm6..xmm15 (0..9 -> 6..15)
    add x1, x3, 6
    mov x0, 2
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_s:
    // s0..s9 (callee-saved GP)
    cmp w2, 's'
    b.ne .arr_chk_t
    ldrb w3, [x19, 1]
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .arr_err
    ldrb w4, [x19, 2]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_s_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_s_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_s_sysv
    // AArch64: x19..x28
    add x1, x3, 19
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_s_w64:
    cmp x3, 8
    b.hs .arr_err
    adr x4, .tbl_s_w64
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_s_sysv:
    cmp x3, 6
    b.hs .arr_err
    adr x4, .tbl_s_sysv
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_t:
    // t0, t1 (dedicated scratch GP outside arg/ret regs)
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 1]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 2]
    cbnz w4, .arr_err
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_t_x64
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_t_x64
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_t_x64
    // AArch64: x9, x10
    add x1, x3, 9
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_t_x64:
    // x86-64: r10(10), r11(11)
    add x1, x3, 10
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_lr:
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_lr_noop
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_lr_noop
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_lr_noop
    mov x0, 1
    mov x1, 30                  // x30
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_lr_noop:
    mov x0, 4
    mov x1, 0
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_vol:
    mov x0, 3
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_vol_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_vol_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_vol_sysv
    // AArch64: GP x0..x17 (0x3FFFF), Vec v0..v7,v16..v31 (0xFFFF00FF), flags=1
    mov x1, 0x3FFFF
    movz x2, 0x00FF
    movk x2, 0xFFFF, lsl 16
    mov x3, 1
    b .arr_ret
.arr_vol_w64:
    // Win64 x64: GP rax,rcx,rdx,r8..r11 (0x0F07), Vec xmm0..xmm5 (0x003F), flags=1
    mov x1, 0x0F07
    mov x2, 0x003F
    mov x3, 1
    b .arr_ret
.arr_vol_sysv:
    // SysV/Darwin x64: GP rax,rcx,rdx,rsi,rdi,r8..r11 (0x0FC7), Vec xmm0..xmm15 (0xFFFF), flags=1
    mov x1, 0x0FC7
    mov x2, 0xFFFF
    mov x3, 1
    b .arr_ret

.arr_vol_gp:
    mov x0, 3
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_vgp_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_vgp_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_vgp_sysv
    mov x1, 0x3FFFF
    mov x2, 0
    mov x3, 1
    b .arr_ret
.arr_vgp_w64:
    mov x1, 0x0F07
    mov x2, 0
    mov x3, 1
    b .arr_ret
.arr_vgp_sysv:
    mov x1, 0x0FC7
    mov x2, 0
    mov x3, 1
    b .arr_ret

.arr_cs_gp:
    mov x0, 3
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_csgp_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_csgp_sysv
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_csgp_sysv
    // AArch64: x19..x28 = 0x1FF80000
    movz x1, 0x1FF8, lsl 16
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_csgp_w64:
    // Win64 x64: rbx(3),rbp(5),rsi(6),rdi(7),r12..r15(12..15) = 0xF0E8
    mov x1, 0xF0E8
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_csgp_sysv:
    // SysV/Darwin x64: rbx(3),rbp(5),r12..r15(12..15) = 0xF028
    mov x1, 0xF028
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_cs_vec:
    mov x0, 3
    cmp x20, sapphire.ABI_WIN64_X64
    b.eq .arr_csvec_w64
    cmp x20, sapphire.ABI_SYSV_X64
    b.eq .arr_csvec_none
    cmp x20, sapphire.ABI_DARWIN_X64
    b.eq .arr_csvec_none
    // AArch64: v8..v15 (0xFF00)
    mov x1, 0
    mov x2, 0xFF00
    mov x3, 0
    b .arr_ret
.arr_csvec_w64:
    // Win64 x64: xmm6..xmm15 (0xFFC0)
    mov x1, 0
    mov x2, 0xFFC0
    mov x3, 0
    b .arr_ret
.arr_csvec_none:
    mov x1, 0
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_err:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
.arr_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.ar_vol:      byte "volatile", 0
.ar_vol_gp:   byte "volatile_gp", 0
.ar_cs_gp:    byte "callee_saved_gp", 0
.ar_cs_vec:   byte "callee_saved_vec", 0
.ar_lr:       byte "lr", 0
.tbl_arg_sysv: byte 7, 6, 2, 1, 8, 9
.tbl_arg_w64:  byte 1, 2, 8, 9
.tbl_s_sysv:   byte 3, 5, 12, 13, 14, 15
.tbl_s_w64:    byte 3, 5, 7, 6, 12, 13, 14, 15

align 4
// parse_dll_import(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
// Declares 0-byte PE32+ import regions: <pfx>_iat, <pfx>_idt, <pfx>_rdata + iat_<fn> labels.
parse_dll_import:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    stp x2, x7, [sp, 112]       // [sp,112]=bits, [sp,120]=kw_line
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file

    // Expect: <prefix>, "<DLL>"
    ldr x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .pdi_err_hdr
    ldr x23, [x0, sapphire.TK_TEXT] // prefix
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
    b.ne .pdi_err_hdr
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_STRING
    b.ne .pdi_err_hdr
    ldr x24, [x0, sapphire.TK_TEXT] // dll_name
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    // Allocate fn_names[256] array
    mov x0, 256 * 8
    bl sys.alloc
    mov x25, x0                 // fn_names[]
    mov x26, 0                  // n_fns = 0

.pdi_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x27, x0
    ldr x9, [x27, sapphire.TK_KIND]
    cbz x9, .pdi_err_eof
    cmp x9, sapphire.TOK_NEWLINE
    b.ne .pdi_item
    add x8, x8, 1
    str x8, [x21]
    b .pdi_lp
.pdi_item:
    cmp x9, sapphire.TOK_IDENT
    b.ne .pdi_err_item
    ldr x10, [x27, sapphire.TK_TEXT]
    mov x0, x10
    adr x1, .pdi_s_end
    str x10, [sp, -16]!
    bl sys.streq
    ldr x10, [sp], 16
    cbnz x0, .pdi_close
    cmp x26, 256
    b.ge .pdi_err_item
    str x10, [x25, x26, lsl 3]
    add x26, x26, 1
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    b .pdi_lp

.pdi_close:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    // Synthesize exact PE32+ regions (<pfx>_iat, <pfx>_idt, <pfx>_rdata) into a 32 KiB arena buffer
    mov x0, 32768
    bl sys.alloc
    str x0, [sp, 128]           // buf_start
    mov x19, x0                 // cursor

    // region <pfx>_iat, align=8\n<pfx>_iat_start:\n
    mov x0, x19
    adr x1, .pdi_reg_iat
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_iat_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_iat_st
    bl frames.buf_cstr
    mov x19, x0

    // iat_<fn>: qword __hn_<pfx>_<fn>\n
    mov x27, 0
.pdi_iat_lp:
    cmp x27, x26
    b.ge .pdi_iat_end
    mov x0, x19
    adr x1, .pdi_iat_pfx
    bl frames.buf_cstr
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_iat_mid
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    mov w2, '\n'
    strb w2, [x0], 1
    mov x19, x0
    add x27, x27, 1
    b .pdi_iat_lp
.pdi_iat_end:
    mov x0, x19
    adr x1, .pdi_q0_end
    bl frames.buf_cstr

    // region <pfx>_idt, align=4\n dword __ilt_<pfx>, 0, 0, __dll_<pfx>, <pfx>_iat_start\nend\n
    adr x1, .pdi_reg_idt
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_mid
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_cm_sp
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_end
    bl frames.buf_cstr

    // region <pfx>_rdata, align=8\n__ilt_<pfx>:\n
    adr x1, .pdi_reg_rd
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_rd_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_col_nl
    bl frames.buf_cstr
    mov x19, x0

    // ILT qwords
    mov x27, 0
.pdi_ilt_lp:
    cmp x27, x26
    b.ge .pdi_ilt_end
    mov x0, x19
    adr x1, .pdi_qw_hn
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    mov w2, '\n'
    strb w2, [x0], 1
    mov x19, x0
    add x27, x27, 1
    b .pdi_ilt_lp
.pdi_ilt_end:
    mov x0, x19
    adr x1, .pdi_q0_dll
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_cstr_q
    bl frames.buf_cstr
    mov x1, x24
    bl frames.buf_cstr
    adr x1, .pdi_q_nl
    bl frames.buf_cstr
    mov x19, x0

    // Hint/Name entries: align 2\n__hn_<pfx>_<fn>: word 0\n cstr "<fn>"\n
    mov x27, 0
.pdi_hn_lp:
    cmp x27, x26
    b.ge .pdi_hn_end
    mov x0, x19
    adr x1, .pdi_hn_pfx
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_hn_mid
    bl frames.buf_cstr
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_q_nl
    bl frames.buf_cstr
    mov x19, x0
    add x27, x27, 1
    b .pdi_hn_lp
.pdi_hn_end:
    mov x0, x19
    adr x1, .pdi_end_nl
    bl frames.buf_cstr
    strb wzr, [x0]
    ldr x1, [sp, 128]           // buf_start
    sub x2, x0, x1              // buf_len
    mov x0, x22                 // file
    bl lexer.lex_source
    // Parse generated tokens into current module with is_import=1 (0 bytes emitted until explicit `emit`)
    mov x2, x0                  // toks
    mov x3, x1                  // ntoks
    ldr x0, [sp, 96]            // mod
    ldr x1, [sp, 112]           // bits
    mov x4, 0                   // is_root = 0
    mov x5, 1                   // is_import = 1
    bl core.parse_file_tokens
    b .pdi_ret

.pdi_err_hdr:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_pdi_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .pdi_ret
.pdi_err_item:
    mov x0, x22
    ldr x1, [x27, sapphire.TK_LINE]
    adr x2, .m_pdi_item
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    b .pdi_lp
.pdi_err_eof:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_pdi_eof
    bl sys.diag_err
.pdi_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
.pdi_s_end:   byte "end", 0
.pdi_reg_iat: byte "region ", 0
.pdi_iat_hdr: byte "_iat, align=8\n", 0
.pdi_iat_st:  byte "_iat_start:\n", 0
.pdi_iat_pfx: byte "iat_", 0
.pdi_iat_mid: byte ": qword __hn_", 0
.pdi_q0_end:  byte "qword 0\nend\n", 0
.pdi_reg_idt: byte "region ", 0
.pdi_idt_hdr: byte "_idt, align=4\ndword __ilt_", 0
.pdi_idt_mid: byte ", 0, 0, __dll_", 0
.pdi_cm_sp:   byte ", ", 0
.pdi_idt_end: byte "_iat_start\nend\n", 0
.pdi_reg_rd:  byte "region ", 0
.pdi_rd_hdr:  byte "_rdata, align=8\n__ilt_", 0
.pdi_col_nl:  byte ":\n", 0
.pdi_qw_hn:   byte "qword __hn_", 0
.pdi_q0_dll:  byte "qword 0\n__dll_", 0
.pdi_cstr_q:  byte ": cstr \"", 0
.pdi_q_nl:    byte "\"\n", 0
.pdi_hn_pfx:  byte "align 2\n__hn_", 0
.pdi_hn_mid:  byte ": word 0\ncstr \"", 0
.pdi_end_nl:  byte "end\n", 0
.m_pdi_hdr:   byte "malformed 'dll_import' (expected: dll_import <prefix>, \"<DLL>\")", 0
.m_pdi_item:  byte "expected function identifier inside 'dll_import' block", 0
.m_pdi_eof:   byte "unterminated 'dll_import' block before EOF", 0

// ============================================================================
// Portable Global Register Pins (`pin <name> @ <profile>:<reg>, ...`)
// ============================================================================

PIN_NAME = 0
PIN_REGS = 8        // 6 x u64 indexed by (abi - 1) * 8, -1 if unmapped
PIN_LINE = 56
PIN_SIZE = 64
MAX_PINS = 32

align 4
// abi_canon_name(x0=abi) -> x0=cstr
abi_canon_name:
    cmp x0, 1
    b.lt .acn_none
    cmp x0, 8
    b.gt .acn_none
    sub x1, x0, 1
    adr x2, .acn_tbl
    ldr x0, [x2, x1, lsl 3]
    ret
.acn_none:
    adr x0, .acn_s_none
    ret
.acn_s_none: byte "none", 0
.acn_s_1:    byte "sysv_x64", 0
.acn_s_2:    byte "win64_x64", 0
.acn_s_3:    byte "aapcs64", 0
.acn_s_4:    byte "win64_a64", 0
.acn_s_5:    byte "darwin_a64", 0
.acn_s_6:    byte "darwin_x64", 0
.acn_s_7:    byte "win32_x86", 0
.acn_s_8:    byte "sysv_x86", 0
align 8
.acn_tbl:
    qword .acn_s_1, .acn_s_2, .acn_s_3, .acn_s_4, .acn_s_5, .acn_s_6, .acn_s_7, .acn_s_8

align 4
// abi_phys_reg_name(x0=abi, x1=reg_num) -> x0=cstr
abi_phys_reg_name:
    cmp x0, sapphire.ABI_SYSV_X64
    b.eq .aprn_x64
    cmp x0, sapphire.ABI_WIN64_X64
    b.eq .aprn_x64
    cmp x0, sapphire.ABI_DARWIN_X64
    b.eq .aprn_x64
    cmp x1, 0
    b.lt .aprn_q
    cmp x1, 31
    b.ge .aprn_q
    adr x2, .aprn_a64_tbl
    ldr x0, [x2, x1, lsl 3]
    ret
.aprn_x64:
    cmp x1, 0
    b.lt .aprn_q
    cmp x1, 16
    b.ge .aprn_q
    adr x2, .aprn_x64_tbl
    ldr x0, [x2, x1, lsl 3]
    ret
.aprn_q:
    adr x0, .aprn_s_q
    ret
.aprn_s_q: byte "?", 0
.xr0:  byte "rax", 0
.xr1:  byte "rcx", 0
.xr2:  byte "rdx", 0
.xr3:  byte "rbx", 0
.xr4:  byte "rsp", 0
.xr5:  byte "rbp", 0
.xr6:  byte "rsi", 0
.xr7:  byte "rdi", 0
.xr8:  byte "r8", 0
.xr9:  byte "r9", 0
.xr10: byte "r10", 0
.xr11: byte "r11", 0
.xr12: byte "r12", 0
.xr13: byte "r13", 0
.xr14: byte "r14", 0
.xr15: byte "r15", 0
.ar0:  byte "x0", 0
.ar1:  byte "x1", 0
.ar2:  byte "x2", 0
.ar3:  byte "x3", 0
.ar4:  byte "x4", 0
.ar5:  byte "x5", 0
.ar6:  byte "x6", 0
.ar7:  byte "x7", 0
.ar8:  byte "x8", 0
.ar9:  byte "x9", 0
.ar10: byte "x10", 0
.ar11: byte "x11", 0
.ar12: byte "x12", 0
.ar13: byte "x13", 0
.ar14: byte "x14", 0
.ar15: byte "x15", 0
.ar16: byte "x16", 0
.ar17: byte "x17", 0
.ar18: byte "x18", 0
.ar19: byte "x19", 0
.ar20: byte "x20", 0
.ar21: byte "x21", 0
.ar22: byte "x22", 0
.ar23: byte "x23", 0
.ar24: byte "x24", 0
.ar25: byte "x25", 0
.ar26: byte "x26", 0
.ar27: byte "x27", 0
.ar28: byte "x28", 0
.ar29: byte "x29", 0
.ar30: byte "x30", 0
align 8
.aprn_x64_tbl:
    qword .xr0, .xr1, .xr2, .xr3, .xr4, .xr5, .xr6, .xr7
    qword .xr8, .xr9, .xr10, .xr11, .xr12, .xr13, .xr14, .xr15
.aprn_a64_tbl:
    qword .ar0, .ar1, .ar2, .ar3, .ar4, .ar5, .ar6, .ar7
    qword .ar8, .ar9, .ar10, .ar11, .ar12, .ar13, .ar14, .ar15
    qword .ar16, .ar17, .ar18, .ar19, .ar20, .ar21, .ar22, .ar23
    qword .ar24, .ar25, .ar26, .ar27, .ar28, .ar29, .ar30

align 4
// pin_buf_app(x0=cur, x1=end, x2=cstr) -> x0=new_cur
pin_buf_app:
    cbz x2, .pba_done
.pba_lp:
    cmp x0, x1
    b.ge .pba_done
    ldrb w3, [x2], 1
    cbz w3, .pba_done
    strb w3, [x0], 1
    b .pba_lp
.pba_done:
    strb wzr, [x0]
    ret

align 4
// pin_find(x0=name) -> x0=PinRec* or 0
pin_find:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_PINS]
    ldr x21, [x28, sapphire.ST_PIN_LEN]
    cbz x20, .pf_none
    mov x22, 0
.pf_lp:
    cmp x22, x21
    b.ge .pf_none
    add x0, x20, x22, lsl 6
    ldr x0, [x0, PIN_NAME]
    mov x1, x19
    bl sys.streq
    cbnz x0, .pf_hit
    add x22, x22, 1
    b .pf_lp
.pf_hit:
    add x0, x20, x22, lsl 6
    b .pf_ret
.pf_none:
    mov x0, 0
.pf_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// pin_find_by_reg(x0=abi, x1=reg_num) -> x0=PinRec* or 0
pin_find_by_reg:
    cmp x0, 1
    b.lt .pfbr_none
    cmp x0, 6
    b.gt .pfbr_none
    cmp x1, 0
    b.lt .pfbr_none
    ldr x2, [x28, sapphire.ST_PINS]
    ldr x3, [x28, sapphire.ST_PIN_LEN]
    cbz x2, .pfbr_none
    sub x4, x0, 1
    lsl x4, x4, 3
    add x4, x4, PIN_REGS
    mov x5, 0
.pfbr_lp:
    cmp x5, x3
    b.ge .pfbr_none
    add x6, x2, x5, lsl 6
    ldr x7, [x6, x4]
    cmp x7, x1
    b.eq .pfbr_hit
    add x5, x5, 1
    b .pfbr_lp
.pfbr_hit:
    mov x0, x6
    ret
.pfbr_none:
    mov x0, 0
    ret

align 4
// pin_active_reg(x0=PinRec*) -> x0=reg_num or -1
pin_active_reg:
    cbz x0, .par_none
    ldr x1, [x28, sapphire.ST_ABI]
    cmp x1, 1
    b.lt .par_none
    cmp x1, 6
    b.gt .par_none
    sub x1, x1, 1
    lsl x1, x1, 3
    add x1, x1, PIN_REGS
    ldr x0, [x0, x1]
    ret
.par_none:
    mov x0, -1
    ret

align 4
// err_pin_unmapped(x0=file, x1=line, x2=pin_name)
err_pin_unmapped:
    stp x29, x30, [sp, -240]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0                 // file
    mov x20, x1                 // line
    mov x21, x2                 // pin_name
    add x0, sp, 48
    add x1, sp, 236
    adr x2, .epu_1
    bl pin_buf_app
    add x1, sp, 236
    mov x2, x21
    bl pin_buf_app
    add x1, sp, 236
    adr x2, .epu_2
    bl pin_buf_app
    mov x21, x0
    ldr x0, [x28, sapphire.ST_ABI]
    bl abi_canon_name
    mov x2, x0
    mov x0, x21
    add x1, sp, 236
    bl pin_buf_app
    add x1, sp, 236
    adr x2, .epu_3
    bl pin_buf_app
    mov x0, x19
    mov x1, x20
    add x2, sp, 48
    bl sys.diag_err
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 240
    ret
.epu_1: byte "pin '", 0
.epu_2: byte "' has no binding for active ABI '", 0
.epu_3: byte "'", 0

align 4
// err_pin_reserved(x0=file, x1=line, x2=reg_num, x3=role_or_0, x4=pin_name)
err_pin_reserved:
    stp x29, x30, [sp, -256]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // file
    mov x20, x1                 // line
    mov x21, x2                 // reg_num
    mov x22, x3                 // role_or_0
    mov x23, x4                 // pin_name
    add x0, sp, 64
    add x1, sp, 252
    adr x2, .epr_1
    bl pin_buf_app
    mov x24, x0
    ldr x0, [x28, sapphire.ST_ABI]
    mov x1, x21
    bl abi_phys_reg_name
    mov x2, x0
    mov x0, x24
    add x1, sp, 252
    bl pin_buf_app
    mov x24, x0
    cbz x22, .epr_no_role
    add x1, sp, 252
    adr x2, .epr_role1
    bl pin_buf_app
    add x1, sp, 252
    mov x2, x22
    bl pin_buf_app
    add x1, sp, 252
    adr x2, .epr_role2
    bl pin_buf_app
    mov x24, x0
.epr_no_role:
    mov x0, x24
    add x1, sp, 252
    adr x2, .epr_2
    bl pin_buf_app
    add x1, sp, 252
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 252
    adr x2, .epr_3
    bl pin_buf_app
    mov x24, x0
    ldr x0, [x28, sapphire.ST_ABI]
    bl abi_canon_name
    mov x2, x0
    mov x0, x24
    add x1, sp, 252
    bl pin_buf_app
    mov x0, x19
    mov x1, x20
    add x2, sp, 64
    bl sys.diag_err
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 256
    ret
.epr_1:     byte "register ", 0
.epr_role1: byte " (abi.", 0
.epr_role2: byte ")", 0
.epr_2:     byte " is reserved by pin '", 0
.epr_3:     byte "' on ", 0

align 4
// err_pin_alias_conflict(x0=file, x1=line, x2=name)
err_pin_alias_conflict:
    stp x29, x30, [sp, -240]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    add x0, sp, 48
    add x1, sp, 236
    adr x2, .epac_1
    bl pin_buf_app
    add x1, sp, 236
    mov x2, x21
    bl pin_buf_app
    add x1, sp, 236
    adr x2, .epac_2
    bl pin_buf_app
    mov x0, x19
    mov x1, x20
    add x2, sp, 48
    bl sys.diag_err
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 240
    ret
.epac_1: byte "alias '", 0
.epac_2: byte "' conflicts with pinned register", 0

align 4
// parse_pin_decl(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=kw_line)
parse_pin_decl:
    stp x29, x30, [sp, -352]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88..135] = tmp_regs[6] (6 x u64, init -1)
    // [sp, 136] = kw_line, [sp, 144] = pline, [sp, 152] = count
    // [sp, 160..347] = msg buf (188 bytes)
    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    str x4, [sp, 136]           // kw_line

    // Reject inside a region block
    ldr x5, [x28, sapphire.ST_ACT_REG]
    cmp x5, 0
    b.ge .ppd_err_reg

    // Expect pin name (TOK_IDENT)
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_err_name_miss
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .ppd_err_name_miss
    ldr x23, [x0, sapphire.TK_TEXT] // pname
    ldr x6, [x0, sapphire.TK_LINE]
    str x6, [sp, 144]           // pline
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Validate pin name: not directive, not ext keyword, not any-arch reg, not stack/frame
    mov x0, x23
    bl core.is_directive
    cbnz x0, .ppd_err_bad_name
    mov x0, x23
    bl ext.ext_is_syntax_word
    cbnz x0, .ppd_err_bad_name
    mov x0, x23
    bl ext.ext_is_any_arch_reg
    cbnz x0, .ppd_err_bad_name
    mov x0, x23
    adr x1, .ppd_s_stack
    bl sys.streq
    cbnz x0, .ppd_err_bad_name
    mov x0, x23
    adr x1, .ppd_s_frame
    bl sys.streq
    cbnz x0, .ppd_err_bad_name

    // Check duplicate pin name
    mov x0, x23
    bl pin_find
    cbnz x0, .ppd_err_dup_name

    // Expect '@'
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_err_at
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_AT
    b.ne .ppd_err_at
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Init tmp_regs[0..5] = -1, count = 0
    mov x5, -1
    str x5, [sp, 88]
    str x5, [sp, 96]
    str x5, [sp, 104]
    str x5, [sp, 112]
    str x5, [sp, 120]
    str x5, [sp, 128]
    str xzr, [sp, 152]

.ppd_entry_lp:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_err_expect_pair
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .ppd_err_expect_pair
    ldr x24, [x0, sapphire.TK_TEXT] // prof_s
    ldr x25, [x0, sapphire.TK_LINE] // prof_line
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Lookup concrete ABI profile (1..6)
    mov x0, x24
    bl sapphire.lookup_abi_tag
    cmp x0, 1
    b.lt .ppd_err_prof
    cmp x0, 6
    b.gt .ppd_err_prof
    mov x26, x0                 // prof (1..6)

    // Check duplicate profile in this pin
    sub x5, x26, 1
    lsl x5, x5, 3
    add x6, sp, 88
    ldr x7, [x6, x5]
    cmp x7, 0
    b.ge .ppd_err_dup_prof

    // Expect ':'
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_err_colon
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_COLON
    b.ne .ppd_err_colon
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Expect register ident
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_err_reg_miss
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_IDENT
    b.ne .ppd_err_reg_miss
    ldr x27, [x0, sapphire.TK_TEXT] // reg_s
    ldr x25, [x0, sapphire.TK_LINE] // reg_line (reuse x25)
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Parse 64-bit GP reg for profile's architecture and check callee_saved_gp mask
    cmp x26, sapphire.ABI_SYSV_X64
    b.eq .ppd_reg_x64
    cmp x26, sapphire.ABI_WIN64_X64
    b.eq .ppd_reg_x64
    cmp x26, sapphire.ABI_DARWIN_X64
    b.eq .ppd_reg_x64
    // AArch64: x19..x28 (mask 0x1FF80000)
    mov x0, x27
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X
    b.ne .ppd_err_not_pres
    cmp x1, 31
    b.ge .ppd_err_not_pres
    movz x6, 0x1FF8, lsl 16
    b .ppd_chk_mask
.ppd_reg_x64:
    mov x0, x27
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP64
    b.ne .ppd_err_not_pres
    cmp x26, sapphire.ABI_WIN64_X64
    b.eq .ppd_mask_w64
    mov x6, 0xF028
    b .ppd_chk_mask
.ppd_mask_w64:
    mov x6, 0xF0E8
.ppd_chk_mask:
    // x1 = rnum, x6 = callee_saved_gp mask
    mov x7, 1
    lsl x7, x7, x1
    tst x6, x7
    b.eq .ppd_err_not_pres
    mov x27, x1                 // x27 = rnum

    // Check if another pin already pinned (prof, rnum)
    mov x0, x26
    mov x1, x27
    bl pin_find_by_reg
    cbnz x0, .ppd_err_dup_reg

    // Store tmp_regs[prof - 1] = rnum
    sub x5, x26, 1
    lsl x5, x5, 3
    add x6, sp, 88
    str x27, [x6, x5]
    ldr x5, [sp, 152]
    add x5, x5, 1
    str x5, [sp, 152]

    // Check comma for next entry
    ldr x5, [x21]
    cmp x5, x20
    b.ge .ppd_commit
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_KIND]
    cmp x6, sapphire.TOK_COMMA
    b.ne .ppd_commit
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    b .ppd_entry_lp

.ppd_commit:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    ldr x5, [x28, sapphire.ST_PINS]
    cbnz x5, .ppd_has_buf
    mov x0, MAX_PINS * PIN_SIZE
    bl sys.alloc
    mov x5, x0
    str x5, [x28, sapphire.ST_PINS]
.ppd_has_buf:
    ldr x6, [x28, sapphire.ST_PIN_LEN]
    cmp x6, MAX_PINS
    b.ge .ppd_ret
    add x7, x5, x6, lsl 6
    str x23, [x7, PIN_NAME]
    ldr x8, [sp, 88]
    str x8, [x7, PIN_REGS + 0]
    ldr x8, [sp, 96]
    str x8, [x7, PIN_REGS + 8]
    ldr x8, [sp, 104]
    str x8, [x7, PIN_REGS + 16]
    ldr x8, [sp, 112]
    str x8, [x7, PIN_REGS + 24]
    ldr x8, [sp, 120]
    str x8, [x7, PIN_REGS + 32]
    ldr x8, [sp, 128]
    str x8, [x7, PIN_REGS + 40]
    ldr x8, [sp, 144]
    str x8, [x7, PIN_LINE]
    add x6, x6, 1
    str x6, [x28, sapphire.ST_PIN_LEN]
    b .ppd_ret

.ppd_err_reg:
    mov x0, x22
    ldr x1, [sp, 136]
    adr x2, .m_ppd_reg
    bl sys.diag_err
    b .ppd_skip
.ppd_err_name_miss:
    mov x0, x22
    ldr x1, [sp, 136]
    adr x2, .m_ppd_name
    bl sys.diag_err
    b .ppd_skip
.ppd_err_bad_name:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_badn1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    ldr x1, [sp, 144]
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_dup_name:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_dupn1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    ldr x1, [sp, 144]
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_at:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_at1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    ldr x1, [sp, 144]
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_expect_pair:
    mov x0, x22
    ldr x1, [sp, 144]
    adr x2, .m_ppd_pair
    bl sys.diag_err
    b .ppd_skip
.ppd_err_prof:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_prof1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x24
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_prof2
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_dup_prof:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_dupp1
    bl pin_buf_app
    mov x27, x0
    mov x0, x26
    bl abi_canon_name
    mov x2, x0
    mov x0, x27
    add x1, sp, 344
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_dupp2
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_colon:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_col1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x24
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_prof2
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_reg_miss:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_rmis1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x24
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_rmis2
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_not_pres:
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_np1
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x27
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_np2
    bl pin_buf_app
    mov x24, x0
    mov x0, x26
    bl abi_canon_name
    mov x2, x0
    mov x0, x24
    add x1, sp, 344
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
    b .ppd_skip
.ppd_err_dup_reg:
    // x0 = existing PinRec*
    ldr x23, [x0, PIN_NAME]
    add x0, sp, 160
    add x1, sp, 344
    adr x2, .m_ppd_np1
    bl pin_buf_app
    mov x24, x0
    mov x0, x26
    mov x1, x27
    bl abi_phys_reg_name
    mov x2, x0
    mov x0, x24
    add x1, sp, 344
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_dupr2
    bl pin_buf_app
    mov x24, x0
    mov x0, x26
    bl abi_canon_name
    mov x2, x0
    mov x0, x24
    add x1, sp, 344
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_dupr3
    bl pin_buf_app
    add x1, sp, 344
    mov x2, x23
    bl pin_buf_app
    add x1, sp, 344
    adr x2, .m_ppd_q
    bl pin_buf_app
    mov x0, x22
    mov x1, x25
    add x2, sp, 160
    bl sys.diag_err
.ppd_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
.ppd_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 352
    ret

.ppd_s_stack: byte "stack", 0
.ppd_s_frame: byte "frame", 0
.m_ppd_reg:   byte "'pin' is not allowed inside a 'region' block", 0
.m_ppd_name:  byte "expected pin name after 'pin'", 0
.m_ppd_badn1: byte "invalid pin name '", 0
.m_ppd_dupn1: byte "duplicate pin name '", 0
.m_ppd_at1:   byte "expected '@' after pin name '", 0
.m_ppd_pair:  byte "expected '<profile>:<reg>' in 'pin'", 0
.m_ppd_prof1: byte "unknown ABI profile '", 0
.m_ppd_prof2: byte "' in 'pin'", 0
.m_ppd_dupp1: byte "duplicate profile '", 0
.m_ppd_dupp2: byte "' in 'pin ", 0
.m_ppd_col1:  byte "expected ':' after profile '", 0
.m_ppd_rmis1: byte "expected register name after '", 0
.m_ppd_rmis2: byte ":' in 'pin'", 0
.m_ppd_np1:   byte "register '", 0
.m_ppd_np2:   byte "' is not a preserved GP register for profile '", 0
.m_ppd_dupr2: byte "' on '", 0
.m_ppd_dupr3: byte "' is already pinned by '", 0
.m_ppd_q:     byte "'", 0
