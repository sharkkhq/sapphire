// selfhost/shader.asm — First-class Portable GPU Shaders (shader compute ... end & emit ... as ...)
// Byte-for-byte mirror of src/shader.c and std/gpu/adreno/ir3.asm.
// x28 = State* throughout.

SHADER_INIT   = 32
SH_OPS_INIT   = 64
SH_ALIAS_INIT = 32

SH_VREG_MAX     = 32
SH_BUF_MAX      = 4
SH_UNIF_MAX     = 8
SH_CF_MAX_DEPTH = 16

SH_CMP_LT    = 0
SH_CMP_LE    = 1
SH_CMP_GT    = 2
SH_CMP_GE    = 3
SH_CMP_EQ    = 4
SH_CMP_NE    = 5
SH_CMP_COUNT = 6

SH_CMPTYPE_U32   = 0
SH_CMPTYPE_F32   = 1
SH_CMPTYPE_S32   = 2
SH_CMPTYPE_COUNT = 3

SH_SYS_LOCAL_ID_X  = 0
SH_SYS_WG_ID_X     = 3
SH_SYS_GLOBAL_ID_X = 6
SH_SYS_COUNT       = 9

SH_OP_END         = 0
SH_OP_MOV_IMM     = 1
SH_OP_MOV_UNIFORM = 2
SH_OP_MOV_SYS     = 3
SH_OP_ADD_U32     = 4
SH_OP_SUB_U32     = 5
SH_OP_MUL_U32     = 6
SH_OP_AND_U32     = 7
SH_OP_OR_U32      = 8
SH_OP_XOR_U32     = 9
SH_OP_SHL_U32_IMM = 10
SH_OP_SHR_U32_IMM = 11
SH_OP_ADD_U32_IMM = 12
SH_OP_AND_U32_IMM = 13
SH_OP_OR_U32_IMM  = 14
SH_OP_STORE_U32   = 15
SH_OP_LOAD_U32    = 16
SH_OP_MOV_REG     = 17
SH_OP_FADD        = 18
SH_OP_FSUB        = 19
SH_OP_FMUL        = 20
SH_OP_FMIN        = 21
SH_OP_FMAX        = 22
SH_OP_FMA         = 23
SH_OP_FNEG        = 24
SH_OP_FABS        = 25
SH_OP_FRCP        = 26
SH_OP_FRSQ        = 27
SH_OP_FSQRT       = 28
SH_OP_FFLOOR      = 29
SH_OP_U32_TO_F32  = 30
SH_OP_F32_TO_U32  = 31
SH_OP_S32_TO_F32  = 32
SH_OP_F32_TO_S32  = 33
SH_OP_IF          = 34
SH_OP_ELSE        = 35
SH_OP_ENDIF       = 36
SH_OP_WHILE_BEGIN = 37
SH_OP_WHILE_COND  = 38
SH_OP_WHILE_END   = 39

SH_ALIAS_VREG = 0
SH_ALIAS_BUF  = 1
SH_ALIAS_UNIF = 2

// ShaderDecl record (64 bytes, stored in State.shaders)
SD_MOD      = 0
SD_NAME     = 8
SD_LOCAL_X  = 16
SD_LOCAL_Y  = 24
SD_LOCAL_Z  = 32
SD_NUM_BUFS = 40
SD_OPS      = 48
SD_OP_LEN   = 56
SD_SIZE     = 64

// ShAlias entry (24 bytes)
SA_NAME  = 0
SA_KIND  = 8
SA_INDEX = 16
SA_SIZE  = 24

// ShaderMeta (96 bytes)
SMETA_SIZE       = 0
SMETA_INSTRLEN   = 8
SMETA_FULLREGS   = 16
SMETA_CONSTVEC4S = 24
SMETA_BUF_CBASE  = 32
SMETA_USER_CBASE = 40
SMETA_OP_COUNT   = 48
SMETA_NUM_BUFS   = 56
SMETA_LOCAL_X    = 64
SMETA_LOCAL_Y    = 72
SMETA_LOCAL_Z    = 80
SMETA_BSTACK     = 88
SMETA_TOTAL      = 96

// ir3 constants (matching src/shader.c & std/gpu/adreno/ir3.asm)
IR3_V0_BASE      = 4
IR3_SCR0_LO      = 20
IR3_SCR0_HI      = 36
IR3_WGID_X       = 192
IR3_P0_X         = 248
IR3_FULL_REGS_LO = 6
IR3_FULL_REGS_HI = 10
IR3_ALIGN        = 16

IR3_TYPE_F32     = 1
IR3_TYPE_U32     = 3
IR3_TYPE_S32     = 5

IR3_ADD_F        = 0
IR3_MIN_F        = 1
IR3_MAX_F        = 2
IR3_MUL_F        = 3
IR3_CMPS_F       = 5
IR3_ABSNEG_F     = 6
IR3_FLOOR_F      = 9
IR3_ADD_U        = 16
IR3_SUB_U        = 18
IR3_CMPS_U       = 20
IR3_CMPS_S       = 21
IR3_AND_B        = 28
IR3_OR_B         = 29
IR3_XOR_B        = 31
IR3_MUL_U24      = 48
IR3_MULL_U       = 50
IR3_SHL_B        = 54
IR3_SHR_B        = 55

IR3_CAT4_RCP     = 0
IR3_CAT4_RSQ     = 1
IR3_CAT4_SQRT    = 6

IR3_CF_IF         = 1
IR3_CF_IF_ELSE    = 2
IR3_CF_WHILE_HDR  = 3
IR3_CF_WHILE_COND = 4

align 4
// sh_ptr(x0=idx) -> x0=ShaderDecl*
sh_ptr:
    ldr x1, [x28, kyogre.ST_SHADERS]
    lsl x2, x0, 6               // * 64 (SD_SIZE)
    add x0, x1, x2
    ret

// find_decl(x0=mod_idx, x1=name) -> x0=idx or -1
find_decl:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x21, [x28, kyogre.ST_SHADER_LEN]
    mov x22, 0
.fd_lp:
    cmp x22, x21
    b.ge .fd_none
    mov x0, x22
    bl sh_ptr
    ldr x1, [x0, SD_MOD]
    cmp x1, x19
    b.ne .fd_nx
    ldr x0, [x0, SD_NAME]
    mov x1, x20
    bl sys.streq
    cbnz x0, .fd_hit
.fd_nx:
    add x22, x22, 1
    b .fd_lp
.fd_hit:
    mov x0, x22
    b .fd_ret
.fd_none:
    mov x0, -1
.fd_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// parse_raw_vreg(x0=cstr) -> x0=0..15 or -1
parse_raw_vreg:
    cbz x0, .prv_no
    ldrb w1, [x0]
    cmp w1, 'v'
    b.eq .prv_d
    cmp w1, 'V'
    b.ne .prv_no
.prv_d:
    ldrb w1, [x0, 1]
    cmp w1, '0'
    b.lt .prv_no
    cmp w1, '9'
    b.gt .prv_no
    sub w2, w1, '0'
    ldrb w3, [x0, 2]
    cbz w3, .prv_ok
    cbz w2, .prv_no             // reject leading zero like v01
    cmp w3, '0'
    b.lt .prv_no
    cmp w3, '9'
    b.gt .prv_no
    ldrb w4, [x0, 3]
    cbnz w4, .prv_no
    mov w5, 10
    mul w2, w2, w5
    sub w3, w3, '0'
    add w2, w2, w3
    cmp w2, SH_VREG_MAX
    b.hs .prv_no
.prv_ok:
    mov x0, x2
    ret
.prv_no:
    mov x0, -1
    ret

// is_sh_reserved(x0=cstr) -> x0=1/0
is_sh_reserved:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    bl parse_raw_vreg
    cmp x0, 0
    b.ge .isr_yes
    adr x20, sh_res_tbl
.isr_lp:
    ldr x1, [x20], 8
    cbz x1, .isr_no
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .isr_yes
    b .isr_lp
.isr_yes:
    mov x0, 1
    b .isr_ret
.isr_no:
    mov x0, 0
.isr_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// find_alias(x0=arr, x1=n, x2=name, x3=kind_or_neg1) -> x0=index or -1
find_alias:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // arr
    mov x20, x1                 // n
    mov x21, x2                 // name
    mov x22, x3                 // kind (-1 = any)
    mov x23, 0
.fa_lp:
    cmp x23, x20
    b.ge .fa_no
    mov x4, SA_SIZE
    madd x24, x23, x4, x19
    cmp x22, 0
    b.lt .fa_cmp
    ldr x5, [x24, SA_KIND]
    cmp x5, x22
    b.ne .fa_nx
.fa_cmp:
    ldr x0, [x24, SA_NAME]
    mov x1, x21
    bl sys.streq
    cbnz x0, .fa_hit
.fa_nx:
    add x23, x23, 1
    b .fa_lp
.fa_hit:
    ldr x0, [x24, SA_INDEX]
    b .fa_ret
.fa_no:
    mov x0, -1
.fa_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// resolve_vreg(x0=arr, x1=n, x2=name) -> x0=0..15 or -1
resolve_vreg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, x21
    bl parse_raw_vreg
    cmp x0, 0
    b.ge .rv_ret
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, SH_ALIAS_VREG
    bl find_alias
.rv_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// at_eol(x0=toks, x1=ntoks, x2=pos) -> x0=1/0
at_eol:
    stp x29, x30, [sp, -16]!
    cmp x2, x1
    b.ge .ae_yes
    mov x1, x2
    bl lexer.tok_ptr
    ldr x3, [x0, kyogre.TK_KIND]
    cbz x3, .ae_yes
    cmp x3, kyogre.TOK_NEWLINE
    b.eq .ae_yes
    mov x0, 0
    b .ae_ret
.ae_yes:
    mov x0, 1
.ae_ret:
    ldp x29, x30, [sp], 16
    ret

// sh_skip_line(x0=toks, x1=ntoks, x2=pos_ptr)
sh_skip_line:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
.sl_lp:
    ldr x2, [x21]
    cmp x2, x20
    b.ge .sl_done
    mov x0, x19
    mov x1, x2
    bl lexer.tok_ptr
    ldr x3, [x0, kyogre.TK_KIND]
    cbz x3, .sl_done
    cmp x3, kyogre.TOK_NEWLINE
    b.eq .sl_nl
    ldr x2, [x21]
    add x2, x2, 1
    str x2, [x21]
    b .sl_lp
.sl_nl:
    ldr x2, [x21]
    add x2, x2, 1
    str x2, [x21]
.sl_done:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// sh_expr_uses_binding(x0=expr, x1=aliases_buf, x2=alias_len) -> x0=1 if uses shader binding/vreg else 0
sh_expr_uses_binding:
    cbz x0, .seb_no
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    ldr x3, [x19, kyogre.EX_KIND]
    cmp x3, kyogre.EXPR_SYM
    b.eq .seb_sym
    cmp x3, kyogre.EXPR_UNARY
    b.eq .seb_un
    cmp x3, kyogre.EXPR_BINARY
    b.eq .seb_bin
    mov x0, 0
    b .seb_ret
.seb_sym:
    ldr x3, [x19, kyogre.EX_B]
    cbz x3, .seb_ret0
    mov x0, x3
    bl parse_raw_vreg
    cmp x0, 0
    b.ge .seb_ret1
    cbz x20, .seb_ret0
    mov x0, x20
    mov x1, x21
    ldr x2, [x19, kyogre.EX_B]
    mov x3, -1
    bl find_alias
    cmp x0, 0
    b.ge .seb_ret1
    b .seb_ret0
.seb_un:
    ldr x0, [x19, kyogre.EX_A]
    mov x1, x20
    mov x2, x21
    bl sh_expr_uses_binding
    b .seb_ret
.seb_bin:
    ldr x0, [x19, kyogre.EX_A]
    mov x1, x20
    mov x2, x21
    bl sh_expr_uses_binding
    cbnz x0, .seb_ret1
    ldr x0, [x19, kyogre.EX_B]
    mov x1, x20
    mov x2, x21
    bl sh_expr_uses_binding
    b .seb_ret
.seb_ret1:
    mov x0, 1
    b .seb_ret
.seb_ret0:
    mov x0, 0
.seb_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.seb_no:
    mov x0, 0
    ret

// sh_eval_const(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mid, x5=scope, x6=aliases_buf, x7=alias_len)
// -> x0=lo, x1=hi, x2=ok(1/0)
sh_eval_const:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x4                 // mid
    mov x20, x5                 // scope
    mov x21, x6                 // aliases_buf
    mov x22, x7                 // alias_len
    bl expr.parse
    cbz x0, .sec_fail
    mov x23, x0                 // expr*
    mov x1, x21
    mov x2, x22
    bl sh_expr_uses_binding
    cbnz x0, .sec_fail
    mov x0, x23
    mov x1, x19
    mov x2, x20
    bl core.eval_layout_int
    b .sec_ret
.sec_fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.sec_ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// sh_push_op(x0=ops_buf, x1=op_len_ptr, w2=op, w3=dst, w4=src0, w5=src1, w6=imm32) -> x0=1
// Dynamically grows ops_buf via [x1,-8]=ops_buf, [x1,0]=op_len, [x1,56]=op_cap (parse_decl frame).
sh_push_op:
    ldr x7, [x1]
    ldr x8, [x1, 56]
    cmp x7, x8
    b.lt .spo_write
    // Grow ops_buf: new_cap = cap * 2
    stp x29, x30, [sp, -64]!
    stp x1, x2, [sp, 16]
    stp x3, x4, [sp, 32]
    stp x5, x6, [sp, 48]
    lsl x8, x8, 1
    str x8, [x1, 56]
    lsl x0, x8, 3
    bl sys.alloc                // x0 = new_buf
    ldp x1, x2, [sp, 16]
    ldr x9, [x1, -8]            // old_buf
    ldr x7, [x1]                // op_len
    mov x10, 0
.spo_cp:
    cmp x10, x7
    b.ge .spo_cp_done
    ldr x11, [x9, x10, lsl 3]
    str x11, [x0, x10, lsl 3]
    add x10, x10, 1
    b .spo_cp
.spo_cp_done:
    str x0, [x1, -8]
    ldp x3, x4, [sp, 32]
    ldp x5, x6, [sp, 48]
    ldp x29, x30, [sp], 64
.spo_write:
    add x9, x0, x7, lsl 3
    strb w2, [x9, 0]
    strb w3, [x9, 1]
    strb w4, [x9, 2]
    strb w5, [x9, 3]
    str  w6, [x9, 4]
    add x7, x7, 1
    str x7, [x1]
    mov x0, 1
    ret

// sh_push_alias(x0=alias_buf_ptr(&[sp,160]), x1=name, x2=kind, x3=index)
// Expects [x0,0]=aliases_buf, [x0,8]=alias_len, [x0,96]=alias_cap (at [sp,256] in parse_decl).
sh_push_alias:
    ldr x5, [x0, 8]             // alias_len
    ldr x6, [x0, 96]            // alias_cap
    cmp x5, x6
    b.lt .spa_write
    // Grow aliases_buf: new_cap = cap * 2
    stp x29, x30, [sp, -48]!
    stp x0, x1, [sp, 16]
    stp x2, x3, [sp, 32]
    lsl x6, x6, 1
    str x6, [x0, 96]
    mov x7, SA_SIZE
    mul x0, x6, x7
    bl sys.alloc                // x0 = new_buf
    ldp x4, x1, [sp, 16]        // x4 = alias_buf_ptr
    ldr x8, [x4, 0]             // old_buf
    ldr x5, [x4, 8]             // alias_len
    mov x9, 0
    mov x10, SA_SIZE
.spa_cp:
    cmp x9, x5
    b.ge .spa_cp_done
    madd x11, x9, x10, x8
    madd x12, x9, x10, x0
    ldp x13, x14, [x11, 0]
    ldr x15, [x11, 16]
    stp x13, x14, [x12, 0]
    str x15, [x12, 16]
    add x9, x9, 1
    b .spa_cp
.spa_cp_done:
    str x0, [x4, 0]
    mov x0, x4
    ldp x2, x3, [sp, 32]
    ldp x29, x30, [sp], 48
.spa_write:
    ldr x7, [x0, 0]             // aliases_buf
    ldr x5, [x0, 8]             // alias_len
    mov x8, SA_SIZE
    madd x7, x5, x8, x7
    str x1, [x7, SA_NAME]
    str x2, [x7, SA_KIND]
    str x3, [x7, SA_INDEX]
    add x5, x5, 1
    str x5, [x0, 8]
    ret

// ============================================================================
// parse_decl(x0=mid, x1=scope, x2=toks, x3=ntoks, x4=pos_ptr, x5=file)
// Parses `shader compute <name>, local=(lx, ly, lz) ... end` and stores ShaderDecl.
// ============================================================================
parse_decl:
    stp x29, x30, [sp, -272]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Locals:
    // [sp,  88] = scope
    // [sp,  96] = sh_name
    // [sp, 104] = kw_line
    // [sp, 112] = local_x, [sp, 120] = local_y, [sp, 128] = local_z
    // [sp, 136] = num_bufs
    // [sp, 144] = ops_buf
    // [sp, 152] = op_len
    // [sp, 160] = aliases_buf
    // [sp, 168] = alias_len
    // [sp, 176] = had_err
    // [sp, 184] = closed
    // [sp, 192] = tmp0, [sp, 200] = tmp1
    // [sp, 208] = op_cap (must stay at [sp+152 + 56] for sh_push_op)
    // [sp, 216] = cf_depth, [sp, 224..239] = cf_stack[16], [sp, 240] = tmp2, [sp, 248] = tmp3
    // [sp, 256] = alias_cap (must stay at [sp+160 + 96] for sh_push_alias)
    mov x19, x0                 // mid
    str x1, [sp, 88]            // scope
    mov x20, x2                 // toks
    mov x21, x3                 // ntoks
    mov x22, x4                 // pos_ptr
    mov x23, x5                 // file

    // Capture kw_line & consume 'shader'
    ldr x1, [x22]
    mov x0, x20
    bl lexer.tok_ptr
    ldr x6, [x0, kyogre.TK_LINE]
    str x6, [sp, 104]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Expect 'compute'
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, sh_s_compute
    bl sys.strcaseeq
    cbz x0, .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Expect shader <name>
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x5, [x0, kyogre.TK_TEXT]
    str x5, [sp, 96]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Expect ',' 'local' '=' '('
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, sh_s_local
    bl sys.strcaseeq
    cbz x0, .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EQ
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_LPAREN
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Parse 3 local dimensions: lx, ly, lz
    mov x24, 0                  // d = 0..2
.pd_dim_lp:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x19
    ldr x5, [sp, 88]
    mov x6, 0
    mov x7, 0
    bl sh_eval_const
    cbz x2, .pd_hdr_err
    cbnz x1, .pd_hdr_err
    cbz x0, .pd_hdr_err
    cmp x0, 1024
    b.hi .pd_hdr_err
    add x6, sp, 112
    str x0, [x6, x24, lsl 3]
    cmp x24, 2
    b.ge .pd_dim_end
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    add x24, x24, 1
    b .pd_dim_lp
.pd_dim_end:
    // Validate local_x * local_y * local_z <= 1024
    ldr x0, [sp, 112]
    ldr x1, [sp, 120]
    ldr x2, [sp, 128]
    mul x0, x0, x1
    mul x0, x0, x2
    cmp x0, 1024
    b.hi .pd_hdr_err

    // Expect ')' and EOL
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_RPAREN
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_hdr_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line

    // Allocate ops_buf (dynamically grown by sh_push_op) and aliases_buf
    mov x0, SH_OPS_INIT * 8
    bl sys.alloc
    str x0, [sp, 144]
    str xzr, [sp, 152]
    mov x0, SH_OPS_INIT
    str x0, [sp, 208]
    str xzr, [sp, 136]
    mov x0, SH_ALIAS_INIT * SA_SIZE
    bl sys.alloc
    str x0, [sp, 160]
    str xzr, [sp, 168]
    mov x0, SH_ALIAS_INIT
    str x0, [sp, 256]
    str xzr, [sp, 176]
    str xzr, [sp, 184]
    str xzr, [sp, 216]          // cf_depth = 0

    // ---- Body statement loop ----
.pd_body:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_body_done
    mov x0, x20
    bl lexer.tok_ptr
    mov x24, x0                 // t0
    ldr x4, [x24, kyogre.TK_KIND]
    cbz x4, .pd_body_done       // TOK_EOF
    cmp x4, kyogre.TOK_NEWLINE
    b.ne .pd_line
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .pd_body

.pd_line:
    ldr x26, [x24, kyogre.TK_LINE]  // lline (load before checking TOK_IDENT!)
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x25, [x24, kyogre.TK_TEXT]  // kw

    // Check `end` (at EOL): closes innermost if/while when cf_depth > 0, else closes shader
    mov x0, x25
    adr x1, sh_s_end
    bl sys.streq
    cbz x0, .pd_not_end
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    add x2, x2, 1
    bl at_eol
    cbz x0, .pd_not_end
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x5, [sp, 216]           // cf_depth
    cbz x5, .pd_close_shader
    sub x5, x5, 1
    str x5, [sp, 216]
    add x6, sp, 224
    ldrb w7, [x6, x5]           // top kind (1=if, 2=if_else, 3=while)
    mov w2, SH_OP_ENDIF
    cmp w7, 3
    b.ne .pd_end_emit
    mov w2, SH_OP_WHILE_END
.pd_end_emit:
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w3, 0
    mov w4, 0
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_close_shader:
    mov x0, 1
    str x0, [sp, 184]           // closed = 1
    b .pd_body_done
.pd_not_end:

    // Check `else` (at EOL)
    mov x0, x25
    adr x1, sh_s_else
    bl sys.streq
    cbz x0, .pd_not_else
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    add x2, x2, 1
    bl at_eol
    cbz x0, .pd_not_else
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x5, [sp, 216]
    cbz x5, .pd_line_err_noskip
    sub x5, x5, 1
    add x6, sp, 224
    ldrb w7, [x6, x5]
    cmp w7, 1
    b.ne .pd_line_err_noskip
    mov w7, 2
    strb w7, [x6, x5]
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_ELSE
    mov w3, 0
    mov w4, 0
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_not_else:

    // Check `if` or `while`: <if|while> <u32|f32|s32> <a> <cmp> <b> <then|do>
    mov x0, x25
    adr x1, sh_s_if
    bl sys.streq
    cbnz x0, .pd_cf_if
    mov x0, x25
    adr x1, sh_s_while
    bl sys.streq
    cbz x0, .pd_not_cf
    mov x0, 1                   // is_while = 1
    b .pd_cf_common
.pd_cf_if:
    mov x0, 0                   // is_while = 0
.pd_cf_common:
    str x0, [sp, 192]           // [sp, 192] = is_while
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    ldr x5, [sp, 216]
    cmp x5, SH_CF_MAX_DEPTH
    b.hs .pd_line_err
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, kyogre.TK_TEXT]
    mov x0, x27
    adr x1, sh_s_u32
    bl sys.strcaseeq
    cbnz x0, .pd_ct_u32
    mov x0, x27
    adr x1, sh_s_f32
    bl sys.strcaseeq
    cbnz x0, .pd_ct_f32
    mov x0, x27
    adr x1, sh_s_s32
    bl sys.strcaseeq
    cbz x0, .pd_line_err
    mov x0, SH_CMPTYPE_S32
    b .pd_ct_ok
.pd_ct_u32:
    mov x0, SH_CMPTYPE_U32
    b .pd_ct_ok
.pd_ct_f32:
    mov x0, SH_CMPTYPE_F32
.pd_ct_ok:
    str x0, [sp, 200]           // cmptype
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 240]           // lhs_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    mov x5, -1
    cmp x4, kyogre.TOK_LT
    b.ne .cf_le
    mov x5, SH_CMP_LT
    b .cf_cmp1
.cf_le:
    cmp x4, kyogre.TOK_LE
    b.ne .cf_gt
    mov x5, SH_CMP_LE
    b .cf_cmp1
.cf_gt:
    cmp x4, kyogre.TOK_GT
    b.ne .cf_ge
    mov x5, SH_CMP_GT
    b .cf_cmp1
.cf_ge:
    cmp x4, kyogre.TOK_GE
    b.ne .cf_eq
    mov x5, SH_CMP_GE
    b .cf_cmp1
.cf_eq:
    cmp x4, kyogre.TOK_EQEQ
    b.ne .cf_neq
    mov x5, SH_CMP_EQ
    b .cf_cmp1
.cf_neq:
    cmp x4, kyogre.TOK_NEQ
    b.ne .cf_bang
    mov x5, SH_CMP_NE
    b .cf_cmp1
.cf_bang:
    cmp x4, kyogre.TOK_BANG
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EQ
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 2
    str x1, [x22]
    mov x5, SH_CMP_NE
    b .cf_cmp_ok
.cf_cmp1:
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
.cf_cmp_ok:
    ldr x6, [sp, 200]           // cmptype
    orr x5, x5, x6, lsl 8       // imm32 = cmp | (cmptype << 8)
    str x5, [sp, 200]           // store imm32
    // Parse rhs_v
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 248]           // rhs_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    // Expect 'then' (if) or 'do' (while) + EOL
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x0, [x0, kyogre.TK_TEXT]
    ldr x5, [sp, 192]
    adr x1, sh_s_then
    cbz x5, .cf_chk_kw
    adr x1, sh_s_do
.cf_chk_kw:
    bl sys.streq
    cbz x0, .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    // Push CF frame and emit IR ops
    ldr x5, [sp, 216]
    add x6, sp, 224
    ldr x7, [sp, 192]           // is_while
    cbnz x7, .cf_emit_while
    mov w8, 1
    strb w8, [x6, x5]
    add x5, x5, 1
    str x5, [sp, 216]
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_IF
    mov w3, 0
    ldr x4, [sp, 240]
    ldr x5, [sp, 248]
    ldr x6, [sp, 200]
    bl sh_push_op
    b .pd_body
.cf_emit_while:
    mov w8, 3
    strb w8, [x6, x5]
    add x5, x5, 1
    str x5, [sp, 216]
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_WHILE_BEGIN
    mov w3, 0
    mov w4, 0
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_WHILE_COND
    mov w3, 0
    ldr x4, [sp, 240]
    ldr x5, [sp, 248]
    ldr x6, [sp, 200]
    bl sh_push_op
    b .pd_body
.pd_not_cf:

    // Check `end_shader`
    mov x0, x25
    adr x1, sh_s_end_shader
    bl sys.strcaseeq
    cbz x0, .pd_not_es
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    ldr x5, [sp, 216]
    cbnz x5, .pd_line_err       // reject end_shader inside open if/while!
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_END
    mov w3, 0
    mov w4, 0
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_not_es:

    // Check `buffer <alias> @ <id>`
    mov x0, x25
    adr x1, sh_s_buffer
    bl sys.strcaseeq
    cbz x0, .pd_not_buf
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, kyogre.TK_TEXT]   // alias name
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x27
    bl is_sh_reserved
    cbnz x0, .pd_line_err
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x27
    mov x3, -1
    bl find_alias
    cmp x0, 0
    b.ge .pd_line_err
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_AT
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x19
    ldr x5, [sp, 88]
    ldr x6, [sp, 160]
    ldr x7, [sp, 168]
    bl sh_eval_const
    cbz x2, .pd_line_err
    cbnz x1, .pd_line_err
    cmp x0, SH_BUF_MAX
    b.hs .pd_line_err
    str x0, [sp, 192]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    add x0, sp, 160
    mov x1, x27
    mov x2, SH_ALIAS_BUF
    ldr x3, [sp, 192]
    bl sh_push_alias
    ldr x0, [sp, 192]
    add x0, x0, 1
    ldr x1, [sp, 136]
    cmp x0, x1
    b.ls .pd_body
    str x0, [sp, 136]           // num_bufs = max(num_bufs, bid + 1)
    b .pd_body
.pd_not_buf:

    // Check `uniform <alias> @ <slot>`
    mov x0, x25
    adr x1, sh_s_uniform
    bl sys.strcaseeq
    cbz x0, .pd_not_unif
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, kyogre.TK_TEXT]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x27
    bl is_sh_reserved
    cbnz x0, .pd_line_err
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x27
    mov x3, -1
    bl find_alias
    cmp x0, 0
    b.ge .pd_line_err
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_AT
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x19
    ldr x5, [sp, 88]
    ldr x6, [sp, 160]
    ldr x7, [sp, 168]
    bl sh_eval_const
    cbz x2, .pd_line_err
    cbnz x1, .pd_line_err
    cmp x0, SH_UNIF_MAX
    b.hs .pd_line_err
    str x0, [sp, 192]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    add x0, sp, 160
    mov x1, x27
    mov x2, SH_ALIAS_UNIF
    ldr x3, [sp, 192]
    bl sh_push_alias
    b .pd_body
.pd_not_unif:

    // Check `let <alias> @ vN [, ...]`
    mov x0, x25
    adr x1, sh_s_let
    bl sys.strcaseeq
    cbz x0, .pd_not_let
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
.pd_let_lp:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, kyogre.TK_TEXT]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x27
    bl is_sh_reserved
    cbnz x0, .pd_line_err
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x27
    mov x3, -1
    bl find_alias
    cmp x0, 0
    b.ge .pd_line_err
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_AT
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x0, [x0, kyogre.TK_TEXT]
    bl parse_raw_vreg
    cmp x0, 0
    b.lt .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x3, x0
    add x0, sp, 160
    mov x1, x27
    mov x2, SH_ALIAS_VREG
    bl sh_push_alias
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_let_done
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_let_done
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .pd_let_lp
.pd_let_done:
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    b .pd_body
.pd_not_let:

    // Check `store32 <buf>[<off>], <val>`
    mov x0, x25
    adr x1, sh_s_store32
    bl sys.strcaseeq
    cbz x0, .pd_not_store
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x3, SH_ALIAS_BUF
    bl find_alias
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 192]           // bid
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 200]           // off_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_RBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    mov x27, x0                 // val_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_STORE_U32
    ldr x3, [sp, 192]
    ldr x4, [sp, 200]
    mov w5, w27
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_not_store:

    // Assignment: <dst_vreg> = <rhs>
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x25
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 192]           // dst_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EQ
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbnz x0, .pd_line_err

    // Inspect first RHS token
    mov x0, x20
    ldr x1, [x22]
    bl lexer.tok_ptr
    mov x24, x0
    ldr x4, [x24, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_rhs_const
    ldr x25, [x24, kyogre.TK_TEXT]

    // RHS Form 1: load32 <buf>[<off_vreg>]
    mov x0, x25
    adr x1, sh_s_load32
    bl sys.strcaseeq
    cbz x0, .pd_rhs_builtin
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x3, SH_ALIAS_BUF
    bl find_alias
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 200]           // bid
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    mov x27, x0                 // off_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_RBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_LOAD_U32
    ldr x3, [sp, 192]
    ldr x4, [sp, 200]
    mov w5, w27
    mov w6, 0
    bl sh_push_op
    b .pd_body

    // RHS Form 1b: Math / Conversion builtins: fn(a), fn(a, b), fma(a, b, c)
.pd_rhs_builtin:
    ldr x1, [x22]
    add x1, x1, 1
    cmp x1, x21
    b.ge .pd_rhs_sys
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_LPAREN
    b.ne .pd_rhs_sys
    // Lookup builtin name in sh_builtin_tbl (entries of {cstr*, op_id, arity})
    adr x24, sh_builtin_tbl
.bi_lp:
    ldr x1, [x24, 0]
    cbz x1, .pd_line_err
    mov x0, x25
    bl sys.strcaseeq
    cbnz x0, .bi_hit
    add x24, x24, 24
    b .bi_lp
.bi_hit:
    ldr x5, [x24, 8]            // op_id
    ldr x6, [x24, 16]           // arity (1, 2, or 3)
    str x5, [sp, 200]
    str x6, [sp, 240]
    // Consume fn and '('
    ldr x1, [x22]
    add x1, x1, 2
    str x1, [x22]
    // Parse arg0
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    mov x27, x0                 // arg0
    str xzr, [sp, 248]          // arg1 = 0
    mov x25, 0                  // arg2 = 0
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    ldr x6, [sp, 240]
    cmp x6, 1
    b.eq .bi_rparen
    // Expect ',' + arg1
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 248]           // arg1
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    ldr x6, [sp, 240]
    cmp x6, 2
    b.eq .bi_rparen
    // Expect ',' + arg2 (fma)
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    mov x25, x0                 // arg2
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
.bi_rparen:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_RPAREN
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    ldr x2, [sp, 200]           // op_id
    ldr x3, [sp, 192]           // dst_v
    mov w4, w27                 // arg0
    ldr x5, [sp, 248]           // arg1
    mov w6, w25                 // arg2 (imm32 for fma, 0 otherwise)
    bl sh_push_op
    b .pd_body

    // RHS Form 2: local_id.{x,y,z} | wg_id.{x,y,z} | global_id.{x,y,z}
.pd_rhs_sys:
    ldr x1, [x22]
    add x2, x1, 2
    cmp x2, x21
    b.ge .pd_rhs_unif
    mov x0, x20
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_DOT
    b.ne .pd_rhs_unif
    mov x27, -1
    mov x0, x25
    adr x1, sh_s_local_id
    bl sys.strcaseeq
    cbz x0, .pd_sys_wg
    mov x27, SH_SYS_LOCAL_ID_X
    b .pd_sys_ax
.pd_sys_wg:
    mov x0, x25
    adr x1, sh_s_wg_id
    bl sys.strcaseeq
    cbz x0, .pd_sys_gl
    mov x27, SH_SYS_WG_ID_X
    b .pd_sys_ax
.pd_sys_gl:
    mov x0, x25
    adr x1, sh_s_global_id
    bl sys.strcaseeq
    cbz x0, .pd_rhs_unif
    mov x27, SH_SYS_GLOBAL_ID_X
.pd_sys_ax:
    mov x0, x20
    ldr x1, [x22]
    add x1, x1, 2
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_line_err
    ldr x5, [x0, kyogre.TK_TEXT]
    ldrb w6, [x5]
    ldrb w7, [x5, 1]
    cbnz w7, .pd_line_err
    cmp w6, 'x'
    b.eq .pd_ax_ok
    add x27, x27, 1
    cmp w6, 'y'
    b.eq .pd_ax_ok
    add x27, x27, 1
    cmp w6, 'z'
    b.ne .pd_line_err
.pd_ax_ok:
    ldr x1, [x22]
    add x1, x1, 3
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_MOV_SYS
    ldr x3, [sp, 192]
    mov w4, w27
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body

    // RHS Form 3: <uniform_alias> alone
.pd_rhs_unif:
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    add x2, x2, 1
    bl at_eol
    cbz x0, .pd_rhs_vreg
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x25
    mov x3, SH_ALIAS_UNIF
    bl find_alias
    cmp x0, 0
    b.lt .pd_rhs_vreg
    mov x27, x0
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_MOV_UNIFORM
    ldr x3, [sp, 192]
    mov w4, w27
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body

    // RHS Form 4: starts with <vreg>
.pd_rhs_vreg:
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x2, x25
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_rhs_const
    str x0, [sp, 200]           // lhs_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_rhs_op
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_MOV_REG
    ldr x3, [sp, 192]
    ldr x4, [sp, 200]
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body

.pd_rhs_op:
    mov x0, x20
    ldr x1, [x22]
    bl lexer.tok_ptr
    ldr x27, [x0, kyogre.TK_KIND]   // op_kind
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbnz x0, .pd_line_err

    // Check if RHS operand is a single <vreg> before EOL
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    add x2, x2, 1
    bl at_eol
    cbz x0, .pd_rhs_imm
    mov x0, x20
    ldr x1, [x22]
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pd_rhs_imm
    ldr x2, [x0, kyogre.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_rhs_imm
    mov x25, x0                 // rhs_v
    mov w2, 0xff
    cmp x27, kyogre.TOK_PLUS
    b.ne .bo_sub
    mov w2, SH_OP_ADD_U32
    b .bo_chk
.bo_sub:
    cmp x27, kyogre.TOK_MINUS
    b.ne .bo_mul
    mov w2, SH_OP_SUB_U32
    b .bo_chk
.bo_mul:
    cmp x27, kyogre.TOK_STAR
    b.ne .bo_and
    mov w2, SH_OP_MUL_U32
    b .bo_chk
.bo_and:
    cmp x27, kyogre.TOK_AMP
    b.ne .bo_or
    mov w2, SH_OP_AND_U32
    b .bo_chk
.bo_or:
    cmp x27, kyogre.TOK_PIPE
    b.ne .bo_xor
    mov w2, SH_OP_OR_U32
    b .bo_chk
.bo_xor:
    cmp x27, kyogre.TOK_CARET
    b.ne .pd_line_err
    mov w2, SH_OP_XOR_U32
.bo_chk:
    cmp w2, 0xff
    b.eq .pd_line_err
    str x2, [sp, -16]!
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x2, [sp], 16
    ldr x0, [sp, 144]
    add x1, sp, 152
    ldr x3, [sp, 192]
    ldr x4, [sp, 200]
    mov w5, w25
    mov w6, 0
    bl sh_push_op
    b .pd_body

    // Right operand is compile-time constant expression
.pd_rhs_imm:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x19
    ldr x5, [sp, 88]
    ldr x6, [sp, 160]
    ldr x7, [sp, 168]
    bl sh_eval_const
    cbz x2, .pd_line_err
    stp x0, x1, [sp, -16]!
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_imm_bad_pop
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldp x0, x1, [sp], 16

    cmp x27, kyogre.TOK_SHL
    b.eq .io_shift
    cmp x27, kyogre.TOK_SHR
    b.eq .io_shift
    // Check 32-bit fit
    stp x0, x1, [sp, -16]!
    mov x2, 32
    bl sys.i128_fits_data_width
    mov x3, x0
    ldp x0, x1, [sp], 16
    cbz x3, .pd_line_err_noskip
    mov w6, w0                  // imm32
    mov w2, 0xff
    cmp x27, kyogre.TOK_PLUS
    b.ne .io_sub
    mov w2, SH_OP_ADD_U32_IMM
    b .io_emit
.io_sub:
    cmp x27, kyogre.TOK_MINUS
    b.ne .io_and
    neg w6, w6
    mov w2, SH_OP_ADD_U32_IMM
    b .io_emit
.io_and:
    cmp x27, kyogre.TOK_AMP
    b.ne .io_or
    mov w2, SH_OP_AND_U32_IMM
    b .io_emit
.io_or:
    cmp x27, kyogre.TOK_PIPE
    b.ne .pd_line_err_noskip
    mov w2, SH_OP_OR_U32_IMM
    b .io_emit
.io_shift:
    cbnz x1, .pd_line_err_noskip
    cmp x0, 32
    b.hs .pd_line_err_noskip
    mov w6, w0
    mov w2, SH_OP_SHL_U32_IMM
    cmp x27, kyogre.TOK_SHL
    b.eq .io_emit
    mov w2, SH_OP_SHR_U32_IMM
.io_emit:
    ldr x0, [sp, 144]
    add x1, sp, 152
    ldr x3, [sp, 192]
    ldr x4, [sp, 200]
    mov w5, 0
    bl sh_push_op
    b .pd_body
.pd_imm_bad_pop:
    add sp, sp, 16
    b .pd_line_err

    // RHS Form 4b: IEEE-754 f32 literal: [+-] TOK_FLOAT -> SH_OP_MOV_IMM
.pd_rhs_const:
    ldr x1, [x22]               // fpos
    mov x27, 0                  // fneg = 0
    cmp x1, x21
    b.ge .pd_rhs_int
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_MINUS
    b.eq .pd_flt_neg
    cmp x4, kyogre.TOK_PLUS
    b.ne .pd_flt_chk
    ldr x1, [x22]
    add x1, x1, 1
    b .pd_flt_chk_pos
.pd_flt_neg:
    mov x27, 1
    ldr x1, [x22]
    add x1, x1, 1
.pd_flt_chk_pos:
    cmp x1, x21
    b.ge .pd_rhs_int
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
.pd_flt_chk:
    cmp x4, kyogre.TOK_FLOAT
    b.ne .pd_rhs_int
    // Parse exact IEEE-754 f32 bit pattern via ieee.parse_float_bits(text, is_f32=1)
    str x1, [sp, 200]           // save fpos
    ldr x0, [x0, kyogre.TK_TEXT]
    mov x1, 1
    bl ieee.parse_float_bits
    cbz x27, .pd_flt_pos
    movi w2, 0x80000000
    eor w0, w0, w2
.pd_flt_pos:
    mov w27, w0                 // fbits
    ldr x1, [sp, 200]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_MOV_IMM
    ldr x3, [sp, 192]
    mov w4, 0
    mov w5, 0
    mov w6, w27
    bl sh_push_op
    b .pd_body

    // RHS Form 5: compile-time constant expression -> SH_OP_MOV_IMM
.pd_rhs_int:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x19
    ldr x5, [sp, 88]
    ldr x6, [sp, 160]
    ldr x7, [sp, 168]
    bl sh_eval_const
    cbz x2, .pd_line_err
    stp x0, x1, [sp, -16]!
    mov x2, 32
    bl sys.i128_fits_data_width
    mov x3, x0
    ldp x0, x1, [sp], 16
    cbz x3, .pd_line_err
    mov w27, w0                 // imm32
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_line_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_MOV_IMM
    ldr x3, [sp, 192]
    mov w4, 0
    mov w5, 0
    mov w6, w27
    bl sh_push_op
    b .pd_body

.pd_line_err:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
.pd_line_err_noskip:
    mov x0, 1
    str x0, [sp, 176]
    mov x0, x23
    mov x1, x26
    adr x2, sh_m_sh_stmt
    bl sys.diag_err
    b .pd_body

.pd_hdr_err:
    mov x0, x23
    ldr x1, [sp, 104]
    adr x2, sh_m_sh_hdr
    bl sys.diag_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line
    b .pd_ret

.pd_body_done:
    ldr x0, [sp, 184]
    cbnz x0, .pd_chk_err
    mov x0, x23
    ldr x1, [sp, 104]
    adr x2, sh_m_sh_eof
    bl sys.diag_err
    b .pd_ret
.pd_chk_err:
    ldr x0, [sp, 176]
    cbnz x0, .pd_ret
    // Check duplicate shader name in module
    mov x0, x19
    ldr x1, [sp, 96]
    bl find_decl
    cmp x0, 0
    b.lt .pd_store
    mov x0, x23
    ldr x1, [sp, 104]
    adr x2, sh_m_sh_dup
    bl sys.diag_err
    b .pd_ret
.pd_store:
    ldr x5, [x28, kyogre.ST_SHADER_LEN]
    ldr x6, [x28, kyogre.ST_SHADER_CAP]
    cmp x5, x6
    b.lt .pd_st_ok
    // Dynamically grow ST_SHADERS: new_cap = cap * 2
    lsl x6, x6, 1
    str x6, [x28, kyogre.ST_SHADER_CAP]
    lsl x0, x6, 6               // * 64 (SD_SIZE)
    bl sys.alloc
    ldr x7, [x28, kyogre.ST_SHADERS]
    ldr x5, [x28, kyogre.ST_SHADER_LEN]
    lsl x8, x5, 3               // qwords = len * 8 (64 bytes per ShaderDecl)
    mov x9, 0
.pd_st_cp:
    cmp x9, x8
    b.ge .pd_st_cp_done
    ldr x10, [x7, x9, lsl 3]
    str x10, [x0, x9, lsl 3]
    add x9, x9, 1
    b .pd_st_cp
.pd_st_cp_done:
    str x0, [x28, kyogre.ST_SHADERS]
.pd_st_ok:
    add x6, x5, 1
    str x6, [x28, kyogre.ST_SHADER_LEN]
    mov x0, x5
    bl sh_ptr
    str x19, [x0, SD_MOD]
    ldr x1, [sp, 96]
    str x1, [x0, SD_NAME]
    ldr x1, [sp, 112]
    str x1, [x0, SD_LOCAL_X]
    ldr x1, [sp, 120]
    str x1, [x0, SD_LOCAL_Y]
    ldr x1, [sp, 128]
    str x1, [x0, SD_LOCAL_Z]
    ldr x1, [sp, 136]
    str x1, [x0, SD_NUM_BUFS]
    ldr x1, [sp, 144]
    str x1, [x0, SD_OPS]
    ldr x1, [sp, 152]
    str x1, [x0, SD_OP_LEN]
.pd_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 272
    ret

// ============================================================================
// Low-level Adreno A7xx ir3 Encoders (Bit-Exact Mirror of src/shader.c)
// ============================================================================
sh_ir3_push:
    // x0=buf, x1=len_bytes_ptr, x2=insn64
    ldr x3, [x1]
    str x2, [x0, x3]
    add x3, x3, 8
    str x3, [x1]
    ret

sh_ir3_nop:
    // w0=rpt, w1=sy, w2=ss -> x0=insn64
    and x0, x0, 7
    lsl x0, x0, 40
    and x1, x1, 1
    orr x0, x0, x1, lsl 60
    and x2, x2, 1
    orr x0, x0, x2, lsl 44
    ret

sh_ir3_end:
    movi x0, 6 << 55
    ret

sh_ir3_jp_nop:
    movi x0, 1 << 59
    ret

sh_ir3_br:
    // w0=inv1(0/1), w1=signed_off32 -> x0
    mov w1, w1
    and x0, x0, 1
    movi x2, 1 << 55
    orr x2, x2, x0, lsl 52
    orr x0, x2, x1
    ret

sh_ir3_jump:
    // w0=signed_off32 -> x0
    mov w0, w0
    movi x1, 2 << 55
    orr x0, x1, x0
    ret

sh_ir3_cov:
    // w0=dst, w1=src, w2=src_type, w3=dst_type -> x0
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 7
    and x3, x3, 7
    movi x4, 1 << 61
    cmp w3, IR3_TYPE_F32
    b.ne .cov_no_even
    orr x4, x4, 1 << 55
.cov_no_even:
    orr x4, x4, x2, lsl 50
    orr x4, x4, x3, lsl 46
    orr x4, x4, x0, lsl 32
    orr x0, x4, x1
    ret

sh_ir3_mad_f32:
    // w0=dst, w1=s1, w2=s2, w3=s3 -> x0
    and x0, x0, 0xff
    and x1, x1, 0xff
    and x2, x2, 0xff
    and x3, x3, 0xff
    movi x4, (3 << 61) | (7 << 55)
    orr x4, x4, x2, lsl 47
    orr x4, x4, x0, lsl 32
    orr x4, x4, x3, lsl 16
    orr x0, x4, x1
    ret

sh_ir3_cat4:
    // w0=opc, w1=dst, w2=src -> x0
    and x0, x0, 0x3f
    and x1, x1, 0xff
    and x2, x2, 0xffff
    movi x3, (4 << 61) | (1 << 52)
    orr x3, x3, x0, lsl 53
    orr x3, x3, x1, lsl 32
    orr x0, x3, x2
    ret

sh_ir3_mov_imm:
    mov w1, w1
    and x0, x0, 0xff
    movi x2, (1 << 61) | (2 << 53) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

sh_ir3_mov_const:
    and x0, x0, 0xff
    and x1, x1, 0x7ff
    movi x2, (1 << 61) | (1 << 53) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

sh_ir3_mov_gpr:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (1 << 61) | (3 << 50) | (3 << 46)
    orr x0, x2, x0, lsl 32
    orr x0, x0, x1
    ret

sh_ir3_cat2:
    // w0=op, w1=cond, w2=dst, x3=s1, x4=s2 -> x0
    and x0, x0, 0x3f
    and x1, x1, 7
    and x2, x2, 0xff
    and x3, x3, 0xffff
    and x4, x4, 0xffff
    movi x5, (2 << 61) | (1 << 52)
    orr x5, x5, x0, lsl 53
    orr x5, x5, x1, lsl 48
    orr x5, x5, x2, lsl 32
    orr x5, x5, x4, lsl 16
    orr x0, x5, x3
    ret

sh_ir3_stg_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (3 << 54) | (3 << 49) | (1 << 40) | (1 << 24) | (3 << 22)
    orr x2, x2, x0, lsl 41
    orr x0, x2, x1, lsl 1
    ret

sh_ir3_ldg_u32:
    and x0, x0, 0xff
    and x1, x1, 0xff
    movi x2, (6 << 61) | (3 << 49) | (1 << 24) | (1 << 23) | 1
    orr x2, x2, x0, lsl 32
    orr x0, x2, x1, lsl 14
    ret

// sh_emit_addr64(x0=buf, x1=len_ptr, w2=base_cslot, w3=off_gpr, w4=scr0)
sh_emit_addr64:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov w21, w2
    mov w22, w3
    mov w23, w4                 // scr0

    mov w0, IR3_ADD_U
    mov w1, 0
    mov w2, w23
    mov w3, w22
    orr w4, w21, 0x1000
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    mov w0, IR3_CMPS_U
    mov w1, 0
    add w2, w23, 1
    mov w3, w23
    mov w4, w22
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    mov w0, IR3_ADD_U
    mov w1, 0
    add w2, w23, 1
    add w3, w23, 1
    add w4, w21, 1
    orr w4, w4, 0x1000
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    mov w0, 5
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x19
    mov x1, x20
    bl sh_ir3_push

    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// lower_target(x0=ShaderDecl*, x1=target_cstr, x2=ShaderMeta*) -> x0=bytes_ptr (x1=bytes_len), 0 on error
lower_target:
    stp x29, x30, [sp, -400]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp,  88] = out_len
    // [sp,  96] = saw_end
    // [sp, 104] = scr0
    // [sp, 112] = full_regs
    // [sp, 120] = cf_depth
    // [sp, 128] = max_cf_depth
    // [sp, 136..391] = cf_stack[16] (16B each: [0]=kind, [4]=patch_idx, [8]=hdr_idx)
    mov x19, x0                 // ShaderDecl*
    mov x20, x1                 // target
    mov x21, x2                 // ShaderMeta*

    // Populate common meta fields
    ldr x3, [x19, SD_OP_LEN]
    str x3, [x21, SMETA_OP_COUNT]
    ldr x4, [x19, SD_NUM_BUFS]
    str x4, [x21, SMETA_NUM_BUFS]
    str xzr, [x21, SMETA_BUF_CBASE]
    lsl x4, x4, 1
    str x4, [x21, SMETA_USER_CBASE]
    ldr x4, [x19, SD_LOCAL_X]
    str x4, [x21, SMETA_LOCAL_X]
    ldr x4, [x19, SD_LOCAL_Y]
    str x4, [x21, SMETA_LOCAL_Y]
    ldr x4, [x19, SD_LOCAL_Z]
    str x4, [x21, SMETA_LOCAL_Z]
    str xzr, [x21, SMETA_FULLREGS]
    str xzr, [x21, SMETA_CONSTVEC4S]
    str xzr, [x21, SMETA_BSTACK]

    // Target 1: shader_ir
    mov x0, x20
    adr x1, sh_s_tgt_ir
    bl sys.strcaseeq
    cbz x0, .lt_adreno
    ldr x22, [x19, SD_OP_LEN]
    lsl x23, x22, 3             // bytes = op_len * 8
    mov x0, x23
    cbnz x0, .lt_ir_alloc
    mov x0, 8
.lt_ir_alloc:
    bl sys.alloc
    mov x24, x0                 // out_buf
    ldr x25, [x19, SD_OPS]
    mov x26, 0
.lt_ir_cp:
    cmp x26, x22
    b.ge .lt_ir_done
    ldr x5, [x25, x26, lsl 3]
    str x5, [x24, x26, lsl 3]
    add x26, x26, 1
    b .lt_ir_cp
.lt_ir_done:
    str x23, [x21, SMETA_SIZE]
    str x22, [x21, SMETA_INSTRLEN]
    mov x0, x24
    mov x1, x23
    b .lt_ret

    // Target 2: adreno_a7xx
.lt_adreno:
    mov x0, x20
    adr x1, sh_s_tgt_a7
    bl sys.strcaseeq
    cbz x0, .lt_spirv

    // Allocate generous buffer: (op_len * 16 + 32) * 8 bytes
    ldr x22, [x19, SD_OP_LEN]
    lsl x0, x22, 4
    add x0, x0, 32
    lsl x0, x0, 3
    bl sys.alloc
    mov x22, x0                 // x22 = out_buf
    str xzr, [sp, 88]           // out_len = 0
    str xzr, [sp, 96]           // saw_end = 0
    str xzr, [sp, 120]          // cf_depth = 0
    str xzr, [sp, 128]          // max_cf_depth = 0

    ldr x23, [x19, SD_OPS]
    ldr x24, [x19, SD_OP_LEN]

    // Two-tier scratch pre-scan (exact mirror of src/shader.c & std/gpu/adreno/ir3.asm)
    mov w10, 0                  // max_vreg = 0
    mov x11, 0
.lt_scan_lp:
    cmp x11, x24
    b.hs .lt_scan_done
    add x12, x23, x11, lsl 3
    ldrb w9,  [x12, 0]
    ldrb w13, [x12, 1]
    ldrb w14, [x12, 2]
    ldrb w15, [x12, 3]
    cbz w9, .lt_scan_done
    cmp w9, SH_OP_STORE_U32
    b.eq .lt_sc_ndst
    cmp w9, SH_OP_IF
    b.hs .lt_sc_ndst
    cmp w13, w10
    csel w10, w13, w10, hi
.lt_sc_ndst:
    cmp w9, SH_OP_ADD_U32
    b.lo .lt_sc_ns0
    cmp w9, SH_OP_LOAD_U32
    b.eq .lt_sc_ns0
    cmp w9, SH_OP_ELSE
    b.eq .lt_sc_ns0
    cmp w9, SH_OP_ENDIF
    b.eq .lt_sc_ns0
    cmp w9, SH_OP_WHILE_BEGIN
    b.eq .lt_sc_ns0
    cmp w9, SH_OP_WHILE_END
    b.eq .lt_sc_ns0
    cmp w14, w10
    csel w10, w14, w10, hi
.lt_sc_ns0:
    cmp w9, SH_OP_ADD_U32
    b.lo .lt_sc_ns1
    cmp w9, SH_OP_XOR_U32
    b.ls .lt_sc_cs1
    cmp w9, SH_OP_STORE_U32
    b.eq .lt_sc_cs1
    cmp w9, SH_OP_LOAD_U32
    b.eq .lt_sc_cs1
    cmp w9, SH_OP_FADD
    b.lo .lt_sc_ns1
    cmp w9, SH_OP_FMA
    b.ls .lt_sc_cs1
    cmp w9, SH_OP_IF
    b.eq .lt_sc_cs1
    cmp w9, SH_OP_WHILE_COND
    b.ne .lt_sc_ns1
.lt_sc_cs1:
    cmp w15, w10
    csel w10, w15, w10, hi
.lt_sc_ns1:
    cmp w9, SH_OP_FMA
    b.ne .lt_sc_nx
    ldr w15, [x12, 4]
    cmp w15, w10
    csel w10, w15, w10, hi
.lt_sc_nx:
    add x11, x11, 1
    b .lt_scan_lp
.lt_scan_done:
    mov x11, IR3_SCR0_LO
    mov x12, IR3_FULL_REGS_LO
    cmp w10, 16
    b.lo .lt_set_tier
    mov x11, IR3_SCR0_HI
    mov x12, IR3_FULL_REGS_HI
.lt_set_tier:
    str x11, [sp, 104]          // scr0
    str x12, [sp, 112]          // full_regs

    mov x25, 0                  // i = 0
.lt_lp:
    cmp x25, x24
    b.ge .lt_fin
    add x26, x23, x25, lsl 3
    ldrb w9,  [x26, 0]          // op
    ldrb w10, [x26, 1]          // dst
    ldrb w11, [x26, 2]          // src0
    ldrb w12, [x26, 3]          // src1
    ldr  w13, [x26, 4]          // imm32

    // SH_OP_END
    cmp w9, SH_OP_END
    b.ne .lt_not_end
    ldr x0, [sp, 120]
    cbnz x0, .lt_bad
    mov w0, 0
    mov w1, 1
    mov w2, 1
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    bl sh_ir3_end
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov x0, 1
    str x0, [sp, 96]
    b .lt_fin
.lt_not_end:

    // SH_OP_MOV_IMM
    cmp w9, SH_OP_MOV_IMM
    b.ne .lt_not_mimm
    add w0, w10, IR3_V0_BASE
    mov w1, w13
    bl sh_ir3_mov_imm
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_not_mimm:

    // SH_OP_MOV_UNIFORM
    cmp w9, SH_OP_MOV_UNIFORM
    b.ne .lt_not_munif
    ldr x1, [x19, SD_NUM_BUFS]
    add w1, w11, w1, lsl 1
    add w0, w10, IR3_V0_BASE
    bl sh_ir3_mov_const
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_not_munif:

    // SH_OP_MOV_REG
    cmp w9, SH_OP_MOV_REG
    b.ne .lt_not_mreg
    add w0, w10, IR3_V0_BASE
    add w1, w11, IR3_V0_BASE
    bl sh_ir3_mov_gpr
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_not_mreg:

    // SH_OP_MOV_SYS
    cmp w9, SH_OP_MOV_SYS
    b.ne .lt_not_msys
    cmp w11, SH_SYS_WG_ID_X
    b.hs .lt_sys_wg
    add w0, w10, IR3_V0_BASE
    mov w1, w11
    bl sh_ir3_mov_gpr
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_sys_wg:
    cmp w11, SH_SYS_GLOBAL_ID_X
    b.hs .lt_sys_gl
    add w0, w10, IR3_V0_BASE
    sub w1, w11, SH_SYS_WG_ID_X
    add w1, w1, IR3_WGID_X
    bl sh_ir3_mov_gpr
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_sys_gl:
    sub w14, w11, SH_SYS_GLOBAL_ID_X    // axis = 0..2
    add x15, x19, SD_LOCAL_X
    ldr x1, [x15, x14, lsl 3]           // local_dim
    mov w27, w10                        // save dst
    mov w15, w14                        // save axis
    ldr x0, [sp, 104]
    bl sh_ir3_mov_imm
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_MUL_U24
    mov w1, 0
    ldr x4, [sp, 104]
    add w2, w4, 1
    add w3, w15, IR3_WGID_X
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_ADD_U
    mov w1, 0
    add w2, w27, IR3_V0_BASE
    ldr x3, [sp, 104]
    add w3, w3, 1
    mov w4, w15
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_not_msys:

    // Binary GPR-GPR: ADD, SUB, AND, OR, XOR
    cmp w9, SH_OP_ADD_U32
    b.ne .lt_nsub
    mov w0, IR3_ADD_U
    b .lt_do_bin
.lt_nsub:
    cmp w9, SH_OP_SUB_U32
    b.ne .lt_nand
    mov w0, IR3_SUB_U
    b .lt_do_bin
.lt_nand:
    cmp w9, SH_OP_AND_U32
    b.ne .lt_nor
    mov w0, IR3_AND_B
    b .lt_do_bin
.lt_nor:
    cmp w9, SH_OP_OR_U32
    b.ne .lt_nxor
    mov w0, IR3_OR_B
    b .lt_do_bin
.lt_nxor:
    cmp w9, SH_OP_XOR_U32
    b.ne .lt_nmul
    mov w0, IR3_XOR_B
.lt_do_bin:
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    add w4, w12, IR3_V0_BASE
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nmul:

    // SH_OP_MUL_U32: exact 32x32->low32 via 3x mull.u
    cmp w9, SH_OP_MUL_U32
    b.ne .lt_nshl
    mov w27, w10                        // dst
    add w14, w11, IR3_V0_BASE           // ag
    add w15, w12, IR3_V0_BASE           // bg
    mov w0, IR3_MULL_U
    mov w1, 0
    ldr x2, [sp, 104]
    mov w3, w14
    mov w4, w15
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_SHR_B
    mov w1, 0
    ldr x2, [sp, 104]
    add w2, w2, 1
    mov w3, w14
    mov w4, 0x2000 | 16
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_SHR_B
    mov w1, 0
    ldr x2, [sp, 104]
    add w2, w2, 3
    mov w3, w15
    mov w4, 0x2000 | 16
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_MULL_U
    mov w1, 0
    ldr x2, [sp, 104]
    add w2, w2, 1
    mov w3, w2
    mov w4, w15
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_MULL_U
    mov w1, 0
    ldr x2, [sp, 104]
    add w4, w2, 3
    add w2, w2, 2
    mov w3, w14
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_ADD_U
    mov w1, 0
    ldr x2, [sp, 104]
    add w3, w2, 1
    add w2, w2, 2
    mov w4, w2
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_SHL_B
    mov w1, 0
    ldr x2, [sp, 104]
    add w2, w2, 2
    mov w3, w2
    mov w4, 0x2000 | 16
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, IR3_ADD_U
    mov w1, 0
    add w2, w27, IR3_V0_BASE
    ldr x3, [sp, 104]
    add w4, w3, 2
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nshl:

    // Shifts: SHL_U32_IMM, SHR_U32_IMM
    cmp w9, SH_OP_SHL_U32_IMM
    b.ne .lt_nshr
    mov w0, IR3_SHL_B
    b .lt_do_sh
.lt_nshr:
    cmp w9, SH_OP_SHR_U32_IMM
    b.ne .lt_naddi
    mov w0, IR3_SHR_B
.lt_do_sh:
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    and w4, w13, 31
    orr w4, w4, 0x2000
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_naddi:

    // Immediate ALU: ADD/AND/OR_U32_IMM
    cmp w9, SH_OP_ADD_U32_IMM
    b.ne .lt_nandi
    mov w15, IR3_ADD_U
    b .lt_do_imm32
.lt_nandi:
    cmp w9, SH_OP_AND_U32_IMM
    b.ne .lt_nori
    mov w15, IR3_AND_B
    b .lt_do_imm32
.lt_nori:
    cmp w9, SH_OP_OR_U32_IMM
    b.ne .lt_nstore
    mov w15, IR3_OR_B
.lt_do_imm32:
    add w14, w13, 1024
    cmp w14, 2047
    b.hi .lt_imm_mat
    mov w0, w15
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    and w4, w13, 0x7ff
    orr w4, w4, 0x2000
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_imm_mat:
    mov w27, w10
    mov w14, w11
    ldr x0, [sp, 104]
    mov w1, w13
    bl sh_ir3_mov_imm
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, w15
    mov w1, 0
    add w2, w27, IR3_V0_BASE
    add w3, w14, IR3_V0_BASE
    ldr x4, [sp, 104]
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nstore:

    // SH_OP_STORE_U32
    cmp w9, SH_OP_STORE_U32
    b.ne .lt_nload
    mov w27, w12                        // val_v
    mov x0, x22
    add x1, sp, 88
    lsl w2, w10, 1                      // buf_id * 2
    add w3, w11, IR3_V0_BASE            // off_gpr
    ldr x4, [sp, 104]
    bl sh_emit_addr64
    ldr x0, [sp, 104]
    add w1, w27, IR3_V0_BASE
    bl sh_ir3_stg_u32
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 0
    mov w1, 0
    mov w2, 1                           // (ss)nop WAR sync
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_nx
.lt_nload:

    // SH_OP_LOAD_U32
    cmp w9, SH_OP_LOAD_U32
    b.ne .lt_nfadd
    mov w27, w10                        // dst_v
    mov x0, x22
    add x1, sp, 88
    lsl w2, w11, 1                      // buf_id * 2
    add w3, w12, IR3_V0_BASE            // off_gpr
    ldr x4, [sp, 104]
    bl sh_emit_addr64
    add w0, w27, IR3_V0_BASE
    ldr x1, [sp, 104]
    bl sh_ir3_ldg_u32
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 0
    mov w1, 1                           // (sy)nop RAW sync
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_nx

    // Phase 3: f32 binary ALU (FADD, FMUL, FMIN, FMAX, FSUB)
.lt_nfadd:
    cmp w9, SH_OP_FADD
    b.ne .lt_nfmul
    mov w0, IR3_ADD_F
    b .lt_do_bin
.lt_nfmul:
    cmp w9, SH_OP_FMUL
    b.ne .lt_nfmin
    mov w0, IR3_MUL_F
    b .lt_do_bin
.lt_nfmin:
    cmp w9, SH_OP_FMIN
    b.ne .lt_nfmax
    mov w0, IR3_MIN_F
    b .lt_do_bin
.lt_nfmax:
    cmp w9, SH_OP_FMAX
    b.ne .lt_nfsub
    mov w0, IR3_MAX_F
    b .lt_do_bin
.lt_nfsub:
    cmp w9, SH_OP_FSUB
    b.ne .lt_nfma
    mov w0, IR3_ADD_F
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    add w4, w12, IR3_V0_BASE
    orr w4, w4, 0x4000
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nfma:
    cmp w9, SH_OP_FMA
    b.ne .lt_nfneg
    add w0, w10, IR3_V0_BASE
    add w1, w11, IR3_V0_BASE
    add w2, w12, IR3_V0_BASE
    add w3, w13, IR3_V0_BASE
    bl sh_ir3_mad_f32
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nfneg:
    cmp w9, SH_OP_FNEG
    b.ne .lt_nfabs
    mov w0, IR3_ABSNEG_F
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    orr w3, w3, 0x4000
    mov w4, 0
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nfabs:
    cmp w9, SH_OP_FABS
    b.ne .lt_nffloor
    mov w0, IR3_ABSNEG_F
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    orr w3, w3, 0x8000
    mov w4, 0
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync
.lt_nffloor:
    cmp w9, SH_OP_FFLOOR
    b.ne .lt_nfrcp
    mov w0, IR3_FLOOR_F
    mov w1, 0
    add w2, w10, IR3_V0_BASE
    add w3, w11, IR3_V0_BASE
    mov w4, 0
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync

    // Cat4 SFU: FRCP, FRSQ, FSQRT
.lt_nfrcp:
    cmp w9, SH_OP_FRCP
    b.ne .lt_nfrsq
    mov w15, IR3_CAT4_RCP
    b .lt_do_cat4
.lt_nfrsq:
    cmp w9, SH_OP_FRSQ
    b.ne .lt_nfsqrt
    mov w15, IR3_CAT4_RSQ
    b .lt_do_cat4
.lt_nfsqrt:
    cmp w9, SH_OP_FSQRT
    b.ne .lt_nu2f
    mov w15, IR3_CAT4_SQRT
.lt_do_cat4:
    mov w27, w10
    mov w14, w11
    mov w0, 5
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, w15
    add w1, w27, IR3_V0_BASE
    add w2, w14, IR3_V0_BASE
    bl sh_ir3_cat4
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 0
    mov w1, 0
    mov w2, 1
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_nx

    // Cat1 Conversions
.lt_nu2f:
    cmp w9, SH_OP_U32_TO_F32
    b.ne .lt_nf2u
    mov w2, IR3_TYPE_U32
    mov w3, IR3_TYPE_F32
    b .lt_do_cov
.lt_nf2u:
    cmp w9, SH_OP_F32_TO_U32
    b.ne .lt_ns2f
    mov w2, IR3_TYPE_F32
    mov w3, IR3_TYPE_U32
    b .lt_do_cov
.lt_ns2f:
    cmp w9, SH_OP_S32_TO_F32
    b.ne .lt_nf2s
    mov w2, IR3_TYPE_S32
    mov w3, IR3_TYPE_F32
    b .lt_do_cov
.lt_nf2s:
    cmp w9, SH_OP_F32_TO_S32
    b.ne .lt_nif
    mov w2, IR3_TYPE_F32
    mov w3, IR3_TYPE_S32
.lt_do_cov:
    add w0, w10, IR3_V0_BASE
    add w1, w11, IR3_V0_BASE
    bl sh_ir3_cov
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_alu_sync

    // Structured Control Flow: IF, ELSE, ENDIF, WHILE_BEGIN, WHILE_COND, WHILE_END
.lt_nif:
    cmp w9, SH_OP_IF
    b.ne .lt_nelse
    ldr x14, [sp, 120]
    cmp x14, SH_CF_MAX_DEPTH
    b.hs .lt_bad
    and w1, w13, 0xff                   // cond
    lsr w15, w13, 8                     // cmptype
    mov w0, IR3_CMPS_U
    cmp w15, SH_CMPTYPE_F32
    b.ne .lt_if_s
    mov w0, IR3_CMPS_F
    b .lt_if_ct
.lt_if_s:
    cmp w15, SH_CMPTYPE_S32
    b.ne .lt_if_ct
    mov w0, IR3_CMPS_S
.lt_if_ct:
    mov w2, IR3_P0_X
    add w3, w11, IR3_V0_BASE
    add w4, w12, IR3_V0_BASE
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 5
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // br_idx
    mov w0, 1
    mov w1, 0
    bl sh_ir3_br
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    mov w0, IR3_CF_IF
    str w0, [x15, 0]
    str w27, [x15, 4]
    str wzr, [x15, 8]
    add x14, x14, 1
    str x14, [sp, 120]
    ldr x0, [sp, 128]
    cmp x14, x0
    csel x0, x14, x0, hi
    str x0, [sp, 128]
    b .lt_nx

.lt_nelse:
    cmp w9, SH_OP_ELSE
    b.ne .lt_nendif
    ldr x14, [sp, 120]
    cbz x14, .lt_bad
    sub x14, x14, 1
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    ldr w0, [x15, 0]
    cmp w0, IR3_CF_IF
    b.ne .lt_bad
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // jmp_idx
    mov w0, 0
    bl sh_ir3_jump
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x15, [sp, 88]
    lsr x15, x15, 3                     // else_idx
    bl sh_ir3_jp_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    sub x14, x14, 1
    add x9, sp, 136
    add x9, x9, x14, lsl 4
    ldr w10, [x9, 4]                    // br_idx
    sub w11, w15, w10
    add x12, x22, x10, lsl 3
    str w11, [x12]
    mov w0, IR3_CF_IF_ELSE
    str w0, [x9, 0]
    str w27, [x9, 4]
    b .lt_nx

.lt_nendif:
    cmp w9, SH_OP_ENDIF
    b.ne .lt_nwbegin
    ldr x14, [sp, 120]
    cbz x14, .lt_bad
    sub x14, x14, 1
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    ldr w0, [x15, 0]
    cmp w0, IR3_CF_IF
    b.eq .lt_eif_ok
    cmp w0, IR3_CF_IF_ELSE
    b.ne .lt_bad
.lt_eif_ok:
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // merge_idx
    bl sh_ir3_jp_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    sub x14, x14, 1
    str x14, [sp, 120]
    add x9, sp, 136
    add x9, x9, x14, lsl 4
    ldr w10, [x9, 4]
    sub w11, w27, w10
    add x12, x22, x10, lsl 3
    str w11, [x12]
    b .lt_nx

.lt_nwbegin:
    cmp w9, SH_OP_WHILE_BEGIN
    b.ne .lt_nwcond
    ldr x14, [sp, 120]
    cmp x14, SH_CF_MAX_DEPTH
    b.hs .lt_bad
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // hdr_idx
    bl sh_ir3_jp_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    mov w0, IR3_CF_WHILE_HDR
    str w0, [x15, 0]
    str wzr, [x15, 4]
    str w27, [x15, 8]
    add x14, x14, 1
    str x14, [sp, 120]
    ldr x0, [sp, 128]
    cmp x14, x0
    csel x0, x14, x0, hi
    str x0, [sp, 128]
    b .lt_nx

.lt_nwcond:
    cmp w9, SH_OP_WHILE_COND
    b.ne .lt_nwend
    ldr x14, [sp, 120]
    cbz x14, .lt_bad
    sub x14, x14, 1
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    ldr w0, [x15, 0]
    cmp w0, IR3_CF_WHILE_HDR
    b.ne .lt_bad
    and w1, w13, 0xff
    lsr w15, w13, 8
    mov w0, IR3_CMPS_U
    cmp w15, SH_CMPTYPE_F32
    b.ne .lt_wc_s
    mov w0, IR3_CMPS_F
    b .lt_wc_ct
.lt_wc_s:
    cmp w15, SH_CMPTYPE_S32
    b.ne .lt_wc_ct
    mov w0, IR3_CMPS_S
.lt_wc_ct:
    mov w2, IR3_P0_X
    add w3, w11, IR3_V0_BASE
    add w4, w12, IR3_V0_BASE
    bl sh_ir3_cat2
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    mov w0, 5
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // br_idx
    mov w0, 1
    mov w1, 0
    bl sh_ir3_br
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    sub x14, x14, 1
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    mov w0, IR3_CF_WHILE_COND
    str w0, [x15, 0]
    str w27, [x15, 4]
    b .lt_nx

.lt_nwend:
    cmp w9, SH_OP_WHILE_END
    b.ne .lt_bad
    ldr x14, [sp, 120]
    cbz x14, .lt_bad
    sub x14, x14, 1
    add x15, sp, 136
    add x15, x15, x14, lsl 4
    ldr w0, [x15, 0]
    cmp w0, IR3_CF_WHILE_COND
    b.ne .lt_bad
    ldr w10, [x15, 8]                   // hdr_idx
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // back_idx
    sub w0, w10, w27
    bl sh_ir3_jump
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x27, [sp, 88]
    lsr x27, x27, 3                     // exit_idx
    bl sh_ir3_jp_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    ldr x14, [sp, 120]
    sub x14, x14, 1
    str x14, [sp, 120]
    add x9, sp, 136
    add x9, x9, x14, lsl 4
    ldr w10, [x9, 4]
    sub w11, w27, w10
    add x12, x22, x10, lsl 3
    str w11, [x12]
    b .lt_nx

.lt_alu_sync:
    mov w0, 3
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push

.lt_nx:
    add x25, x25, 1
    b .lt_lp

.lt_fin:
    ldr x0, [sp, 120]
    cbnz x0, .lt_bad
    ldr x0, [sp, 96]
    cbnz x0, .lt_pad
    mov w0, 0
    mov w1, 1
    mov w2, 1
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    bl sh_ir3_end
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push

.lt_pad:
    ldr x25, [sp, 88]
    lsr x25, x25, 3                     // insns
    add x26, x25, 4 + IR3_ALIGN - 1
    lsr x26, x26, 4
    lsl x26, x26, 4                     // target_insns
    lsl x27, x26, 3                     // target_bytes
.lt_pad_lp:
    ldr x25, [sp, 88]
    cmp x25, x27
    b.hs .lt_meta
    mov w0, 0
    mov w1, 0
    mov w2, 0
    bl sh_ir3_nop
    mov x2, x0
    mov x0, x22
    add x1, sp, 88
    bl sh_ir3_push
    b .lt_pad_lp

.lt_meta:
    str x27, [x21, SMETA_SIZE]
    lsr x0, x26, 4
    str x0,  [x21, SMETA_INSTRLEN]
    ldr x0, [sp, 112]
    str x0,  [x21, SMETA_FULLREGS]
    mov x0, 4
    str x0,  [x21, SMETA_CONSTVEC4S]
    ldr x0, [sp, 128]
    lsl x0, x0, 1
    cmp x0, 64
    mov x1, 64
    csel x0, x1, x0, hi
    str x0,  [x21, SMETA_BSTACK]
    mov x0, x22
    mov x1, x27
    b .lt_ret

    // Target 3: spirv10 (delegates directly to Layer 1 std/gpu/spirv.asm!)
.lt_spirv:
    mov x0, x20
    adr x1, sh_s_tgt_spv
    bl sys.strcaseeq
    cbz x0, .lt_bad

    // Allocate generous u32 buffer: (op_len * 32 + 256) words
    ldr x22, [x19, SD_OP_LEN]
    lsl x23, x22, 5
    add x23, x23, 256           // cap_words
    lsl x0, x23, 2
    bl sys.alloc
    mov x24, x0                 // out_buf (u32*)

    // Build shir.ShaderIr (40 B) at [sp, 88] and shir.ShaderArtifact (32 B) at [sp, 128]
    ldr x4, [x19, SD_OPS]
    str x4,  [sp, 88 + shir.ShaderIr.ops]
    str x22, [sp, 88 + shir.ShaderIr.count]
    str x22, [sp, 88 + shir.ShaderIr.cap]
    ldr w4, [x19, SD_LOCAL_X]
    str w4,  [sp, 88 + shir.ShaderIr.local_x]
    ldr w4, [x19, SD_LOCAL_Y]
    str w4,  [sp, 88 + shir.ShaderIr.local_y]
    ldr w4, [x19, SD_LOCAL_Z]
    str w4,  [sp, 88 + shir.ShaderIr.local_z]
    ldr w4, [x19, SD_NUM_BUFS]
    str w4,  [sp, 88 + shir.ShaderIr.num_bufs]

    add x0, sp, 88
    mov x1, x24
    mov x2, x23
    add x3, sp, 128
    bl gpu_spv.spirv_lower_shader_ir
    cbz x0, .lt_bad

    ldr x25, [sp, 128 + shir.ShaderArtifact.code_bytes]
    ldr w26, [sp, 128 + shir.ShaderArtifact.instr_units]
    str x25, [x21, SMETA_SIZE]
    str x26, [x21, SMETA_INSTRLEN]
    mov x0, x24
    mov x1, x25
    b .lt_ret

.lt_bad:
    mov x0, 0
    mov x1, 0
.lt_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 400
    ret

// ============================================================================
// emit_as(x0=mid, x1=scope, x2=bits, x3=target_mod, x4=sh_name,
//         x5=toks, x6=ntoks, x7=pos_ptr)
// Caller passes 4 extra args on stack before bl:
//   [sp_in+0]=file, [sp_in+8]=line, [sp_in+16]=prev_lbl_sid, [sp_in+24]=cur_region
// ============================================================================
emit_as:
    stp x29, x30, [sp, -224]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Caller extra args sit at [sp, 224 + 0..24]:
    //   224=file, 232=line, 240=prev_lbl, 248=cur_region
    // Locals: [sp, 88]=mid, [sp, 96]=scope, [sp, 104]=bits, [sp, 112]=meta_pfx, [sp, 120]=ShaderMeta(88B)
    str x0, [sp, 88]
    str x1, [sp, 96]
    str x2, [sp, 104]
    mov x19, x3                 // target_mod
    mov x20, x4                 // sh_name
    mov x21, x5                 // toks
    mov x22, x6                 // ntoks
    mov x23, x7                 // pos_ptr
    str xzr, [sp, 112]          // meta_pfx = NULL

    // Consume 'as'
    ldr x1, [x23]
    add x1, x1, 1
    str x1, [x23]

    // Reject inside nobits or address region
    ldr x8, [sp, 248]           // cur_region
    cmp x8, 0
    b.lt .ea_reg_ok
    mov x0, x8
    bl core.reg_ptr
    ldr x9, [x0, kyogre.RG_ATTRS]
    mov x10, kyogre.REG_ATTR_NOBITS | kyogre.REG_ATTR_ADDRESS
    tst x9, x10
    b.ne .ea_err_nobits
.ea_reg_ok:

    // Parse target name
    ldr x1, [x23]
    cmp x1, x22
    b.ge .ea_err_syn
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .ea_err_syn
    ldr x24, [x0, kyogre.TK_TEXT]   // target_name
    ldr x1, [x23]
    add x1, x1, 1
    str x1, [x23]

    // Optional `, meta=<prefix>`
    cmp x1, x22
    b.ge .ea_eol
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .ea_eol
    ldr x1, [x23]
    add x1, x1, 1
    str x1, [x23]
    add x2, x1, 2
    cmp x2, x22
    b.ge .ea_err_syn
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .ea_err_syn
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, sh_s_meta
    bl sys.strcaseeq
    cbz x0, .ea_err_syn
    mov x0, x21
    ldr x1, [x23]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EQ
    b.ne .ea_err_syn
    mov x0, x21
    ldr x1, [x23]
    add x1, x1, 2
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .ea_err_syn
    ldr x25, [x0, kyogre.TK_TEXT]   // meta_pfx
    ldr x1, [x23]
    add x1, x1, 3
    str x1, [x23]
    mov x0, x25
    bl core.is_reserved
    cbnz x0, .ea_err_meta
    mov x0, x25
    bl core.find_mod_by_name
    cmp x0, 0
    b.ge .ea_err_meta
    str x25, [sp, 112]

.ea_eol:
    mov x0, x21
    mov x1, x22
    ldr x2, [x23]
    bl at_eol
    cbz x0, .ea_err_syn
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl sh_skip_line

    // Lookup shader declaration
    mov x0, x19
    mov x1, x20
    bl find_decl
    cmp x0, 0
    b.lt .ea_err_unk
    bl sh_ptr
    mov x1, x24                 // target_name
    add x2, sp, 120             // ShaderMeta*
    bl lower_target
    cbz x0, .ea_err_tgt
    mov x25, x0                 // bytes_ptr
    mov x26, x1                 // bytes_len

    // Emit single STMT_DATA with single DI_KIND=1 raw byte buffer
    bl core.mark_org_blocked
    mov x0, kyogre.DI_SIZE
    bl sys.alloc
    mov x27, x0
    mov x1, 1
    str x1, [x27, kyogre.DI_KIND]
    ldr x1, [sp, 232]
    str x1, [x27, kyogre.DI_LINE]
    str x25, [x27, kyogre.DI_PTR]
    str x26, [x27, kyogre.DI_LEN]

    mov x0, kyogre.STMT_DATA
    ldr x1, [sp, 224]           // file
    ldr x2, [sp, 232]           // line
    ldr x3, [sp, 88]            // mid
    ldr x4, [sp, 96]            // scope
    ldr x5, [sp, 104]           // bits
    bl core.add_stmt
    mov x1, 1
    str x1,  [x0, kyogre.SN_ARG1]   // data_width = 1
    str x27, [x0, kyogre.SN_ARG2]   // data_items = DataItem*
    str x1,  [x0, kyogre.SN_ARG3]   // data_count = 1

    // Determine metadata prefix: explicit meta= or immediately preceding non-local label
    ldr x25, [sp, 112]
    cbnz x25, .ea_def_meta
    ldr x0, [sp, 240]           // prev_lbl_sid
    cmp x0, 0
    b.lt .ea_ret
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_LABEL
    b.ne .ea_ret
    ldr x25, [x0, kyogre.SM_NAME]
    mov x0, x25
    bl core.find_mod_by_name
    cmp x0, 0
    b.ge .ea_ret

.ea_def_meta:
    // Define all 12 metadata constants from ShaderMeta table
    adr x26, sh_meta_fields
    mov x27, 0
.ea_m_lp:
    cmp x27, 12
    b.ge .ea_ret
    ldr x1, [x26, x27, lsl 3]
    mov x0, x25
    bl sys.str_join_dot
    mov x3, x0                  // full_name
    add x9, sp, 120
    ldr x4, [x9, x27, lsl 3]    // val lo
    ldr x0, [sp, 88]            // mid
    ldr x1, [sp, 96]            // scope
    ldr x2, [sp, 104]           // bits
    mov x5, 0                   // hi = 0
    ldr x6, [sp, 224]           // file
    ldr x7, [sp, 232]           // line
    bl core.add_const_int
    add x27, x27, 1
    b .ea_m_lp

.ea_err_nobits:
    ldr x0, [sp, 224]
    ldr x1, [sp, 232]
    adr x2, sh_m_ea_nobits
    bl sys.diag_err
    b .ea_skip_ret
.ea_err_meta:
    ldr x0, [sp, 224]
    ldr x1, [sp, 232]
    adr x2, sh_m_ea_meta
    bl sys.diag_err
    b .ea_skip_ret
.ea_err_syn:
    ldr x0, [sp, 224]
    ldr x1, [sp, 232]
    adr x2, sh_m_ea_syn
    bl sys.diag_err
.ea_skip_ret:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl sh_skip_line
    b .ea_ret
.ea_err_unk:
    ldr x0, [sp, 224]
    ldr x1, [sp, 232]
    adr x2, sh_m_ea_unk
    bl sys.diag_err
    b .ea_ret
.ea_err_tgt:
    ldr x0, [sp, 224]
    ldr x1, [sp, 232]
    adr x2, sh_m_ea_tgt
    bl sys.diag_err
.ea_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 224
    ret

// ---- String Tables ----
sh_s_compute:    byte "compute", 0
sh_s_local:      byte "local", 0
sh_s_end:        byte "end", 0
sh_s_end_shader: byte "end_shader", 0
sh_s_buffer:     byte "buffer", 0
sh_s_uniform:    byte "uniform", 0
sh_s_let:        byte "let", 0
sh_s_load32:     byte "load32", 0
sh_s_store32:    byte "store32", 0
sh_s_local_id:   byte "local_id", 0
sh_s_wg_id:      byte "wg_id", 0
sh_s_global_id:  byte "global_id", 0
sh_s_shader:     byte "shader", 0
sh_s_as:         byte "as", 0
sh_s_meta:       byte "meta", 0
sh_s_if:         byte "if", 0
sh_s_then:       byte "then", 0
sh_s_else:       byte "else", 0
sh_s_elseif:     byte "elseif", 0
sh_s_while:      byte "while", 0
sh_s_do:         byte "do", 0
sh_s_repeat:     byte "repeat", 0
sh_s_until:      byte "until", 0
sh_s_match:      byte "match", 0
sh_s_when:       byte "when", 0
sh_s_u32:        byte "u32", 0
sh_s_f32:        byte "f32", 0
sh_s_s32:        byte "s32", 0
sh_s_fadd:       byte "fadd", 0
sh_s_fsub:       byte "fsub", 0
sh_s_fmul:       byte "fmul", 0
sh_s_fmin:       byte "fmin", 0
sh_s_fmax:       byte "fmax", 0
sh_s_fma:        byte "fma", 0
sh_s_fneg:       byte "fneg", 0
sh_s_fabs:       byte "fabs", 0
sh_s_frcp:       byte "frcp", 0
sh_s_frsq:       byte "frsq", 0
sh_s_fsqrt:      byte "fsqrt", 0
sh_s_ffloor:     byte "ffloor", 0
sh_s_u2f:        byte "u32_to_f32", 0
sh_s_f2u:        byte "f32_to_u32", 0
sh_s_s2f:        byte "s32_to_f32", 0
sh_s_f2s:        byte "f32_to_s32", 0
sh_s_tgt_ir:     byte "shader_ir", 0
sh_s_tgt_a7:     byte "adreno_a7xx", 0
sh_s_tgt_spv:    byte "spirv10", 0

sh_mf_size:      byte "SIZE", 0
sh_mf_ilen:      byte "INSTRLEN", 0
sh_mf_fregs:     byte "FULLREGS", 0
sh_mf_cv4:       byte "CONSTVEC4S", 0
sh_mf_bcb:       byte "BUF_CBASE", 0
sh_mf_ucb:       byte "USER_CBASE", 0
sh_mf_opc:       byte "OP_COUNT", 0
sh_mf_nbuf:      byte "NUM_BUFS", 0
sh_mf_lx:        byte "LOCAL_X", 0
sh_mf_ly:        byte "LOCAL_Y", 0
sh_mf_lz:        byte "LOCAL_Z", 0
sh_mf_bstack:    byte "BRANCHSTACK", 0

sh_m_sh_hdr:     byte "malformed 'shader compute <name>, local=(lx, ly, lz)' header", 0
sh_m_sh_stmt:    byte "invalid statement inside 'shader' block", 0
sh_m_sh_eof:     byte "unterminated 'shader' block (missing 'end')", 0
sh_m_sh_dup:     byte "duplicate shader declaration in module", 0
sh_m_sh_lim:     byte "exceeded maximum shader declarations", 0
sh_m_ea_nobits:  byte "shader 'emit ... as ...' is not allowed inside an address or nobits region", 0
sh_m_ea_meta:    byte "shader meta prefix cannot be a reserved name or module alias", 0
sh_m_ea_syn:     byte "malformed shader 'emit <name> as <target> [, meta=<prefix>]'", 0
sh_m_ea_unk:     byte "unknown shader in 'emit ... as ...'", 0
sh_m_ea_tgt:     byte "unknown shader emit target (supported: adreno_a7xx, spirv10, shader_ir)", 0

align 8
sh_res_tbl:
    qword sh_s_local_id, sh_s_wg_id, sh_s_global_id
    qword sh_s_buffer, sh_s_uniform, sh_s_let
    qword sh_s_load32, sh_s_store32, sh_s_end_shader, sh_s_end
    qword sh_s_shader, sh_s_compute, sh_s_local, sh_s_as, sh_s_meta
    qword sh_s_if, sh_s_then, sh_s_else, sh_s_elseif, sh_s_while, sh_s_do
    qword sh_s_repeat, sh_s_until, sh_s_match, sh_s_when
    qword sh_s_u32, sh_s_f32, sh_s_s32
    qword sh_s_fadd, sh_s_fsub, sh_s_fmul, sh_s_fmin, sh_s_fmax, sh_s_fma
    qword sh_s_fneg, sh_s_fabs, sh_s_frcp, sh_s_frsq, sh_s_fsqrt, sh_s_ffloor
    qword sh_s_u2f, sh_s_f2u, sh_s_s2f, sh_s_f2s, 0

align 8
sh_builtin_tbl:
    qword sh_s_fadd,   SH_OP_FADD,       2
    qword sh_s_fsub,   SH_OP_FSUB,       2
    qword sh_s_fmul,   SH_OP_FMUL,       2
    qword sh_s_fmin,   SH_OP_FMIN,       2
    qword sh_s_fmax,   SH_OP_FMAX,       2
    qword sh_s_fma,    SH_OP_FMA,        3
    qword sh_s_fneg,   SH_OP_FNEG,       1
    qword sh_s_fabs,   SH_OP_FABS,       1
    qword sh_s_frcp,   SH_OP_FRCP,       1
    qword sh_s_frsq,   SH_OP_FRSQ,       1
    qword sh_s_fsqrt,  SH_OP_FSQRT,      1
    qword sh_s_ffloor, SH_OP_FFLOOR,     1
    qword sh_s_u2f,    SH_OP_U32_TO_F32, 1
    qword sh_s_f2u,    SH_OP_F32_TO_U32, 1
    qword sh_s_s2f,    SH_OP_S32_TO_F32, 1
    qword sh_s_f2s,    SH_OP_F32_TO_S32, 1
    qword 0, 0, 0

sh_meta_fields:
    qword sh_mf_size, sh_mf_ilen, sh_mf_fregs, sh_mf_cv4, sh_mf_bcb, sh_mf_ucb
    qword sh_mf_opc, sh_mf_nbuf, sh_mf_lx, sh_mf_ly, sh_mf_lz, sh_mf_bstack
