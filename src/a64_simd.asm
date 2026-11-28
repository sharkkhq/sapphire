// AArch64 Scalar Floating-Point & 128-bit NEON (AdvSIMD)
// Parser helpers, Encoder, and Disassembler — matching C17 src/aarch64_asm.c & aarch64_disasm.c.

// ---- Shared String Tables (module-level so all functions can adr them) ----
s_8b:   byte "8b", 0
s_16b:  byte "16b", 0
s_4h:   byte "4h", 0
s_8h:   byte "8h", 0
s_2s:   byte "2s", 0
s_4s:   byte "4s", 0
s_1d:   byte "1d", 0
s_2d:   byte "2d", 0
s_b:    byte "b", 0
s_h:    byte "h", 0
s_s:    byte "s", 0
s_d:    byte "d", 0

align 8
t_arr_names:
    qword s_8b, s_4h, s_2s, s_1d
    qword s_16b, s_8h, s_4s, s_2d

// Mnemonic strings
m_ldr:    byte "ldr", 0
m_str:    byte "str", 0
m_ldur:   byte "ldur", 0
m_stur:   byte "stur", 0
m_ldp:    byte "ldp", 0
m_stp:    byte "stp", 0
m_ldnp:   byte "ldnp", 0
m_stnp:   byte "stnp", 0
m_ld1:    byte "ld1", 0
m_st1:    byte "st1", 0
m_fmul:   byte "fmul", 0
m_fdiv:   byte "fdiv", 0
m_fadd:   byte "fadd", 0
m_fsub:   byte "fsub", 0
m_fmax:   byte "fmax", 0
m_fmin:   byte "fmin", 0
m_fmaxnm: byte "fmaxnm", 0
m_fminnm: byte "fminnm", 0
m_fmadd:  byte "fmadd", 0
m_fmsub:  byte "fmsub", 0
m_fnmadd: byte "fnmadd", 0
m_fnmsub: byte "fnmsub", 0
m_fmov:   byte "fmov", 0
m_fabs:   byte "fabs", 0
m_fneg:   byte "fneg", 0
m_fsqrt:  byte "fsqrt", 0
m_frintn: byte "frintn", 0
m_frintp: byte "frintp", 0
m_frintm: byte "frintm", 0
m_frintz: byte "frintz", 0
m_fcvt:   byte "fcvt", 0
m_fcmp:   byte "fcmp", 0
m_fcmpe:  byte "fcmpe", 0
m_fcsel:  byte "fcsel", 0
m_scvtf:  byte "scvtf", 0
m_ucvtf:  byte "ucvtf", 0
m_fcvtzs: byte "fcvtzs", 0
m_fcvtzu: byte "fcvtzu", 0
m_mov:    byte "mov", 0
m_and:    byte "and", 0
m_bic:    byte "bic", 0
m_orr:    byte "orr", 0
m_orn:    byte "orn", 0
m_eor:    byte "eor", 0
m_bsl:    byte "bsl", 0
m_bit:    byte "bit", 0
m_bif:    byte "bif", 0
m_add:    byte "add", 0
m_sub:    byte "sub", 0
m_mul:    byte "mul", 0
m_mla:    byte "mla", 0
m_mls:    byte "mls", 0
m_sqadd:  byte "sqadd", 0
m_uqadd:  byte "uqadd", 0
m_sqsub:  byte "sqsub", 0
m_uqsub:  byte "uqsub", 0
m_smax:   byte "smax", 0
m_umax:   byte "umax", 0
m_smin:   byte "smin", 0
m_umin:   byte "umin", 0
m_cmeq:   byte "cmeq", 0
m_cmgt:   byte "cmgt", 0
m_cmge:   byte "cmge", 0
m_cmhi:   byte "cmhi", 0
m_cmhs:   byte "cmhs", 0
m_cmtst:  byte "cmtst", 0
m_cmle:   byte "cmle", 0
m_cmlt:   byte "cmlt", 0
m_sshl:   byte "sshl", 0
m_ushl:   byte "ushl", 0
m_addp:   byte "addp", 0
m_fmla:   byte "fmla", 0
m_fmls:   byte "fmls", 0
m_fcmeq:  byte "fcmeq", 0
m_fcmge:  byte "fcmge", 0
m_fcmgt:  byte "fcmgt", 0
m_faddp:  byte "faddp", 0
m_uzp1:   byte "uzp1", 0
m_trn1:   byte "trn1", 0
m_zip1:   byte "zip1", 0
m_uzp2:   byte "uzp2", 0
m_trn2:   byte "trn2", 0
m_zip2:   byte "zip2", 0
m_not:    byte "not", 0
m_mvn:    byte "mvn", 0
m_cnt:    byte "cnt", 0
m_abs:    byte "abs", 0
m_neg:    byte "neg", 0
m_rev64:  byte "rev64", 0
m_rev32:  byte "rev32", 0
m_rev16:  byte "rev16", 0
m_shl:    byte "shl", 0
m_sshr:   byte "sshr", 0
m_ushr:   byte "ushr", 0
m_sli:    byte "sli", 0
m_sri:    byte "sri", 0
m_addv:   byte "addv", 0
m_smaxv:  byte "smaxv", 0
m_sminv:  byte "sminv", 0
m_umaxv:  byte "umaxv", 0
m_uminv:  byte "uminv", 0
m_ext:    byte "ext", 0
m_tbl:    byte "tbl", 0
m_dup:    byte "dup", 0
m_ins:    byte "ins", 0
m_umov:   byte "umov", 0
m_smov:   byte "smov", 0
m_movi:   byte "movi", 0

align 8
// Bitwise 3-same table: {name, (u<<2)|sz}
t_bw3:
    qword m_and, 0, m_bic, 1, m_orr, 2, m_orn, 3
    qword m_eor, 4, m_bsl, 5, m_bit, 6, m_bif, 7, 0, 0

// Int 3-same table: {name, (no_d<<16) | (u<<8) | op5}
t_i3:
    qword m_add,   (0<<16)|(0<<8)|0x10
    qword m_sub,   (0<<16)|(1<<8)|0x10
    qword m_mul,   (1<<16)|(0<<8)|0x13
    qword m_mla,   (1<<16)|(0<<8)|0x12
    qword m_mls,   (1<<16)|(1<<8)|0x12
    qword m_sqadd, (0<<16)|(0<<8)|0x01
    qword m_uqadd, (0<<16)|(1<<8)|0x01
    qword m_sqsub, (0<<16)|(0<<8)|0x05
    qword m_uqsub, (0<<16)|(1<<8)|0x05
    qword m_smax,  (1<<16)|(0<<8)|0x0c
    qword m_umax,  (1<<16)|(1<<8)|0x0c
    qword m_smin,  (1<<16)|(0<<8)|0x0d
    qword m_umin,  (1<<16)|(1<<8)|0x0d
    qword m_cmeq,  (0<<16)|(1<<8)|0x11
    qword m_cmgt,  (0<<16)|(0<<8)|0x06
    qword m_cmge,  (0<<16)|(0<<8)|0x07
    qword m_cmhi,  (0<<16)|(1<<8)|0x06
    qword m_cmhs,  (0<<16)|(1<<8)|0x07
    qword m_cmtst, (0<<16)|(0<<8)|0x11
    qword m_sshl,  (0<<16)|(0<<8)|0x08
    qword m_ushl,  (0<<16)|(1<<8)|0x08
    qword m_addp,  (0<<16)|(0<<8)|0x17
    qword 0, 0

// FP 3-same table: {name, (u<<16) | (sz_hi<<8) | op5}
t_f3:
    qword m_fadd,   (0<<16)|(0<<8)|0x1a
    qword m_fsub,   (0<<16)|(1<<8)|0x1a
    qword m_fmul,   (1<<16)|(0<<8)|0x1b
    qword m_fdiv,   (1<<16)|(0<<8)|0x1f
    qword m_fmla,   (0<<16)|(0<<8)|0x19
    qword m_fmls,   (0<<16)|(1<<8)|0x19
    qword m_fmax,   (0<<16)|(0<<8)|0x1e
    qword m_fmin,   (0<<16)|(1<<8)|0x1e
    qword m_fmaxnm, (0<<16)|(0<<8)|0x18
    qword m_fminnm, (0<<16)|(1<<8)|0x18
    qword m_fcmeq,  (0<<16)|(0<<8)|0x1c
    qword m_fcmge,  (1<<16)|(0<<8)|0x1c
    qword m_fcmgt,  (1<<16)|(1<<8)|0x1c
    qword m_faddp,  (1<<16)|(0<<8)|0x1a
    qword 0, 0

// Permute table: {name, pop}
t_perm:
    qword m_uzp1, 1, m_trn1, 2, m_zip1, 3
    qword m_uzp2, 5, m_trn2, 6, m_zip2, 7, 0, 0

// Scalar FP 2-source table: {name, op4}
t_sf2:
    qword m_fmul, 0, m_fdiv, 1, m_fadd, 2, m_fsub, 3
    qword m_fmax, 4, m_fmin, 5, m_fmaxnm, 6, m_fminnm, 7, 0, 0

// Scalar FP 1-source table: {name, opc}
t_sf1:
    qword m_fmov, 0, m_fabs, 1, m_fneg, 2, m_fsqrt, 3
    qword m_frintn, 8, m_frintp, 9, m_frintm, 10, m_frintz, 11, 0, 0

// Vector FP 2-reg misc table: {name, (u<<16) | (sz_hi<<8) | op5}
t_vf2:
    qword m_fabs,   (0<<16)|(1<<8)|0x0f
    qword m_fneg,   (1<<16)|(1<<8)|0x0f
    qword m_fsqrt,  (1<<16)|(1<<8)|0x1f
    qword m_scvtf,  (0<<16)|(0<<8)|0x1d
    qword m_ucvtf,  (1<<16)|(0<<8)|0x1d
    qword m_fcvtzs, (0<<16)|(1<<8)|0x1b
    qword m_fcvtzu, (1<<16)|(1<<8)|0x1b
    qword 0, 0

// Disassembler name lookup tables
t_bw_names:   qword m_and, m_bic, m_orr, m_orn, m_eor, m_bsl, m_bit, m_bif
t_sf2_names:  qword m_fmul, m_fdiv, m_fadd, m_fsub, m_fmax, m_fmin, m_fmaxnm, m_fminnm
t_perm_names: qword 0, m_uzp1, m_trn1, m_zip1, 0, m_uzp2, m_trn2, m_zip2

// ============================================================
// SECTION 1: Parser Helpers
// ============================================================
align 4
// lookup_tbl(x0=key, x1=tbl) -> x0=found(1/0), x1=val
lookup_tbl:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
.lt_lp:
    ldr x1, [x20]
    cbz x1, .lt_no
    mov x0, x19
    bl sys.streq
    cbnz x0, .lt_yes
    add x20, x20, 16
    b .lt_lp
.lt_yes:
    mov x0, 1
    ldr x1, [x20, 8]
    b .lt_ret
.lt_no:
    mov x0, 0
    mov x1, 0
.lt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_vec_arr(x0=s) -> x0=ARR_* (0 if none)
parse_vec_arr:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, .va_tbl
.va_lp:
    ldr x1, [x20]
    cbz x1, .va_no
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .va_yes
    add x20, x20, 16
    b .va_lp
.va_yes:
    ldr x0, [x20, 8]
    b .va_ret
.va_no:
    mov x0, 0
.va_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
align 8
.va_tbl:
    qword s_8b, a64_enc.ARR_8B, s_16b, a64_enc.ARR_16B
    qword s_4h, a64_enc.ARR_4H, s_8h, a64_enc.ARR_8H
    qword s_2s, a64_enc.ARR_2S, s_4s, a64_enc.ARR_4S
    qword s_1d, a64_enc.ARR_1D, s_2d, a64_enc.ARR_2D, 0, 0

align 4
// parse_vec_lane_sz(x0=s) -> x0=0..3 or -1
parse_vec_lane_sz:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x1, s_b
    bl sys.strcaseeq
    cbnz x0, .ls0
    mov x0, x19
    adr x1, s_h
    bl sys.strcaseeq
    cbnz x0, .ls1
    mov x0, x19
    adr x1, s_s
    bl sys.strcaseeq
    cbnz x0, .ls2
    mov x0, x19
    adr x1, s_d
    bl sys.strcaseeq
    cbnz x0, .ls3
    mov x0, -1
    b .lsr
.ls0: mov x0, 0
    b .lsr
.ls1: mov x0, 1
    b .lsr
.ls2: mov x0, 2
    b .lsr
.ls3: mov x0, 3
.lsr:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// parse_vreg_suffix(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=A64Op*) -> x0=ok(1/0)
// Expects *pos at TOK_DOT followed by TOK_IDENT. Updates AO_C (arr) or AO_D/E/F (lane).
parse_vreg_suffix:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // op*

    ldr x24, [x21]
    add x5, x24, 1
    cmp x5, x20
    b.ge .pvs_fail
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_DOT
    b.ne .pvs_fail
    mov x0, x19
    add x1, x24, 1
    bl lexer.tok_ptr
    mov x25, x0                 // suf tok
    ldr x6, [x25, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_IDENT
    b.ne .pvs_fail
    ldr x26, [x25, kyogre.TK_TEXT]

    mov x0, x26
    bl parse_vec_arr
    cbz x0, .pvs_try_lane
    str x0, [x23, a64_enc.AO_C] // arr
    add x24, x24, 2
    str x24, [x21]
    mov x0, 1
    b .pvs_ret

.pvs_try_lane:
    mov x0, x26
    bl parse_vec_lane_sz
    cmp x0, 0
    b.lt .pvs_err
    mov x26, x0                 // lsz (0..3)
    add x24, x24, 2
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_LBRACKET
    b.ne .pvs_err
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_INT
    b.ne .pvs_err
    ldr x7, [x0, kyogre.TK_HI]
    cbnz x7, .pvs_err
    ldr x8, [x0, kyogre.TK_LO]  // lidx
    mov x9, 16
    lsr x9, x9, x26             // max_lanes = 16 >> lsz
    cmp x8, x9
    b.hs .pvs_err
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .pvs_err
    str x8, [sp, -16]!
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x8, [sp], 16
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_RBRACKET
    b.ne .pvs_err
    add x24, x24, 1
    str x24, [x21]
    mov x5, 1
    str x5,  [x23, a64_enc.AO_D] // has_lane = 1
    str x26, [x23, a64_enc.AO_E] // lane_sz
    str x8,  [x23, a64_enc.AO_F] // lane_idx
    mov x0, 1
    b .pvs_ret

.pvs_err:
    mov x0, x22
    ldr x1, [x25, kyogre.TK_LINE]
    adr x2, .m_vsuf
    bl sys.diag_err
.pvs_fail:
    mov x0, 0
.pvs_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_vsuf: byte "invalid AArch64 vector arrangement or lane specifier", 0

align 4
// parse_vlist(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=A64Op*) -> x0=ok(1/0)
parse_vlist:
    stp x29, x30, [sp, -176]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88]=line, [sp, 96..167]=temp A64Op (72 bytes)
    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // out op*

    ldr x5, [x21]
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_LINE]
    str x6, [sp, 88]
    ldr x5, [x21]
    add x5, x5, 1               // consume '{'
    str x5, [x21]

    mov x24, 0                  // count
    mov x25, 0                  // first_num
    mov x26, 0                  // first_arr

.vl_lp:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_IDENT
    b.ne .vl_err
    ldr x0, [x0, kyogre.TK_TEXT]
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_V
    b.ne .vl_err
    mov x27, x1                 // rnum
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    // Parse suffix into temp op at [sp, 96]
    str xzr, [sp, 96 + a64_enc.AO_C]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    add x4, sp, 96
    bl parse_vreg_suffix
    cbz x0, .vl_fail
    ldr x7, [sp, 96 + a64_enc.AO_C] // arr
    cbz x7, .vl_err

    cbnz x24, .vl_next_reg
    mov x25, x27                // first_num
    mov x26, x7                 // first_arr
    mov x24, 1

    // Optional range: {v0.16b - v3.16b}
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_MINUS
    b.ne .vl_chk_cm
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_IDENT
    b.ne .vl_err
    ldr x0, [x0, kyogre.TK_TEXT]
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_V
    b.ne .vl_err
    mov x27, x1                 // r2.num
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    str xzr, [sp, 96 + a64_enc.AO_C]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    add x4, sp, 96
    bl parse_vreg_suffix
    cbz x0, .vl_fail
    ldr x7, [sp, 96 + a64_enc.AO_C]
    cmp x7, x26
    b.ne .vl_err
    sub x8, x27, x25
    and x8, x8, 31
    add x8, x8, 1
    cmp x8, 1
    b.lt .vl_err
    cmp x8, 4
    b.gt .vl_err
    mov x24, x8
    b .vl_close

.vl_next_reg:
    cmp x7, x26
    b.ne .vl_err
    add x8, x25, x24
    and x8, x8, 31
    cmp x27, x8
    b.ne .vl_err
    add x24, x24, 1
    cmp x24, 4
    b.gt .vl_err

.vl_chk_cm:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_COMMA
    b.ne .vl_close
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]
    b .vl_lp

.vl_close:
    ldr x5, [x21]
    cmp x5, x20
    b.ge .vl_err
    mov x0, x19
    mov x1, x5
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_KIND]
    cmp x6, kyogre.TOK_RBRACE
    b.ne .vl_err
    ldr x5, [x21]
    add x5, x5, 1
    str x5, [x21]

    mov x5, a64_enc.AOP_VLIST
    str x5,  [x23, a64_enc.AO_KIND]
    str x25, [x23, a64_enc.AO_A]
    str x24, [x23, a64_enc.AO_B]
    str x26, [x23, a64_enc.AO_C]
    mov x0, 1
    b .vl_ret

.vl_err:
    mov x0, x22
    ldr x1, [sp, 88]
    adr x2, .m_vlist
    bl sys.diag_err
.vl_fail:
    mov x0, 0
.vl_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 176
    ret
.m_vlist: byte "malformed AArch64 vector register list", 0

// ============================================================
// SECTION 2: FP & NEON Encoder
// ============================================================
align 4
// is_fp_scalar(x0=rcls) -> x0=1 if B/H/S/D/Q else 0
is_fp_scalar:
    cmp x0, a64_enc.RCLS_B
    b.lt .ifs_no
    cmp x0, a64_enc.RCLS_Q
    cset x0, le
    ret
.ifs_no:
    mov x0, 0
    ret

// is_sd(x0=rcls) -> x0=1 if S or D else 0
is_sd:
    cmp x0, a64_enc.RCLS_S
    b.eq .isd_y
    cmp x0, a64_enc.RCLS_D
    cset x0, eq
    ret
.isd_y:
    mov x0, 1
    ret

// vec_arr_info(x0=ARR_*) -> x0=ok(1/0), x1=Q(0|1), x2=sz(0..3)
vec_arr_info:
    cmp x0, a64_enc.ARR_8B
    b.lt .vai_no
    cmp x0, a64_enc.ARR_2D
    b.gt .vai_no
    sub x3, x0, 1               // 0..7: 8b=0,16b=1,4h=2,8h=3,2s=4,4s=5,1d=6,2d=7
    and x1, x3, 1               // Q
    lsr x2, x3, 1               // sz
    mov x0, 1
    ret
.vai_no:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    ret

// try_encode(x0=Stmt*, x1=A64Insn*) -> x0=handled(1/0), x1=ok(1/0), x2=word
try_encode:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x0, [sp, 80]       // stmt at [sp, 88]

    mov x19, x1                 // A64Insn*
    ldr x20, [x19, a64_enc.AI_MNEM]
    ldr x21, [x19, a64_enc.AI_NOPS]
    add x22, x19, a64_enc.AI_OPS              // o0
    add x23, x22, a64_enc.AO_SIZE             // o1
    add x24, x23, a64_enc.AO_SIZE             // o2
    add x25, x24, a64_enc.AO_SIZE             // o3

    // Detect if any operand is FP/SIMD, FIMM, or VLIST
    mov x4, 0
    mov x5, x22
.te_scan:
    cmp x4, x21
    b.ge .te_not_fp
    ldr x6, [x5, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.eq .te_is_fp
    cmp x6, a64_enc.AOP_VLIST
    b.eq .te_is_fp
    cmp x6, a64_enc.AOP_REG
    b.ne .te_snx
    ldr x7, [x5, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_B
    b.ge .te_is_fp
.te_snx:
    add x5, x5, a64_enc.AO_SIZE
    add x4, x4, 1
    b .te_scan

.te_not_fp:
    mov x0, 0
    mov x1, 1
    mov x2, 0
    b .te_ret

.te_is_fp:
    // ==== A1. Literal load: ldr s/d/q, label ====
    cmp x21, 2
    b.ne .chk_a2
    mov x0, x20
    adr x1, m_ldr
    bl sys.streq
    cbz x0, .chk_a2
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a2
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.ne .chk_a2
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_S
    b.lt .chk_a2
    cmp x5, a64_enc.RCLS_Q
    b.gt .chk_a2
    sub x26, x5, a64_enc.RCLS_S // opc: 0=s, 1=d, 2=q
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    ldr x4, [x28, kyogre.ST_EV_ROP]
    cbnz x4, .te_unsup
    stp x0, x1, [sp, -16]!
    ldr x0, [x28, kyogre.ST_EV_RSYM]
    mov x1, 1
    bl core.symbol_needs_reloc
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .a1_local
    ldr x0, [x28, kyogre.ST_CUR_STMT_OFF]
    mov x1, elf64_obj.R_AARCH64_LD_PREL_LO19
    ldr x2, [x28, kyogre.ST_EV_RSYM]
    ldr x3, [x28, kyogre.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    b .a1_enc
.a1_local:
    ldr x4, [x28, kyogre.ST_CUR_DOLLAR]
    sub x0, x0, x4
    tst x0, 3
    b.ne .te_unsup
    asr x0, x0, 2
    mov x4, 1 << 18
    cmp x0, x4
    b.ge .te_unsup
    cmn x0, x4
    b.lt .te_unsup
.a1_enc:
    and x0, x0, 0x7ffff
    lsl x2, x26, 30
    orr x2, x2, 0x1c << 24
    orr x2, x2, x0, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // ==== A2. Single-reg FP/SIMD load/store: ldr/str/ldur/stur b/h/s/d/q, [...] ====
.chk_a2:
    cmp x21, 2
    b.ne .chk_a3
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a3
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_a3
    ldr x0, [x22, a64_enc.AO_A]
    bl is_fp_scalar
    cbz x0, .chk_a3

    // Check mnem: ldr/str/ldur/stur -> x26=is_load, x27=unscaled_only
    mov x26, 1
    mov x27, 0
    mov x0, x20
    adr x1, m_ldr
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 0
    mov x0, x20
    adr x1, m_str
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 1
    mov x27, 1
    mov x0, x20
    adr x1, m_ldur
    bl sys.streq
    cbnz x0, .a2_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stur
    bl sys.streq
    cbz x0, .chk_a3

.a2_go:
    // Compute sz(x8), opc(x9), shift(x10) from reg class
    ldr x4, [x22, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_Q
    b.eq .a2_q
    sub x8, x4, a64_enc.RCLS_B  // sz = 0..3
    mov x9, x26                 // opc = is_load ? 1 : 0
    mov x10, x8                 // shift = 0..3
    b .a2_mode
.a2_q:
    mov x8, 0                   // sz = 0
    add x9, x26, 2              // opc = is_load ? 3 : 2
    mov x10, 4                  // shift = 4

.a2_mode:
    ldr x11, [x23, a64_enc.AO_A] // mem_mode
    cmp x11, a64_enc.AMEM_REG
    b.eq .a2_reg
    cmp x11, a64_enc.AMEM_POST_REG
    b.eq .te_unsup

    // Immediate offset (may be NULL)
    stp x8, x9, [sp, -32]!
    stp x10, x11, [sp, 16]
    ldr x0, [x23, a64_enc.AO_E]
    mov x12, 0                  // off = 0
    cbz x0, .a2_have_off
    bl expr.eval
    cbz x3, .a2_off_fail
    mov x12, x0
    // Check lo12(sym) on FP/SIMD unsigned offset ldr/str
    ldr x4, [x28, kyogre.ST_EV_ROP]
    cbz x4, .a2_have_off
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32
    ldr x5, [x28, kyogre.ST_OUT_FMT]
    cmp x5, kyogre.FMT_ELF64_OBJ
    b.ne .te_unsup
    cbnz x11, .te_unsup
    cbnz x27, .te_unsup
    cmp x4, kyogre.RELOC_OP_LO12
    b.ne .te_unsup
    ldr x2, [x28, kyogre.ST_EV_RSYM]
    cmp x2, 0
    b.lt .te_unsup
    mov x1, elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC
    cbz x10, .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC
    cmp x10, 1
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC
    cmp x10, 2
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC
    cmp x10, 3
    b.eq .a2_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST128_ABS_LO12_NC
.a2_rel_em:
    stp x8, x9, [sp, -16]!
    ldr x0, [x28, kyogre.ST_CUR_STMT_OFF]
    ldr x3, [x28, kyogre.ST_EV_RADD]
    bl core.emit_obj_reloc
    ldp x8, x9, [sp], 16
    ldr x13, [x23, a64_enc.AO_B]
    ldr x14, [x22, a64_enc.AO_B]
    lsl x2, x8, 30
    movz x5, 0x3d00, lsl 16
    orr x2, x2, x5
    orr x2, x2, x9, lsl 22
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_have_off:
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32

    ldr x13, [x23, a64_enc.AO_B] // rn
    ldr x14, [x22, a64_enc.AO_B] // rt
    cmp x11, a64_enc.AMEM_PRE
    b.eq .a2_prepost
    cmp x11, a64_enc.AMEM_POST
    b.eq .a2_prepost

    // Offset mode: try scaled uoff12 unless unscaled_only
    cbnz x27, .a2_unsc
    cmp x12, 0
    b.lt .a2_unsc
    mov x15, 1
    lsl x15, x15, x10           // scale = 1 << shift
    sub x6, x15, 1
    tst x12, x6
    b.ne .a2_unsc
    lsr x6, x12, x10            // imm12 = off / scale
    cmp x6, 4095
    b.hi .a2_unsc
    lsl x2, x8, 30
    movz x5, 0x3d00, lsl 16
    orr x2, x2, x5
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 10
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_unsc:
    cmn x12, 256
    b.lt .te_unsup
    cmp x12, 255
    b.gt .te_unsup
    and x6, x12, 0x1ff
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 12
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_prepost:
    cbnz x27, .te_unsup
    cmn x12, 256
    b.lt .te_unsup
    cmp x12, 255
    b.gt .te_unsup
    and x6, x12, 0x1ff
    mov x7, 1
    mov x15, 3
    cmp x11, a64_enc.AMEM_PRE
    csel x7, x15, x7, eq
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, x6, lsl 12
    orr x2, x2, x7, lsl 10
    orr x2, x2, x13, lsl 5
    orr x2, x2, x14
    b .te_ok
.a2_off_fail:
    add sp, sp, 32
    b .te_fail

.a2_reg:
    cbnz x27, .te_unsup
    ldr x4, [x23, a64_enc.AO_C] // idx_cls
    cmp x4, a64_enc.RCLS_X
    cset x12, eq                // is64
    mov x13, 2
    mov x14, 3
    cmp x12, 0
    csel x13, x14, x13, ne      // opt = is64 ? 3 : 2
    mov x14, 0                  // S = 0
    ldr x15, [x23, a64_enc.AO_F] // mem_mod
    cbz x15, .a2_reg_emit
    cmp x15, a64_enc.AMOD_LSL
    b.ne .a2_reg_ext
    cbz x12, .te_unsup
    mov x13, 3
    b .a2_reg_amt
.a2_reg_ext:
    stp x8, x9, [sp, -32]!
    stp x10, x14, [sp, 16]
    mov x0, x15
    bl a64_enc.mod_to_ext
    mov x13, x0
    ldp x10, x14, [sp, 16]
    ldp x8, x9, [sp], 32
    cmp x13, 2
    b.eq .a2_reg_amt
    cmp x13, 3
    b.eq .a2_reg_amt
    cmp x13, 6
    b.eq .a2_reg_amt
    cmp x13, 7
    b.ne .te_unsup
.a2_reg_amt:
    ldr x0, [x23, a64_enc.AO_G]
    cbz x0, .a2_reg_emit
    stp x8, x9, [sp, -32]!
    stp x10, x13, [sp, 16]
    bl expr.eval
    ldp x10, x13, [sp, 16]
    ldp x8, x9, [sp], 32
    cbz x3, .te_fail
    cmp x0, x10
    b.eq .a2_set_s
    cbz x0, .a2_reg_emit
    b .te_unsup
.a2_set_s:
    mov x14, 1
.a2_reg_emit:
    ldr x4, [x23, a64_enc.AO_D] // rm
    ldr x5, [x23, a64_enc.AO_B] // rn
    ldr x6, [x22, a64_enc.AO_B] // rt
    lsl x2, x8, 30
    orr x2, x2, 0x3c << 24
    orr x2, x2, x9, lsl 22
    orr x2, x2, 1 << 21
    orr x2, x2, x4, lsl 16
    orr x2, x2, x13, lsl 13
    orr x2, x2, x14, lsl 12
    orr x2, x2, 2 << 10
    orr x2, x2, x5, lsl 5
    orr x2, x2, x6
    b .te_ok

    // ==== A3. Pair FP/SIMD load/store: ldp/stp/ldnp/stnp s/d/q ====
.chk_a3:
    cmp x21, 3
    b.ne .chk_a4
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a4
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_a4
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_a4
    ldr x5, [x22, a64_enc.AO_A]
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_a4
    cmp x5, a64_enc.RCLS_S
    b.lt .chk_a4
    cmp x5, a64_enc.RCLS_Q
    b.gt .chk_a4

    mov x26, 1                  // is_load
    mov x27, 0                  // is_nt
    mov x0, x20
    adr x1, m_ldp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 1
    mov x27, 1
    mov x0, x20
    adr x1, m_ldnp
    bl sys.streq
    cbnz x0, .a3_go
    mov x26, 0
    mov x0, x20
    adr x1, m_stnp
    bl sys.streq
    cbz x0, .chk_a4

.a3_go:
    ldr x8, [x24, a64_enc.AO_A] // mem_mode
    cmp x8, a64_enc.AMEM_REG
    b.eq .te_unsup
    cmp x8, a64_enc.AMEM_POST_REG
    b.eq .te_unsup
    cbz x27, .a3_nt_ok
    cbnz x8, .te_unsup
.a3_nt_ok:
    ldr x9, [x22, a64_enc.AO_A]
    sub x9, x9, a64_enc.RCLS_S  // opc: 0=s, 1=d, 2=q
    add x10, x9, 2              // shift: 2(4B), 3(8B), 4(16B)
    mov x11, 1
    lsl x11, x11, x10           // scale = 4/8/16
    stp x8, x9, [sp, -32]!
    stp x10, x11, [sp, 16]
    ldr x0, [x24, a64_enc.AO_E]
    mov x12, 0
    cbz x0, .a3_off_ok
    bl expr.eval
    cbz x3, .a3_off_fail
    mov x12, x0
.a3_off_ok:
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32
    sub x6, x11, 1
    tst x12, x6
    b.ne .te_unsup
    asr x12, x12, x10           // scaled = off / scale
    cmn x12, 64
    b.lt .te_unsup
    cmp x12, 63
    b.gt .te_unsup
    and x12, x12, 0x7f
    mov x7, 0                   // mode
    cbnz x27, .a3_emit
    mov x7, 2
    cmp x8, a64_enc.AMEM_POST
    b.ne .a3_mpre
    mov x7, 1
    b .a3_emit
.a3_mpre:
    cmp x8, a64_enc.AMEM_PRE
    b.ne .a3_emit
    mov x7, 3
.a3_emit:
    ldr x4, [x22, a64_enc.AO_B] // rt1
    ldr x5, [x23, a64_enc.AO_B] // rt2
    ldr x6, [x24, a64_enc.AO_B] // rn
    lsl x2, x9, 30
    movz x15, 0x2c00, lsl 16
    orr x2, x2, x15
    orr x2, x2, x7, lsl 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, x12, lsl 15
    orr x2, x2, x5, lsl 10
    orr x2, x2, x6, lsl 5
    orr x2, x2, x4
    b .te_ok
.a3_off_fail:
    add sp, sp, 32
    b .te_fail

    // ==== A4. Structure load/store: ld1/st1 {v...}, [Xn] {, #imm | Xm} ====
.chk_a4:
    cmp x21, 2
    b.ne .chk_b1
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_VLIST
    b.ne .chk_b1
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_MEM
    b.ne .chk_b1
    mov x26, 1
    mov x0, x20
    adr x1, m_ld1
    bl sys.streq
    cbnz x0, .a4_go
    mov x26, 0
    mov x0, x20
    adr x1, m_st1
    bl sys.streq
    cbz x0, .chk_b1
.a4_go:
    ldr x0, [x22, a64_enc.AO_C] // vlist_arr
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x8, x1                  // Q
    mov x9, x2                  // sz
    ldr x10, [x22, a64_enc.AO_B] // count (1..4)
    adr x11, .ld1_op4
    ldrb w11, [x11, x10]        // op4
    ldr x12, [x23, a64_enc.AO_B] // rn
    ldr x13, [x22, a64_enc.AO_A] // rt
    ldr x14, [x23, a64_enc.AO_A] // mem_mode

    cmp x14, a64_enc.AMEM_OFF
    b.ne .a4_post
    ldr x15, [x23, a64_enc.AO_E]
    cbnz x15, .te_unsup
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, x26, lsl 22
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok
.a4_post:
    cmp x14, a64_enc.AMEM_POST
    b.ne .a4_post_reg
    stp x8, x9, [sp, -48]!
    stp x10, x11, [sp, 16]
    stp x12, x13, [sp, 32]
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    ldp x12, x13, [sp, 32]
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 48
    cbz x3, .te_fail
    mov x4, 8
    mov x5, 16
    cmp x8, 0
    csel x4, x5, x4, ne
    mul x4, x10, x4             // expected = count * (Q ? 16 : 8)
    cmp x0, x4
    b.ne .te_unsup
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, 1 << 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, 31 << 16
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok
.a4_post_reg:
    cmp x14, a64_enc.AMEM_POST_REG
    b.ne .te_unsup
    ldr x15, [x23, a64_enc.AO_E] // rm
    lsl x2, x8, 30
    orr x2, x2, 0x0c << 24
    orr x2, x2, 1 << 23
    orr x2, x2, x26, lsl 22
    orr x2, x2, x15, lsl 16
    orr x2, x2, x11, lsl 12
    orr x2, x2, x9, lsl 10
    orr x2, x2, x12, lsl 5
    orr x2, x2, x13
    b .te_ok
.ld1_op4: byte 0, 0x7, 0xa, 0x6, 0x2, 0, 0, 0

    // ==== B1. Scalar FP 2-source: fmul/fdiv/fadd/fsub/fmax/fmin/fmaxnm/fminnm ====
.chk_b1:
    cmp x21, 3
    b.ne .chk_b2
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b2
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl is_sd
    cbz x0, .chk_b2
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b2
    ldr x6, [x24, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b2
    mov x0, x20
    adr x1, t_sf2
    bl lookup_tbl
    cbz x0, .chk_b2
    // x1 = op4
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x6, eq                 // ftype
    movz x2, 0x0800
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x6, lsl 22
    ldr x7, [x24, a64_enc.AO_B]
    orr x2, x2, x7, lsl 16
    orr x2, x2, x1, lsl 12
    ldr x7, [x23, a64_enc.AO_B]
    orr x2, x2, x7, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

    // ==== B2. Scalar FP 3-source FMA: fmadd/fmsub/fnmadd/fnmsub ====
.chk_b2:
    cmp x21, 4
    b.ne .chk_b3
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b3
    ldr x4, [x25, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_b6
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl is_sd
    cbz x0, .chk_b3
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    ldr x6, [x24, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    ldr x6, [x25, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    mov x26, 0                  // (o1b<<1) | o0b
    mov x0, x20
    adr x1, m_fmadd
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 1
    mov x0, x20
    adr x1, m_fmsub
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 2
    mov x0, x20
    adr x1, m_fnmadd
    bl sys.streq
    cbnz x0, .b2_go
    mov x26, 3
    mov x0, x20
    adr x1, m_fnmsub
    bl sys.streq
    cbz x0, .chk_b3
.b2_go:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x6, eq
    lsr x7, x26, 1              // o1b
    and x8, x26, 1              // o0b
    movz x2, 0x1f00, lsl 16
    orr x2, x2, x6, lsl 22
    orr x2, x2, x7, lsl 21
    ldr x9, [x24, a64_enc.AO_B]
    orr x2, x2, x9, lsl 16
    orr x2, x2, x8, lsl 15
    ldr x9, [x25, a64_enc.AO_B]
    orr x2, x2, x9, lsl 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

    // ==== B6. fcsel s/d, s/d, s/d, cond ====
.chk_b6:
    cmp x4, a64_enc.AOP_COND
    b.ne .chk_b3
    mov x0, x20
    adr x1, m_fcsel
    bl sys.streq
    cbz x0, .chk_b3
    ldr x5, [x22, a64_enc.AO_A]
    mov x0, x5
    bl is_sd
    cbz x0, .chk_b3
    ldr x6, [x23, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    ldr x6, [x24, a64_enc.AO_A]
    cmp x5, x6
    b.ne .chk_b3
    cmp x5, a64_enc.RCLS_D
    cset x6, eq
    movz x2, 0x0c00
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x6, lsl 22
    ldr x7, [x24, a64_enc.AO_B]
    orr x2, x2, x7, lsl 16
    ldr x7, [x25, a64_enc.AO_A] // cond
    orr x2, x2, x7, lsl 12
    ldr x7, [x23, a64_enc.AO_B]
    orr x2, x2, x7, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7
    b .te_ok

    // ==== B3 / B4 / B5 / B7 / B8 (2-operand scalar FP) ====
.chk_b3:
    cmp x21, 2
    b.ne .chk_c1
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c1
    ldr x5, [x22, a64_enc.AO_A] // o0.cls
    ldr x6, [x23, a64_enc.AO_KIND]

    // B3: 1-src scalar FP (same S/D class)
    cmp x6, a64_enc.AOP_REG
    b.ne .chk_b5_imm
    mov x0, x5
    bl is_sd
    cbz x0, .chk_b7_gp
    ldr x7, [x23, a64_enc.AO_A]
    cmp x5, x7
    b.ne .chk_b4
    mov x0, x20
    adr x1, t_sf1
    bl lookup_tbl
    cbz x0, .chk_b5_reg
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x8, eq
    movz x2, 0x4000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    orr x2, x2, x1, lsl 15
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.chk_b5_reg:
    // fcmp / fcmpe s/d, s/d
    mov x26, 0
    mov x0, x20
    adr x1, m_fcmp
    bl sys.streq
    cbnz x0, .b5_reg_go
    mov x26, 0x10
    mov x0, x20
    adr x1, m_fcmpe
    bl sys.streq
    cbz x0, .chk_c1
.b5_reg_go:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x8, eq
    movz x2, 0x2000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 16
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    orr x2, x2, x26
    b .te_ok

.chk_b4:
    // fcvt d, s or fcvt s, d
    mov x0, x20
    adr x1, m_fcvt
    bl sys.streq
    cbz x0, .chk_b7_gp
    ldr x5, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    b.ne .b4_sd
    cmp x7, a64_enc.RCLS_S
    b.ne .chk_b7_gp
    movz x2, 0xc000
    movk x2, 0x1e22, lsl 16
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok
.b4_sd:
    cmp x5, a64_enc.RCLS_S
    b.ne .chk_b7_gp
    cmp x7, a64_enc.RCLS_D
    b.ne .chk_b7_gp
    movz x2, 0x4000
    movk x2, 0x1e62, lsl 16
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.chk_b7_gp:
    // B7: fmov GP<->FP, B8: scvtf/ucvtf/fcvtzs/fcvtzu
    ldr x5, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .chk_b8
    cmp x5, a64_enc.RCLS_S
    b.ne .b7_ws
    cmp x7, a64_enc.RCLS_W
    b.ne .chk_c1
    movz x2, 0x1e27, lsl 16
    b .b7_pack
.b7_ws:
    cmp x5, a64_enc.RCLS_W
    b.ne .b7_dx
    cmp x7, a64_enc.RCLS_S
    b.ne .chk_c1
    movz x2, 0x1e26, lsl 16
    b .b7_pack
.b7_dx:
    cmp x5, a64_enc.RCLS_D
    b.ne .b7_xd
    cmp x7, a64_enc.RCLS_X
    b.ne .chk_c1
    movz x2, 0x9e67, lsl 16
    b .b7_pack
.b7_xd:
    cmp x5, a64_enc.RCLS_X
    b.ne .chk_c1
    cmp x7, a64_enc.RCLS_D
    b.ne .chk_c1
    movz x2, 0x9e66, lsl 16
.b7_pack:
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.chk_b8:
    // scvtf / ucvtf s/d, w/x
    mov x26, 2
    mov x0, x20
    adr x1, m_scvtf
    bl sys.streq
    cbnz x0, .b8_i2f
    mov x26, 3
    mov x0, x20
    adr x1, m_ucvtf
    bl sys.streq
    cbnz x0, .b8_i2f
    // fcvtzs / fcvtzu w/x, s/d
    mov x26, 0
    mov x0, x20
    adr x1, m_fcvtzs
    bl sys.streq
    cbnz x0, .b8_f2i
    mov x26, 1
    mov x0, x20
    adr x1, m_fcvtzu
    bl sys.streq
    cbz x0, .chk_c1
.b8_f2i:
    ldr x0, [x22, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .chk_c1
    ldr x0, [x23, a64_enc.AO_A]
    bl is_sd
    cbz x0, .chk_c1
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_X
    cset x8, eq                 // sf
    ldr x7, [x23, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_D
    cset x9, eq                 // ftype
    movz x2, 0x1e38, lsl 16
    orr x2, x2, x8, lsl 31
    orr x2, x2, x9, lsl 22
    orr x2, x2, x26, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok
.b8_i2f:
    ldr x0, [x22, a64_enc.AO_A]
    bl is_sd
    cbz x0, .chk_c1
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .chk_c1
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_X
    cset x8, eq                 // sf
    ldr x7, [x22, a64_enc.AO_A]
    cmp x7, a64_enc.RCLS_D
    cset x9, eq                 // ftype
    movz x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 31
    orr x2, x2, x9, lsl 22
    orr x2, x2, x26, lsl 16
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.chk_b5_imm:
    // fcmp/fcmpe s/d, #0.0/#0  OR  fmov s/d, #fimm8
    mov x0, x5
    bl is_sd
    cbz x0, .chk_c1
    mov x26, 0
    mov x0, x20
    adr x1, m_fcmp
    bl sys.streq
    cbnz x0, .b5_z
    mov x26, 0x10
    mov x0, x20
    adr x1, m_fcmpe
    bl sys.streq
    cbnz x0, .b5_z
    mov x0, x20
    adr x1, m_fmov
    bl sys.streq
    cbz x0, .chk_c1

    // B7b: fmov s/d, #imm8
    ldr x6, [x23, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.eq .b7_fimm
    cmp x6, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    // Convert signed i64 in x0 to f64 bits
    mov x2, 0
    cmp x0, 0
    b.ge .b7_ip
    neg x0, x0
    mov x2, 1
.b7_ip:
    mov x1, 0                   // f64
    bl ieee.u64_to_fp_bits
    b .b7_enc8
.b7_fimm:
    ldr x0, [x23, a64_enc.AO_A] // f64 bits
.b7_enc8:
    bl ieee.encode_fp_imm8
    cbz x0, .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x8, eq
    movz x2, 0x1000
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    orr x2, x2, x1, lsl 13
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.b5_z:
    ldr x6, [x23, a64_enc.AO_KIND]
    cmp x6, a64_enc.AOP_FIMM
    b.ne .b5_z_int
    ldr x7, [x23, a64_enc.AO_A]
    cbnz x7, .te_unsup          // must be +0.0 (bits == 0)
    b .b5_z_emit
.b5_z_int:
    cmp x6, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
.b5_z_emit:
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_D
    cset x8, eq
    movz x2, 0x2008
    movk x2, 0x1e20, lsl 16
    orr x2, x2, x8, lsl 22
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    orr x2, x2, x26
    b .te_ok

    // ==== C. NEON (AdvSIMD) Vector Instructions ====
    // C1. mov vD.8b/16b, vN.8b/16b
.chk_c1:
    cmp x21, 2
    b.ne .chk_c2
    mov x0, x20
    adr x1, m_mov
    bl sys.streq
    cbz x0, .chk_c4
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c4
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c4
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c4
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .chk_c4
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .chk_c4
    cmp x6, a64_enc.ARR_8B
    b.eq .c1_go
    cmp x6, a64_enc.ARR_16B
    b.ne .chk_c4
.c1_go:
    cmp x6, a64_enc.ARR_16B
    cset x8, eq                 // Q
    ldr x9, [x23, a64_enc.AO_B] // rn
    ldr x10, [x22, a64_enc.AO_B] // rd
    movz x2, 0x1c00
    movk x2, 0x0ea0, lsl 16
    orr x2, x2, x8, lsl 30
    orr x2, x2, x9, lsl 16
    orr x2, x2, x9, lsl 5
    orr x2, x2, x10
    b .te_ok

    // C2. Vector 3-same (bitwise, integer, FP, permute) & C3 (FP by element)
.chk_c2:
    cmp x21, 3
    b.ne .chk_c8
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c9
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c9
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .chk_c5
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup

    // Check C3: o2 has lane (fmul/fmla/fmls by element)
    ldr x6, [x24, a64_enc.AO_D]
    cbnz x6, .do_c3

    ldr x6, [x22, a64_enc.AO_C] // arr
    cbz x6, .te_unsup
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    mov x0, x6
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // Bitwise 3-same (sz == 0)
    cbnz x27, .c2_int
    mov x0, x20
    adr x1, t_bw3
    bl lookup_tbl
    cbz x0, .c2_int
    lsr x4, x1, 2               // u
    and x5, x1, 3               // bw_sz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, 0x03 << 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_int:
    mov x0, x20
    adr x1, t_i3
    bl lookup_tbl
    cbz x0, .c2_fp
    tbz x1, 16, .c2_i_ok
    cmp x27, 3
    b.eq .te_unsup
.c2_i_ok:
    ubfx x4, x1, 8, 1           // u
    and x5, x1, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x5, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_fp:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2S
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_4S
    b.eq .c2_fp_chk
    cmp x6, a64_enc.ARR_2D
    b.ne .c2_perm
.c2_fp_chk:
    mov x0, x20
    adr x1, t_f3
    bl lookup_tbl
    cbz x0, .c2_perm
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2D
    cset x7, eq                 // sz_lo
    ubfx x4, x1, 16, 1          // u
    ubfx x5, x1, 8, 1           // sz_hi
    and x8, x1, 0x1f            // op5
    orr x5, x7, x5, lsl 1       // fsz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 1 << 21
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x8, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

.c2_perm:
    mov x0, x20
    adr x1, t_perm
    bl lookup_tbl
    cbz x0, .te_unsup
    cmp x27, 3
    b.ne .c2_p_ok
    cbz x26, .te_unsup
.c2_p_ok:
    lsl x2, x26, 30
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    ldr x6, [x24, a64_enc.AO_B]
    orr x2, x2, x6, lsl 16
    orr x2, x2, x1, lsl 12
    orr x2, x2, 2 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // C3. Vector FP by element: fmul/fmla/fmls vD.2s/4s/2d, vN.arr, vM.s/d[idx]
.do_c3:
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    mov x26, 1                  // op4: fmla=1, fmls=5, fmul=9
    mov x0, x20
    adr x1, m_fmla
    bl sys.streq
    cbnz x0, .c3_go
    mov x26, 5
    mov x0, x20
    adr x1, m_fmls
    bl sys.streq
    cbnz x0, .c3_go
    mov x26, 9
    mov x0, x20
    adr x1, m_fmul
    bl sys.streq
    cbz x0, .te_unsup
.c3_go:
    ldr x6, [x22, a64_enc.AO_C] // arr
    ldr x7, [x24, a64_enc.AO_E] // lane_sz
    ldr x8, [x24, a64_enc.AO_F] // lane_idx
    ldr x9, [x24, a64_enc.AO_B] // rm
    cmp x6, a64_enc.ARR_2D
    b.eq .c3_d
    cmp x7, 2
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_2S
    b.eq .c3_s
    cmp x6, a64_enc.ARR_4S
    b.ne .te_unsup
.c3_s:
    cmp x9, 16
    b.ge .te_unsup
    cmp x6, a64_enc.ARR_4S
    cset x10, eq                // Q
    mov x11, 2                  // sz
    and x12, x8, 1              // L
    ubfx x13, x8, 1, 1          // H
    b .c3_emit
.c3_d:
    cmp x7, 3
    b.ne .te_unsup
    mov x10, 1                  // Q
    mov x11, 3                  // sz
    mov x12, 0                  // L
    and x13, x8, 1              // H
.c3_emit:
    ubfx x14, x9, 4, 1          // M
    and x15, x9, 15             // rm4
    lsl x2, x10, 30
    orr x2, x2, 0x0f << 24
    orr x2, x2, x11, lsl 22
    orr x2, x2, x12, lsl 21
    orr x2, x2, x14, lsl 20
    orr x2, x2, x15, lsl 16
    orr x2, x2, x26, lsl 12
    orr x2, x2, x13, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C5 & C6: 3-op vector with immediate o2
.chk_c5:
    cmp x4, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    mov x0, x6
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // Check C5: cmeq/cmgt/cmge/cmle/cmlt vD, vN, #0
    mov x8, 0                   // (u<<8)|op5
    mov x0, x20
    adr x1, m_cmgt
    bl sys.streq
    mov x8, 0x08
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmge
    bl sys.streq
    mov x8, (1<<8)|0x08
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmeq
    bl sys.streq
    mov x8, 0x09
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmle
    bl sys.streq
    mov x8, (1<<8)|0x09
    cbnz x0, .c5_go
    mov x0, x20
    adr x1, m_cmlt
    bl sys.streq
    mov x8, 0x0a
    cbz x0, .chk_c6
.c5_go:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    orr x0, x0, x1
    cbnz x0, .te_unsup
    ubfx x4, x8, 8, 1           // u
    and x5, x8, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 0x10 << 17
    orr x2, x2, x5, lsl 12
    orr x2, x2, 2 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // C6: shl, sshr, ushr, sli, sri
.chk_c6:
    // Encode info in x8: bit12=is_left, bit8=u, bits0..4=op5
    mov x0, x20
    adr x1, m_shl
    bl sys.streq
    mov x8, (1<<12)|(0<<8)|0x0a
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_sli
    bl sys.streq
    mov x8, (1<<12)|(1<<8)|0x0a
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_sshr
    bl sys.streq
    mov x8, (0<<12)|(0<<8)|0x00
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_ushr
    bl sys.streq
    mov x8, (0<<12)|(1<<8)|0x00
    cbnz x0, .c6_go
    mov x0, x20
    adr x1, m_sri
    bl sys.streq
    mov x8, (0<<12)|(1<<8)|0x08
    cbz x0, .te_unsup
.c6_go:
    str x8, [sp, -16]!
    ldr x0, [x24, a64_enc.AO_E]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .te_fail
    mov x9, 8
    lsl x9, x9, x27             // ebits = 8 << sz
    tbz x8, 12, .c6_right
    cmp x0, 0
    b.lt .te_unsup
    cmp x0, x9
    b.ge .te_unsup
    add x10, x9, x0             // imm7 = ebits + sh
    b .c6_emit
.c6_right:
    cmp x0, 1
    b.lt .te_unsup
    cmp x0, x9
    b.gt .te_unsup
    lsl x10, x9, 1
    sub x10, x10, x0            // imm7 = 2*ebits - sh
.c6_emit:
    ubfx x4, x8, 8, 1           // u
    and x5, x8, 0x1f            // op5
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0f << 24
    orr x2, x2, x10, lsl 16
    orr x2, x2, x5, lsl 11
    orr x2, x2, 1 << 10
    ldr x6, [x23, a64_enc.AO_B]
    orr x2, x2, x6, lsl 5
    ldr x6, [x22, a64_enc.AO_B]
    orr x2, x2, x6
    b .te_ok

    // C9. tbl vD.8b/16b, {vN.16b, ...}, vM.8b/16b
.chk_c9:
    mov x0, x20
    adr x1, m_tbl
    bl sys.streq
    cbz x0, .te_unsup
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_VLIST
    b.ne .te_unsup
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x8, [x23, a64_enc.AO_C]
    cmp x8, a64_enc.ARR_16B
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_8B
    b.eq .c9_go
    cmp x6, a64_enc.ARR_16B
    b.ne .te_unsup
.c9_go:
    cmp x6, a64_enc.ARR_16B
    cset x9, eq                 // Q
    ldr x10, [x23, a64_enc.AO_B]
    sub x10, x10, 1             // len = count - 1
    lsl x2, x9, 30
    orr x2, x2, 0x0e << 24
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x10, lsl 13
    ldr x4, [x23, a64_enc.AO_A]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // C8. ext vD.8b/16b, vN, vM, #imm
.chk_c8:
    cmp x21, 4
    b.ne .te_unsup
    mov x0, x20
    adr x1, m_ext
    bl sys.streq
    cbz x0, .te_unsup
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x24, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x4, [x25, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_IMM
    b.ne .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x5, [x24, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    ldr x7, [x23, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    ldr x7, [x24, a64_enc.AO_C]
    cmp x6, x7
    b.ne .te_unsup
    cmp x6, a64_enc.ARR_8B
    b.eq .c8_go
    cmp x6, a64_enc.ARR_16B
    b.ne .te_unsup
.c8_go:
    cmp x6, a64_enc.ARR_16B
    cset x26, eq                // Q
    ldr x0, [x25, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cbnz x1, .te_unsup
    mov x4, 7
    mov x5, 15
    cmp x26, 0
    csel x4, x5, x4, ne
    cmp x0, x4
    b.hi .te_unsup
    lsl x2, x26, 30
    movz x5, 0x2e00, lsl 16
    orr x2, x2, x5
    ldr x4, [x24, a64_enc.AO_B]
    orr x2, x2, x4, lsl 16
    orr x2, x2, x0, lsl 11
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

    // ==== C4 / C7 / C10 / C11 (2-operand NEON) ====
.chk_c4:
    ldr x4, [x22, a64_enc.AO_KIND]
    cmp x4, a64_enc.AOP_REG
    b.ne .te_unsup
    ldr x5, [x23, a64_enc.AO_KIND]
    cmp x5, a64_enc.AOP_IMM
    b.eq .chk_c11
    cmp x5, a64_enc.AOP_REG
    b.ne .te_unsup

    // Check C4: both RCLS_V with matching arr != 0
    ldr x6, [x22, a64_enc.AO_A]
    ldr x7, [x23, a64_enc.AO_A]
    cmp x6, a64_enc.RCLS_V
    b.ne .chk_c7
    cmp x7, a64_enc.RCLS_V
    b.ne .chk_c10
    ldr x8, [x22, a64_enc.AO_C]
    cbz x8, .chk_c10
    ldr x9, [x23, a64_enc.AO_C]
    cmp x8, x9
    b.ne .chk_c10
    mov x0, x8
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz

    // not/mvn/cnt (sz == 0)
    cbnz x27, .c4_abs
    mov x0, x20
    adr x1, m_not
    bl sys.streq
    cbnz x0, .c4_not
    mov x0, x20
    adr x1, m_mvn
    bl sys.streq
    cbnz x0, .c4_not
    mov x0, x20
    adr x1, m_cnt
    bl sys.streq
    cbz x0, .c4_rev16
    movz x2, 0x5800
    movk x2, 0x0e20, lsl 16
    b .c4_pack
.c4_not:
    movz x2, 0x5800
    movk x2, 0x2e20, lsl 16
    b .c4_pack
.c4_rev16:
    mov x0, x20
    adr x1, m_rev16
    bl sys.streq
    cbz x0, .c4_abs
    movz x2, 0x1800
    movk x2, 0x0e20, lsl 16
    b .c4_pack

.c4_abs:
    mov x0, x20
    adr x1, m_abs
    bl sys.streq
    cbnz x0, .c4_abs_e
    mov x0, x20
    adr x1, m_neg
    bl sys.streq
    cbnz x0, .c4_neg_e
    mov x0, x20
    adr x1, m_rev64
    bl sys.streq
    cbnz x0, .c4_r64_e
    mov x0, x20
    adr x1, m_rev32
    bl sys.streq
    cbz x0, .c4_fp
    cmp x27, 2
    b.ge .te_unsup
    movz x2, 0x0800
    movk x2, 0x2e20, lsl 16
    orr x2, x2, x27, lsl 22
    b .c4_pack
.c4_r64_e:
    cmp x27, 3
    b.ge .te_unsup
    movz x2, 0x0800
    movk x2, 0x0e20, lsl 16
    orr x2, x2, x27, lsl 22
    b .c4_pack
.c4_abs_e:
    movz x2, 0xb800
    movk x2, 0x0e20, lsl 16
    orr x2, x2, x27, lsl 22
    b .c4_pack
.c4_neg_e:
    movz x2, 0xb800
    movk x2, 0x2e20, lsl 16
    orr x2, x2, x27, lsl 22
.c4_pack:
    orr x2, x2, x26, lsl 30
    ldr x4, [x23, a64_enc.AO_B]
    orr x2, x2, x4, lsl 5
    ldr x4, [x22, a64_enc.AO_B]
    orr x2, x2, x4
    b .te_ok

.c4_fp:
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2S
    b.eq .c4_fp_ok
    cmp x6, a64_enc.ARR_4S
    b.eq .c4_fp_ok
    cmp x6, a64_enc.ARR_2D
    b.ne .te_unsup
.c4_fp_ok:
    mov x0, x20
    adr x1, t_vf2
    bl lookup_tbl
    cbz x0, .te_unsup
    ldr x6, [x22, a64_enc.AO_C]
    cmp x6, a64_enc.ARR_2D
    cset x7, eq                 // sz_lo
    ubfx x4, x1, 16, 1          // u
    ubfx x5, x1, 8, 1           // sz_hi
    and x8, x1, 0x1f            // op5
    orr x5, x7, x5, lsl 1       // fsz
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x5, lsl 22
    orr x2, x2, 0x10 << 17
    orr x2, x2, x8, lsl 12
    orr x2, x2, 2 << 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

    // C7. Across-lanes reductions: addv, smaxv, sminv, umaxv, uminv
.chk_c7:
    mov x0, x6
    bl is_fp_scalar
    cbz x0, .chk_c10_mv
    cmp x7, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x8, [x23, a64_enc.AO_C]
    cbz x8, .te_unsup
    mov x0, x8
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    cmp x27, 3
    b.eq .te_unsup
    cmp x27, 2
    b.ne .c7_cls
    cbz x26, .te_unsup
.c7_cls:
    add x4, x27, a64_enc.RCLS_B
    ldr x6, [x22, a64_enc.AO_A]
    cmp x6, x4
    b.ne .te_unsup
    // (u<<8) | op5
    mov x0, x20
    adr x1, m_addv
    bl sys.streq
    mov x8, 0x1b
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_smaxv
    bl sys.streq
    mov x8, 0x0a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_umaxv
    bl sys.streq
    mov x8, (1<<8)|0x0a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_sminv
    bl sys.streq
    mov x8, 0x1a
    cbnz x0, .c7_go
    mov x0, x20
    adr x1, m_uminv
    bl sys.streq
    mov x8, (1<<8)|0x1a
    cbz x0, .te_unsup
.c7_go:
    ubfx x4, x8, 8, 1
    and x5, x8, 0x1f
    lsl x2, x26, 30
    orr x2, x2, x4, lsl 29
    orr x2, x2, 0x0e << 24
    orr x2, x2, x27, lsl 22
    orr x2, x2, 0x18 << 17
    orr x2, x2, x5, lsl 12
    orr x2, x2, 2 << 10
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

    // C10. dup / ins / umov / smov
.chk_c10:
    mov x0, x20
    adr x1, m_dup
    bl sys.streq
    cbnz x0, .c10_dup
    mov x0, x20
    adr x1, m_ins
    bl sys.streq
    cbnz x0, .c10_ins
    b .te_unsup

.c10_dup:
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .c10_dup_el
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq
    cmp x27, 3
    cset x6, eq
    cmp x5, x6
    b.ne .te_unsup
    mov x7, 1
    lsl x7, x7, x27             // imm5 = 1 << sz
    movz x2, 0x0c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x7, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_dup_el:
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x5, [x23, a64_enc.AO_E] // lane_sz
    cmp x5, x27
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_F] // lane_idx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x6, x6, x8              // imm5
    movz x2, 0x0400
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x9, [x23, a64_enc.AO_B]
    orr x2, x2, x9, lsl 5
    ldr x9, [x22, a64_enc.AO_B]
    orr x2, x2, x9
    b .te_ok

.c10_ins:
    ldr x4, [x22, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x27, [x22, a64_enc.AO_E] // sz
    ldr x6, [x22, a64_enc.AO_F]  // lidx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x26, x6, x8              // imm5
    ldr x0, [x23, a64_enc.AO_A]
    bl a64_enc.is_zr_gp
    cbz x0, .c10_ins_el
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq
    cmp x27, 3
    cset x6, eq
    cmp x5, x6
    b.ne .te_unsup
    movz x2, 0x1c00
    movk x2, 0x4e00, lsl 16
    orr x2, x2, x26, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_ins_el:
    ldr x4, [x23, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    ldr x5, [x23, a64_enc.AO_E]
    cmp x5, x27
    b.ne .te_unsup
    ldr x6, [x23, a64_enc.AO_F]
    lsl x6, x6, x27             // imm4 = src_idx << sz
    movz x2, 0x0400
    movk x2, 0x6e00, lsl 16
    orr x2, x2, x26, lsl 16
    orr x2, x2, x6, lsl 11
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok

.chk_c10_mv:
    // umov / smov Rd, vN.<b|h|s|d>[idx]
    mov x0, x6
    bl a64_enc.is_zr_gp
    cbz x0, .te_unsup
    cmp x7, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x4, [x23, a64_enc.AO_D]
    cbz x4, .te_unsup
    mov x26, 0                  // is_s
    mov x0, x20
    adr x1, m_umov
    bl sys.streq
    cbnz x0, .c10_mv_go
    mov x26, 1
    mov x0, x20
    adr x1, m_smov
    bl sys.streq
    cbz x0, .te_unsup
.c10_mv_go:
    ldr x27, [x23, a64_enc.AO_E] // sz
    ldr x6, [x23, a64_enc.AO_F]  // lidx
    add x7, x27, 1
    lsl x6, x6, x7
    mov x8, 1
    lsl x8, x8, x27
    orr x6, x6, x8              // imm5
    ldr x4, [x22, a64_enc.AO_A]
    cmp x4, a64_enc.RCLS_X
    cset x5, eq                 // is64
    cbnz x26, .c10_smov
    cmp x27, 3
    cset x7, eq
    cmp x5, x7
    b.ne .te_unsup
    movz x2, 0x3c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x7, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok
.c10_smov:
    cmp x27, 3
    b.eq .te_unsup
    cbnz x5, .c10_sm_ok
    cmp x27, 2
    b.eq .te_unsup
.c10_sm_ok:
    movz x2, 0x2c00
    movk x2, 0x0e00, lsl 16
    orr x2, x2, x5, lsl 30
    orr x2, x2, x6, lsl 16
    ldr x8, [x23, a64_enc.AO_B]
    orr x2, x2, x8, lsl 5
    ldr x8, [x22, a64_enc.AO_B]
    orr x2, x2, x8
    b .te_ok

    // C11. movi vD.<arr>, #imm8 (and movi vD.2d, #0)
.chk_c11:
    mov x0, x20
    adr x1, m_movi
    bl sys.streq
    cbz x0, .te_unsup
    ldr x5, [x22, a64_enc.AO_A]
    cmp x5, a64_enc.RCLS_V
    b.ne .te_unsup
    ldr x0, [x22, a64_enc.AO_C]
    bl vec_arr_info
    cbz x0, .te_unsup
    mov x26, x1                 // Q
    mov x27, x2                 // sz
    ldr x0, [x23, a64_enc.AO_E]
    bl expr.eval
    cbz x3, .te_fail
    cmp x27, 3
    b.ne .c11_bhs
    orr x4, x0, x1
    cbnz x4, .te_unsup
    cbz x26, .te_unsup
    movz x2, 0xe400
    movk x2, 0x6f00, lsl 16
    ldr x5, [x22, a64_enc.AO_B]
    orr x2, x2, x5
    b .te_ok
.c11_bhs:
    cbnz x1, .te_unsup
    cmp x0, 255
    b.hi .te_unsup
    ubfx x4, x0, 5, 3           // abc
    and x5, x0, 31              // defgh
    mov x6, 0x0e
    cbz x27, .c11_emit
    mov x6, 0x08
    cmp x27, 1
    b.eq .c11_emit
    mov x6, 0x00
.c11_emit:
    movz x2, 0x0400
    movk x2, 0x0f00, lsl 16
    orr x2, x2, x26, lsl 30
    orr x2, x2, x4, lsl 16
    orr x2, x2, x6, lsl 12
    orr x2, x2, x5, lsl 5
    ldr x7, [x22, a64_enc.AO_B]
    orr x2, x2, x7

.te_ok:
    mov x0, 1
    mov x1, 1
    b .te_ret
.te_unsup:
    ldr x0, [x19, a64_enc.AI_FILE]
    ldr x1, [x19, a64_enc.AI_LINE]
    adr x2, .m_unsup
    bl sys.diag_err
.te_fail:
    mov x0, 1
    mov x1, 0
    mov x2, 0
.te_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
.m_unsup: byte "unknown or unsupported AArch64 FP/NEON instruction/operand form", 0

// ============================================================
// SECTION 3: FP & NEON Disassembler
// ============================================================
align 4
// out_freg(w0=ch('b'|'h'|'s'|'d'|'q'), x1=rnum)
out_freg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    and x19, x1, 31
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// out_vreg(x0=rnum, x1=Q, x2=sz) -> "v<r>.<arr>"
out_vreg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    and x19, x0, 31
    and x20, x1, 1
    and x21, x2, 3
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    orr x3, x21, x20, lsl 2
    adr x4, t_arr_names
    ldr x0, [x4, x3, lsl 3]
    bl sys.out_cstr
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// out_vlane(x0=rnum, x1=lsz(0..3), x2=lidx) -> "v<r>.<c>[<idx>]"
out_vlane:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    and x19, x0, 31
    and x20, x1, 3
    mov x21, x2
    mov w0, 'v'
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    mov w0, '.'
    bl sys.out_push_byte
    adr x3, .lc_chars
    ldrb w0, [x3, x20]
    bl sys.out_push_byte
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x21
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.lc_chars: byte "bhsd"

align 4
// out_vlist(x0=first, x1=cnt, x2=Q, x3=sz) -> "{v0.16b, ...}"
out_vlist:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // first
    mov x20, x1                 // cnt
    mov x21, x2                 // Q
    mov x22, x3                 // sz
    mov w0, '{'
    bl sys.out_push_byte
    mov x23, 0
.ovl_lp:
    cmp x23, x20
    b.ge .ovl_end
    cbz x23, .ovl_reg
    bl a64_dis.out_comma
.ovl_reg:
    add x0, x19, x23
    and x0, x0, 31
    mov x1, x21
    mov x2, x22
    bl out_vreg
    add x23, x23, 1
    b .ovl_lp
.ovl_end:
    mov w0, '}'
    bl sys.out_push_byte
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// out_v3(x0=mnem, x1=rd, x2=rn, x3=rm, x4=Q, x5=sz)
out_v3:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    mov x23, x5
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x19
    mov x1, x22
    mov x2, x23
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x20
    mov x1, x22
    mov x2, x23
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl out_vreg
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// out_v2(x0=mnem, x1=rd, x2=rn, x3=Q, x4=sz)
out_v2:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x19
    mov x1, x21
    mov x2, x22
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl out_vreg
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// disasm_fp_simd(w0=word, x1=pc) -> x0=handled(1/0)
disasm_fp_simd:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov w19, w0                 // word
    mov x20, x1                 // pc
    and x21, x19, 31            // rd
    ubfx x22, x19, 5, 5         // rn
    ubfx x23, x19, 16, 5        // rm
    ubfx x24, x19, 10, 5        // ra

    // 1. FP/SIMD Load literal: (w & 0x3F000000) == 0x1C000000
    movz x4, 0x3f00, lsl 16
    and x5, x19, x4
    movz x6, 0x1c00, lsl 16
    cmp x5, x6
    b.ne .d2
    lsr x25, x19, 30            // opc
    cmp x25, 3
    b.ge .d2
    adr x0, m_ldr
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .sdq_ch
    ldrb w0, [x4, x25]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 5, 19
    mov x1, 19
    bl a64_dis.sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .d_yes

    // 2. FP/SIMD Pair load/store: (w & 0x3E000000) == 0x2C000000
.d2:
    movz x4, 0x3e00, lsl 16
    and x5, x19, x4
    movz x6, 0x2c00, lsl 16
    cmp x5, x6
    b.ne .d3
    lsr x25, x19, 30            // opc
    cmp x25, 3
    b.ge .d3
    ubfx x26, x19, 23, 2        // mode
    ubfx x27, x19, 22, 1        // is_load
    cbnz x26, .d2_p
    adr x0, m_stnp
    adr x1, m_ldnp
    cmp x27, 0
    csel x0, x1, x0, ne
    b .d2_m
.d2_p:
    adr x0, m_stp
    adr x1, m_ldp
    cmp x27, 0
    csel x0, x1, x0, ne
.d2_m:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .sdq_ch
    ldrb w27, [x4, x25]         // pfx char
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w27
    mov x1, x24                 // rt2
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x0, x19, 15, 7
    mov x1, 7
    bl a64_dis.sign_ext
    add x4, x25, 2
    lsl x25, x0, x4             // signed off
    cmp x26, 1
    b.eq .d2_post
    cbz x25, .d2_rb
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
.d2_rb:
    mov w0, ']'
    bl sys.out_push_byte
    cmp x26, 3
    b.ne .d_yes
    mov w0, '!'
    bl sys.out_push_byte
    b .d_yes
.d2_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    b .d_yes

    // 3. FP/SIMD Single-register Load/Store: (w & 0x3E000000) == 0x3C000000
.d3:
    movz x6, 0x3c00, lsl 16
    cmp x5, x6
    b.ne .d4
    lsr x25, x19, 30            // sz
    ubfx x26, x19, 22, 2        // opc
    cmp x26, 2
    b.lt .d3_ok
    cbnz x25, .d4
    mov x25, 4                  // shift = 4 (q)
.d3_ok:
    and x26, x26, 1             // is_load
    adr x4, .bhsdq_ch
    ldrb w27, [x4, x25]         // pfx char
    tbnz x19, 24, .d3_uoff
    // Reg offset: (w & 0x00200C00) == 0x00200800
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.eq .d3_reg
    // Unscaled / pre / post: bit 21 == 0
    tbnz x19, 21, .d4
    ubfx x4, x19, 10, 2         // mode
    cmp x4, 2
    b.eq .d4
    str x4, [sp, -16]!
    cbnz x4, .d3_pp_m
    adr x0, m_stur
    adr x1, m_ldur
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d3_pm_go
.d3_pp_m:
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
.d3_pm_go:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x0, x19, 12, 9
    mov x1, 9
    bl a64_dis.sign_ext
    mov x25, x0
    ldr x4, [sp], 16
    cmp x4, 1
    b.eq .d3_post
    cbz x4, .d3_unsc_off
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    mov w0, ']'
    bl sys.out_push_byte
    mov w0, '!'
    bl sys.out_push_byte
    b .d_yes
.d3_unsc_off:
    cbz x25, .d3_rb
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
.d3_rb:
    mov w0, ']'
    bl sys.out_push_byte
    b .d_yes
.d3_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl a64_dis.out_comma
    mov x0, x25
    bl sys.out_dec
    b .d_yes

.d3_uoff:
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    ubfx x4, x19, 10, 12
    lsl x4, x4, x25
    cbz x4, .d3_rb
    str x4, [sp, -16]!
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .d3_rb

.d3_reg:
    // ARMv8 register-offset option ([15:13]) must be 010(uxtw), 011(lsl), 110(sxtw), or 111(sxtx)
    ubfx x4, x19, 13, 3
    and x5, x4, 3
    cmp x5, 2
    b.lo .d4
    adr x0, m_str
    adr x1, m_ldr
    cmp x26, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w27
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    ubfx x26, x19, 13, 3        // opt
    mov x0, x23
    mov x1, 0
    cmp x26, 3
    b.eq .d3_r64
    cmp x26, 7
    b.ne .d3_rgo
.d3_r64:
    mov x1, 1
.d3_rgo:
    mov x2, 0
    bl a64_dis.out_reg
    ubfx x27, x19, 12, 1        // S
    cmp x26, 3
    b.ne .d3_rext
    cbz x27, .d3_rb
    adr x0, a64_dis.t_s_lsl_sp
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_dec
    b .d3_rb
.d3_rext:
    bl a64_dis.out_comma
    adr x4, a64_dis.t_ext_names
    ldr x0, [x4, x26, lsl 3]
    bl sys.out_cstr
    cbz x27, .d3_rb
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    bl sys.out_dec
    b .d3_rb

    // 4. Structure ld1 / st1: (w & 0xBF200000) == 0x0C000000
.d4:
    movz x4, 0xbf20, lsl 16
    and x5, x19, x4
    movz x6, 0x0c00, lsl 16
    cmp x5, x6
    b.ne .d5
    tbnz x19, 23, .d4_op
    cbnz x23, .d5
.d4_op:
    ubfx x4, x19, 12, 4         // op4
    mov x25, 1
    cmp x4, 0x7
    b.eq .d4_cnt
    mov x25, 2
    cmp x4, 0xa
    b.eq .d4_cnt
    mov x25, 3
    cmp x4, 0x6
    b.eq .d4_cnt
    mov x25, 4
    cmp x4, 0x2
    b.ne .d5
.d4_cnt:
    ubfx x26, x19, 30, 1        // Q
    ubfx x27, x19, 10, 2        // sz
    adr x0, m_st1
    adr x1, m_ld1
    tst x19, 1 << 22
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, x26
    mov x3, x27
    bl out_vlist
    bl a64_dis.out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl a64_dis.out_reg
    mov w0, ']'
    bl sys.out_push_byte
    tbz x19, 23, .d_yes
    bl a64_dis.out_comma
    cmp x23, 31
    b.ne .d4_preg
    mov x4, 8
    mov x5, 16
    cmp x26, 0
    csel x4, x5, x4, ne
    mul x0, x25, x4
    bl sys.out_dec
    b .d_yes
.d4_preg:
    mov x0, x23
    mov x1, 1
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes

    // 5. Scalar FP 3-source FMA: (w & 0xFF000000) == 0x1F000000
.d5:
    movz x4, 0xff00, lsl 16
    and x5, x19, x4
    movz x6, 0x1f00, lsl 16
    cmp x5, x6
    b.ne .d6
    ubfx x25, x19, 22, 2
    cmp x25, 2
    b.ge .d6
    adr x4, .sdq_ch
    ldrb w26, [x4, x25]
    ubfx x5, x19, 21, 1
    ubfx x6, x19, 15, 1
    orr x5, x6, x5, lsl 1
    adr x4, .fma_names
    ldr x0, [x4, x5, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x24
    bl out_freg
    b .d_yes

    // 6. Scalar FP 2-src, 1-src, cmp, csel, imm8, GP<->FP: (w & 0x7F200000) == 0x1E200000
.d6:
    movz x4, 0x7f20, lsl 16
    and x5, x19, x4
    movz x6, 0x1e20, lsl 16
    cmp x5, x6
    b.ne .d7
    ubfx x25, x19, 22, 2        // ftype
    cmp x25, 2
    b.ge .d7
    adr x4, .sdq_ch
    ldrb w26, [x4, x25]         // 's' or 'd'
    lsr x27, x19, 31            // sf

    cbnz x27, .d6_gp
    // 2-src arithmetic: (w & 0x00200C00) == 0x00200800
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_csel
    ubfx x7, x19, 12, 4
    cmp x7, 8
    b.ge .d6_csel
    adr x4, t_sf2_names
    ldr x0, [x4, x7, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    b .d_yes

.d6_csel:
    movz x6, 0x0c00
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_cmp
    adr x0, m_fcsel
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 12, 4
    bl a64_dis.out_cond
    b .d_yes

.d6_cmp:
    movz x4, 0xfc07
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x2000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_imm8
    tbnz x19, 3, .d6_cmpz
    adr x0, m_fcmp
    adr x1, m_fcmpe
    tst x19, 0x10
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x22
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x23
    bl out_freg
    b .d_yes
.d6_cmpz:
    cbnz x23, .d_no
    adr x0, m_fcmp
    adr x1, m_fcmpe
    tst x19, 0x10
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x22
    bl out_freg
    adr x0, .s_cm_z
    bl sys.out_cstr
    b .d_yes

.d6_imm8:
    movz x4, 0x1fe0
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x1000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_1src
    adr x0, m_fmov
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    ubfx x0, x19, 13, 8
    bl ieee.out_fp_imm8
    b .d_yes

.d6_1src:
    movz x4, 0x7c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x4000
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d6_gp
    ubfx x7, x19, 15, 6         // opc
    cbnz x25, .d6_cvt_sd
    cmp x7, 5
    b.ne .d6_1m
    adr x0, m_fcvt
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 'd'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 's'
    mov x1, x22
    bl out_freg
    b .d_yes
.d6_cvt_sd:
    cmp x7, 4
    b.ne .d6_1m
    adr x0, m_fcvt
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, 's'
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, 'd'
    mov x1, x22
    bl out_freg
    b .d_yes
.d6_1m:
    cmp x7, 11
    b.hi .d6_gp
    adr x4, .sf1_names
    ldr x0, [x4, x7, lsl 3]
    cbz x0, .d6_gp
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes

.d6_gp:
    movz x4, 0xfc00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .d7
    ubfx x7, x19, 19, 2         // rmode
    ubfx x8, x19, 16, 3         // opc
    cbnz x7, .d6_f2i
    cmp x8, 2
    b.eq .d6_scvtf
    cmp x8, 3
    b.eq .d6_ucvtf
    cmp x27, x25
    b.ne .d7
    cmp x8, 6
    b.eq .d6_fm_gf
    cmp x8, 7
    b.ne .d7
    adr x0, m_fmov
    b .d6_i2f_emit
.d6_scvtf:
    adr x0, m_scvtf
    b .d6_i2f_emit
.d6_ucvtf:
    adr x0, m_ucvtf
.d6_i2f_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov w0, w26
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d6_f2i:
    cmp x7, 3
    b.ne .d7
    cmp x8, 1
    b.hi .d7
    adr x0, m_fcvtzs
    adr x1, m_fcvtzu
    cmp x8, 0
    csel x0, x1, x0, ne
    b .d6_gf_emit
.d6_fm_gf:
    adr x0, m_fmov
.d6_gf_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x27
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    mov w0, w26
    mov x1, x22
    bl out_freg
    b .d_yes

    // ==== 7. NEON Vector Instructions ====
.d7:
    ubfx x25, x19, 30, 1        // Q
    ubfx x26, x19, 29, 1        // U
    ubfx x27, x19, 22, 2        // sz

    // 7a. ext: (w & 0xBFE08400) == 0x2E000000 (for Q=0 .8b, imm4 must be < 8)
    movz x4, 0x8400
    movk x4, 0xbfe0, lsl 16
    and x5, x19, x4
    movz x6, 0x2e00, lsl 16
    cmp x5, x6
    b.ne .d7b
    cbnz x25, .d7a_ok
    tst x19, 1 << 14            // imm4[3] must be 0 when Q=0
    b.ne .d7b
.d7a_ok:
    adr x0, m_ext
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, 0
    bl out_v3
    bl a64_dis.out_comma
    ubfx x0, x19, 11, 4
    bl sys.out_dec
    b .d_yes

    // 7b. tbl: (w & 0xBFE09C00) == 0x0E000000
.d7b:
    movz x4, 0x9c00
    movk x4, 0xbfe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7c
    adr x0, m_tbl
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 0
    bl out_vreg
    bl a64_dis.out_comma
    mov x0, x22
    ubfx x1, x19, 13, 2
    add x1, x1, 1
    mov x2, 1                   // 16b
    mov x3, 0
    bl out_vlist
    bl a64_dis.out_comma
    mov x0, x23
    mov x1, x25
    mov x2, 0
    bl out_vreg
    b .d_yes

    // 7c. Permutes: (w & 0xBF208C00) == 0x0E000800
.d7c:
    movz x4, 0x8c00
    movk x4, 0xbf20, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7d
    ubfx x7, x19, 12, 3
    adr x4, t_perm_names
    ldr x0, [x4, x7, lsl 3]
    cbz x0, .d7d
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    b .d_yes

    // 7d. Copy/lane ops: (w & 0x9FE00400) == 0x0E000400
.d7d:
    movz x4, 0x0400
    movk x4, 0x9fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e00, lsl 16
    cmp x5, x6
    b.ne .d7e
    ubfx x7, x19, 16, 5         // imm5
    cbz x7, .d7e
    // lsz = ctz(imm5)
    mov x8, 0
.d7d_ctz:
    cmp x8, 4
    b.ge .d7e
    lsr x9, x7, x8
    tbnz x9, 0, .d7d_got
    add x8, x8, 1
    b .d7d_ctz
.d7d_got:
    add x9, x8, 1
    lsr x9, x7, x9              // lidx
    ubfx x10, x19, 10, 6        // op_lo
    cbnz x26, .d7d_insel
    cmp x10, 0x03
    b.eq .d7d_dupgp
    cmp x10, 0x01
    b.eq .d7d_dupel
    cmp x10, 0x07
    b.eq .d7d_insgp
    cmp x10, 0x0f
    b.eq .d7d_umov
    cmp x10, 0x0b
    b.ne .d7e
    // smov
    stp x8, x9, [sp, -16]!
    adr x0, m_smov
    b .d7d_mv
.d7d_umov:
    stp x8, x9, [sp, -16]!
    adr x0, m_umov
.d7d_mv:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    mov x2, 0
    bl a64_dis.out_reg
    bl a64_dis.out_comma
    ldp x1, x2, [sp], 16
    mov x0, x22
    bl out_vlane
    b .d_yes
.d7d_dupgp:
    str x8, [sp, -16]!
    adr x0, m_dup
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    ldr x8, [sp], 16
    mov x0, x22
    cmp x8, 3
    cset x1, eq
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d7d_dupel:
    stp x8, x9, [sp, -16]!
    adr x0, m_dup
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp]
    bl out_vreg
    bl a64_dis.out_comma
    ldp x1, x2, [sp], 16
    mov x0, x22
    bl out_vlane
    b .d_yes
.d7d_insgp:
    cbz x25, .d7e
    stp x8, x9, [sp, -16]!
    adr x0, m_ins
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    ldp x1, x2, [sp]
    bl out_vlane
    bl a64_dis.out_comma
    ldp x8, x9, [sp], 16
    mov x0, x22
    cmp x8, 3
    cset x1, eq
    mov x2, 0
    bl a64_dis.out_reg
    b .d_yes
.d7d_insel:
    cbz x25, .d7e
    movz x4, 0x8400
    and x5, x19, x4
    cmp x5, 0x0400
    b.ne .d7e
    stp x8, x9, [sp, -16]!
    adr x0, m_ins
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    ldp x1, x2, [sp]
    bl out_vlane
    bl a64_dis.out_comma
    ldp x1, x9, [sp], 16
    ubfx x2, x19, 11, 4
    lsr x2, x2, x1
    mov x0, x22
    bl out_vlane
    b .d_yes

    // 7e. movi: (w & 0x9FF80C00) == 0x0F000400
.d7e:
    movz x4, 0x0c00
    movk x4, 0x9ff8, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7f
    ubfx x7, x19, 12, 4         // cmode
    ubfx x8, x19, 16, 3         // abc
    ubfx x9, x19, 5, 5          // defgh
    orr x8, x9, x8, lsl 5       // imm8
    cbz x26, .d7e_u0
    cbz x25, .d7f
    cmp x7, 0xe
    b.ne .d7f
    cbnz x8, .d7f
    mov x9, 3                   // 2d
    b .d7e_emit
.d7e_u0:
    mov x9, 0
    cmp x7, 0xe
    b.eq .d7e_emit
    mov x9, 1
    cmp x7, 0x8
    b.eq .d7e_emit
    mov x9, 2
    cbnz x7, .d7f
.d7e_emit:
    stp x8, x9, [sp, -16]!
    adr x0, m_movi
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x25
    ldr x2, [sp, 8]
    bl out_vreg
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .d_yes

    // 7f. Vector shift by immediate: (w & 0x9F800400) == 0x0F000400
.d7f:
    movz x4, 0x0400
    movk x4, 0x9f80, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0f00, lsl 16
    cmp x5, x6
    b.ne .d7g
    ubfx x7, x19, 19, 4         // immh
    cbz x7, .d7g
    ubfx x8, x19, 16, 7         // imm7
    ubfx x9, x19, 11, 5         // op5
    mov x10, 3
    cmp x7, 8
    b.ge .d7f_sz
    mov x10, 2
    cmp x7, 4
    b.ge .d7f_sz
    mov x10, 1
    cmp x7, 2
    b.ge .d7f_sz
    mov x10, 0
.d7f_sz:
    mov x11, 8
    lsl x11, x11, x10           // ebits
    cmp x9, 0x0a
    b.ne .d7f_r
    adr x0, m_shl
    adr x1, m_sli
    cmp x26, 0
    csel x0, x1, x0, ne
    sub x12, x8, x11            // sh = imm7 - ebits
    b .d7f_emit
.d7f_r:
    cbz x9, .d7f_sr
    cbz x26, .d7g
    cmp x9, 0x08
    b.ne .d7g
    adr x0, m_sri
    b .d7f_rcnt
.d7f_sr:
    adr x0, m_sshr
    adr x1, m_ushr
    cmp x26, 0
    csel x0, x1, x0, ne
.d7f_rcnt:
    lsl x12, x11, 1
    sub x12, x12, x8
.d7f_emit:
    str x12, [sp, -16]!
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x10
    bl out_v2
    bl a64_dis.out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .d_yes

    // 7g. Vector FP by element: (w & 0xBF800400) == 0x0F800000
.d7g:
    movz x4, 0x0400
    movk x4, 0xbf80, lsl 16
    and x5, x19, x4
    movz x6, 0x0f80, lsl 16
    cmp x5, x6
    b.ne .d7h
    ubfx x7, x19, 12, 4         // op4
    adr x0, m_fmla
    cmp x7, 1
    b.eq .d7g_go
    adr x0, m_fmls
    cmp x7, 5
    b.eq .d7g_go
    adr x0, m_fmul
    cmp x7, 9
    b.ne .d7h
.d7g_go:
    ubfx x8, x19, 22, 1         // esz (0=s, 1=d)
    cbz x8, .d7g_ok
    cbz x25, .d7h               // .1d (esz=1, Q=0) is unallocated
    tbnz x19, 21, .d7h          // esz=1 with L=1 is unallocated
.d7g_ok:
    add x9, x8, 2               // sz (2 or 3)
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x9
    stp x8, x9, [sp, -16]!
    bl out_v2
    bl a64_dis.out_comma
    ldp x8, x9, [sp], 16
    ubfx x4, x19, 20, 1         // M
    ubfx x5, x19, 16, 4         // rm4
    orr x0, x5, x4, lsl 4       // vrm
    ubfx x6, x19, 21, 1         // L
    ubfx x7, x19, 11, 1         // H
    orr x2, x6, x7, lsl 1       // (H<<1)|L
    cmp x8, 0
    csel x2, x7, x2, ne         // lidx
    mov x1, x9                  // lane_sz (2 or 3)
    bl out_vlane
    b .d_yes

    // 7h. Across-lanes reductions: (w & 0x9F3E0C00) == 0x0E300800
.d7h:
    movz x4, 0x0c00
    movk x4, 0x9f3e, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0e30, lsl 16
    cmp x5, x6
    b.ne .d7i
    cmp x27, 3
    b.ge .d7i
    ubfx x7, x19, 12, 5
    cbnz x26, .d7h_u1
    cmp x7, 0x1b
    b.ne .d7h_s
    adr x0, m_addv
    b .d7h_emit
.d7h_s:
    adr x0, m_smaxv
    cmp x7, 0x0a
    b.eq .d7h_emit
    adr x0, m_sminv
    cmp x7, 0x1a
    b.ne .d7i
    b .d7h_emit
.d7h_u1:
    adr x0, m_umaxv
    cmp x7, 0x0a
    b.eq .d7h_emit
    adr x0, m_uminv
    cmp x7, 0x1a
    b.ne .d7i
.d7h_emit:
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    adr x4, .bhsdq_ch
    ldrb w0, [x4, x27]
    mov x1, x21
    bl out_freg
    bl a64_dis.out_comma
    mov x0, x22
    mov x1, x25
    mov x2, x27
    bl out_vreg
    b .d_yes

    // 7i. Vector 2-reg misc: (w & 0x9F3E0C00) == 0x0E200800
.d7i:
    movz x6, 0x0800
    movk x6, 0x0e20, lsl 16
    cmp x5, x6
    b.ne .d7j
    ubfx x7, x19, 12, 5         // op5
    cbnz x27, .d7i_an
    cmp x7, 0x05
    b.ne .d7i_r16
    adr x0, m_cnt
    adr x1, m_not
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2
.d7i_r16:
    cbnz x26, .d7i_an
    cmp x7, 0x01
    b.ne .d7i_an
    adr x0, m_rev16
    b .d7i_v2
.d7i_an:
    cmp x7, 0x0b
    b.ne .d7i_rev
    adr x0, m_abs
    adr x1, m_neg
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2
.d7i_rev:
    cbnz x7, .d7i_cmp0
    adr x0, m_rev64
    adr x1, m_rev32
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2
.d7i_cmp0:
    cmp x7, 0x08
    b.ne .d7i_c9
    adr x0, m_cmgt
    adr x1, m_cmge
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2_z
.d7i_c9:
    cmp x7, 0x09
    b.ne .d7i_ca
    adr x0, m_cmeq
    adr x1, m_cmle
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_v2_z
.d7i_ca:
    cbnz x26, .d7i_fp
    cmp x7, 0x0a
    b.ne .d7i_fp
    adr x0, m_cmlt
.d7i_v2_z:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    adr x0, .s_cm_0
    bl sys.out_cstr
    b .d_yes
.d7i_v2:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x27
    bl out_v2
    b .d_yes
.d7i_fp:
    ubfx x8, x27, 1, 1          // sz_hi
    and x9, x27, 1              // sz_lo
    add x9, x9, 2               // fsz_out (2 or 3)
    cbz x8, .d7i_fp_hi0
    cmp x7, 0x0f
    b.ne .d7i_fsq
    adr x0, m_fabs
    adr x1, m_fneg
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_fp_e
.d7i_fsq:
    cmp x7, 0x1f
    b.ne .d7i_fcv
    cbz x26, .d7j
    adr x0, m_fsqrt
    b .d7i_fp_e
.d7i_fcv:
    cmp x7, 0x1b
    b.ne .d7j
    adr x0, m_fcvtzs
    adr x1, m_fcvtzu
    cmp x26, 0
    csel x0, x1, x0, ne
    b .d7i_fp_e
.d7i_fp_hi0:
    cmp x7, 0x1d
    b.ne .d7j
    adr x0, m_scvtf
    adr x1, m_ucvtf
    cmp x26, 0
    csel x0, x1, x0, ne
.d7i_fp_e:
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, x9
    bl out_v2
    b .d_yes

    // 7j. Vector 3-same (bitwise, integer, FP): (w & 0x9F200400) == 0x0E200400
.d7j:
    movz x4, 0x0400
    movk x4, 0x9f20, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0x0e20, lsl 16
    cmp x5, x6
    b.ne .d_no
    ubfx x7, x19, 11, 5         // op5
    cmp x7, 0x03
    b.ne .d7j_int
    // Bitwise 3-same
    cbnz x26, .d7j_bw
    cmp x27, 2
    b.ne .d7j_bw
    cmp x22, x23
    b.ne .d7j_bw
    adr x0, m_mov
    mov x1, x21
    mov x2, x22
    mov x3, x25
    mov x4, 0
    bl out_v2
    b .d_yes
.d7j_bw:
    orr x8, x27, x26, lsl 2
    adr x4, t_bw_names
    ldr x0, [x4, x8, lsl 3]
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, 0
    bl out_v3
    b .d_yes

.d7j_int:
    // Search t_i3 for matching (u, op5)
    adr x8, t_i3
.d7j_ilp:
    ldr x0, [x8]
    cbz x0, .d7j_fp
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7j_inx
    ubfx x11, x9, 8, 1
    cmp x11, x26
    b.eq .d7j_ihit
.d7j_inx:
    add x8, x8, 16
    b .d7j_ilp
.d7j_ihit:
    cmp x27, 3
    b.ne .d7j_iok
    cbz x25, .d_no              // .1d (sz=3, Q=0) is unallocated for vector 3-same
    tbnz x9, 16, .d_no          // no_d=1 rejects .2d (mul/mla/mls/smax/umax/smin/umin)
.d7j_iok:
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x27
    bl out_v3
    b .d_yes

.d7j_fp:
    ubfx x12, x27, 1, 1         // sz_hi
    and x13, x27, 1             // sz_lo
    add x13, x13, 2             // fsz (2 or 3)
    adr x8, t_f3
.d7j_flp:
    ldr x0, [x8]
    cbz x0, .d_no
    ldr x9, [x8, 8]
    and x10, x9, 0x1f
    cmp x10, x7
    b.ne .d7j_fnx
    ubfx x11, x9, 16, 1
    cmp x11, x26
    b.ne .d7j_fnx
    ubfx x11, x9, 8, 1
    cmp x11, x12
    b.eq .d7j_fhit
.d7j_fnx:
    add x8, x8, 16
    b .d7j_flp
.d7j_fhit:
    cmp x13, 3
    b.ne .d7j_fok
    cbz x25, .d_no              // .1d (fsz=3, Q=0) is unallocated for vector FP 3-same
.d7j_fok:
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x25
    mov x5, x13
    bl out_v3

.d_yes:
    mov x0, 1
    b .d_ret
.d_no:
    mov x0, 0
.d_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.sdq_ch:   byte "sdq"
.bhsdq_ch: byte "bhsdq"
.s_cm_z:   byte ", 0.0", 0
.s_cm_0:   byte ", 0", 0
align 8
.fma_names: qword m_fmadd, m_fmsub, m_fnmadd, m_fnmsub
.sf1_names:
    qword m_fmov, m_fabs, m_fneg, m_fsqrt, 0, 0, 0, 0
    qword m_frintn, m_frintp, m_frintm, m_frintz
