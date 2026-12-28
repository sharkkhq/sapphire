// selfhost/shader.asm — First-class Portable GPU Shaders (shader compute ... end & emit ... as ...)
// Byte-for-byte mirror of src/shader.c and std/gpu/adreno/ir3.hydro.
// x28 = State* throughout.

SHADER_INIT   = 32
SH_OPS_INIT   = 64
SH_ALIAS_INIT = 32

SH_VREG_MAX     = 128
SH_BUF_MAX      = 4
SH_UNIF_MAX     = 64
SH_TEX_MAX      = 4
SH_CF_MAX_DEPTH = 32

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
SH_SYS_IN_POS_X    = 9
SH_SYS_IN_COL_X    = 13
SH_SYS_IN_UV_X     = 17
SH_SYS_INSTANCE_ID = 21
SH_SYS_COUNT       = 22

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
SH_OP_WHILE_BEGIN      = 37
SH_OP_WHILE_COND       = 38
SH_OP_WHILE_END        = 39
SH_OP_LOAD_SHARED_U32  = 40
SH_OP_STORE_SHARED_U32 = 41
SH_OP_BARRIER          = 42
SH_OP_ATOMIC_ADD_U32   = 43
SH_OP_SHARED_BYTES     = 44
SH_OP_BARY_F           = 45
SH_OP_SAMPLE_TEX2D     = 46
SH_OP_FSIN             = 47
SH_OP_FCOS             = 48
SH_OP_FEXP2            = 49
SH_OP_FLOG2            = 50
SH_OP_FFRACT           = 51
SH_OP_SELECT           = 52
SH_OP_F16_LO_TO_F32    = 53
SH_OP_F16_HI_TO_F32    = 54
SH_OP_PACK_F16         = 55
SH_OP_DDX              = 56
SH_OP_DDY              = 57
SH_OP_CMP              = 58
SH_OP_FADD_IMM         = 59
SH_OP_FSUB_IMM         = 60
SH_OP_FMUL_IMM         = 61
SH_OP_FMIN_IMM         = 62
SH_OP_FMAX_IMM         = 63
SH_OP_FRSUB_IMM        = 64
SH_OP_FMAMK            = 65
SH_OP_FMAAK            = 66
SH_OP_FNMA             = 67
SH_OP_FSIN_TURN        = 68
SH_OP_FCOS_TURN        = 69
SH_MAX_SHARED_BYTES    = 32768

SH_ALIAS_VREG = 0
SH_ALIAS_BUF  = 1
SH_ALIAS_UNIF = 2
SH_ALIAS_TEX  = 3

// ShaderDecl record (128 bytes, stored in State.shaders)
SD_MOD       = 0
SD_NAME      = 8
SD_LOCAL_X   = 16
SD_LOCAL_Y   = 24
SD_LOCAL_Z   = 32
SD_NUM_BUFS  = 40
SD_STAGE     = 44               // u32: 0=compute, 1=vertex, 2=fragment
SD_OPS       = 48
SD_OP_LEN    = 56
SD_FILE      = 64               // source file path (char*)
SD_LINE      = 72               // shader decl header line
SD_EXP_ID    = 80               // expansion_id at shader decl site
SD_OP_LINES  = 88               // u32* parallel array of 1-based line numbers per IR op
SD_ALIASES   = 96               // ShAlias* array (for let alias @ vN names)
SD_ALIAS_LEN = 104              // u64 count of aliases
SD_SIZE      = 128

// GPU target IDs for Defogger SHADERS table
GPU_TGT_SHADER_IR = 1
GPU_TGT_IR3       = 2
GPU_TGT_RDNA2     = 3
GPU_TGT_RDNA3     = 4
GPU_TGT_SPIRV10   = 5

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

// ir3 constants (matching src/shader.c & std/gpu/adreno/ir3.hydro)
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
    ldr x1, [x28, sapphire.ST_SHADERS]
    lsl x2, x0, 7               // * 128 (SD_SIZE)
    add x0, x1, x2
    ret

// find_decl(x0=mod_idx, x1=name) -> x0=idx or -1
find_decl:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    ldr x21, [x28, sapphire.ST_SHADER_LEN]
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
    mov w5, 10
    mul w2, w2, w5
    sub w3, w3, '0'
    add w2, w2, w3
    cbz w4, .prv_chk
    cmp w4, '0'
    b.lt .prv_no
    cmp w4, '9'
    b.gt .prv_no
    ldrb w6, [x0, 4]
    cbnz w6, .prv_no
    mul w2, w2, w5
    sub w4, w4, '0'
    add w2, w2, w4
.prv_chk:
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
    ldr x3, [x0, sapphire.TK_KIND]
    cbz x3, .ae_yes
    cmp x3, sapphire.TOK_NEWLINE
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
    ldr x3, [x0, sapphire.TK_KIND]
    cbz x3, .sl_done
    cmp x3, sapphire.TOK_NEWLINE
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
    ldr x3, [x19, sapphire.EX_KIND]
    cmp x3, sapphire.EXPR_SYM
    b.eq .seb_sym
    cmp x3, sapphire.EXPR_UNARY
    b.eq .seb_un
    cmp x3, sapphire.EXPR_BINARY
    b.eq .seb_bin
    mov x0, 0
    b .seb_ret
.seb_sym:
    ldr x3, [x19, sapphire.EX_B]
    cbz x3, .seb_ret0
    mov x0, x3
    bl parse_raw_vreg
    cmp x0, 0
    b.ge .seb_ret1
    cbz x20, .seb_ret0
    mov x0, x20
    mov x1, x21
    ldr x2, [x19, sapphire.EX_B]
    mov x3, -1
    bl find_alias
    cmp x0, 0
    b.ge .seb_ret1
    b .seb_ret0
.seb_un:
    ldr x0, [x19, sapphire.EX_A]
    mov x1, x20
    mov x2, x21
    bl sh_expr_uses_binding
    b .seb_ret
.seb_bin:
    ldr x0, [x19, sapphire.EX_A]
    mov x1, x20
    mov x2, x21
    bl sh_expr_uses_binding
    cbnz x0, .seb_ret1
    ldr x0, [x19, sapphire.EX_B]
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
// Dynamically grows ops_buf and parallel op_lines via [x1,-8]=ops_buf, [x1,0]=op_len,
// [x1,56]=op_cap, [x1,128]=op_lines_buf, [x1,136]=cur_line (parse_decl frame).
sh_push_op:
    ldr x7, [x1]
    ldr x8, [x1, 56]
    cmp x7, x8
    b.lt .spo_write
    // Grow ops_buf & op_lines_buf: new_cap = cap * 2
    stp x29, x30, [sp, -64]!
    stp x1, x2, [sp, 16]
    stp x3, x4, [sp, 32]
    stp x5, x6, [sp, 48]
    lsl x8, x8, 1
    str x8, [x1, 56]
    lsl x0, x8, 3
    bl sys.alloc                // x0 = new_ops_buf
    ldp x1, x2, [sp, 16]
    ldr x9, [x1, -8]            // old_ops_buf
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
    // Grow parallel op_lines_buf (u32[new_cap])
    ldr x8, [x1, 56]
    lsl x0, x8, 2
    bl sys.alloc                // x0 = new_lines_buf
    ldp x1, x2, [sp, 16]
    ldr x9, [x1, 128]           // old_lines_buf
    ldr x7, [x1]                // op_len
    mov x10, 0
.spo_lcp:
    cmp x10, x7
    b.ge .spo_lcp_done
    ldr w11, [x9, x10, lsl 2]
    str w11, [x0, x10, lsl 2]
    add x10, x10, 1
    b .spo_lcp
.spo_lcp_done:
    str x0, [x1, 128]
    ldr x0, [x1, -8]            // restore x0 = new_ops_buf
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
    ldr x9, [x1, 128]           // op_lines_buf
    ldr x10, [x1, 136]          // cur_line
    str w10, [x9, x7, lsl 2]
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
    stp x29, x30, [sp, -320]!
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
    // [sp, 264] = shared_bytes, [sp, 272] = stage (0=compute, 1=vertex, 2=fragment)
    // [sp, 280] = op_lines_buf (must stay at [sp+152 + 128] for sh_push_op)
    // [sp, 288] = cur_line (must stay at [sp+152 + 136] for sh_push_op)
    // [sp, 296] = decl_exp_id
    mov x19, x0                 // mid
    str x1, [sp, 88]            // scope
    mov x20, x2                 // toks
    mov x21, x3                 // ntoks
    mov x22, x4                 // pos_ptr
    mov x23, x5                 // file
    ldr x6, [x28, sapphire.ST_CUR_EXP]
    str x6, [sp, 296]           // decl_exp_id

    // Capture kw_line & consume 'shader'
    ldr x1, [x22]
    mov x0, x20
    bl lexer.tok_ptr
    ldr x6, [x0, sapphire.TK_LINE]
    str x6, [sp, 104]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Expect 'compute', 'vertex', or 'fragment'
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x24, 0                  // stage: 0=compute, 1=vertex, 2=fragment
    mov x0, x25
    adr x1, sh_s_compute
    bl sys.strcaseeq
    cbnz x0, .pd_stage_ok
    mov x24, 1
    mov x0, x25
    adr x1, sh_s_vertex
    bl sys.strcaseeq
    cbnz x0, .pd_stage_ok
    mov x24, 2
    mov x0, x25
    adr x1, sh_s_fragment
    bl sys.strcaseeq
    cbz x0, .pd_hdr_err
.pd_stage_ok:
    str x24, [sp, 272]          // persist stage across body parsing
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // Expect shader <name>
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x5, [x0, sapphire.TK_TEXT]
    str x5, [sp, 96]
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    // For vertex/fragment stages: local=(1,1,1), shared=0, expect EOL directly
    cbz x24, .pd_hdr_compute
    mov x4, 1
    str x4, [sp, 112]
    str x4, [sp, 120]
    str x4, [sp, 128]
    str xzr, [sp, 264]
    b .pd_hdr_eol
.pd_hdr_compute:

    // Expect ',' 'local' '=' '('
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x0, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]

    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LPAREN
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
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

    // Expect ')', optional `, shared=<bytes>`, and EOL
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RPAREN
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    str xzr, [sp, 264]          // shared_bytes = 0 (default)

    // Optional `, shared=<expr>`
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbnz x0, .pd_hdr_eol
    ldr x1, [x22]
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_hdr_err
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, sh_s_shared
    bl sys.strcaseeq
    cbz x0, .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_hdr_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .pd_hdr_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, 64
    mov x4, x19
    ldr x5, [sp, 88]
    mov x6, 0
    mov x7, 0
    bl sh_eval_const
    cbz x2, .pd_hdr_err
    cbnz x1, .pd_hdr_err
    tst x0, 3
    b.ne .pd_hdr_err
    movi x4, SH_MAX_SHARED_BYTES
    cmp x0, x4
    b.hi .pd_hdr_err
    str x0, [sp, 264]           // shared_bytes

.pd_hdr_eol:
    mov x0, x20
    mov x1, x21
    ldr x2, [x22]
    bl at_eol
    cbz x0, .pd_hdr_err
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl sh_skip_line

    // Allocate ops_buf, parallel op_lines_buf (dynamically grown by sh_push_op), and aliases_buf
    mov x0, SH_OPS_INIT * 8
    bl sys.alloc
    str x0, [sp, 144]
    str xzr, [sp, 152]
    mov x0, SH_OPS_INIT * 4
    bl sys.alloc
    str x0, [sp, 280]
    ldr x0, [sp, 104]           // kw_line as initial cur_line
    str x0, [sp, 288]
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

    // If shared_bytes > 0, emit SH_OP_SHARED_BYTES as op 0
    ldr x6, [sp, 264]
    cbz x6, .pd_body
    ldr x0, [sp, 144]
    add x1, sp, 152
    mov w2, SH_OP_SHARED_BYTES
    mov w3, 0
    mov w4, 0
    mov w5, 0
    bl sh_push_op

    // ---- Body statement loop ----
.pd_body:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_body_done
    mov x0, x20
    bl lexer.tok_ptr
    mov x24, x0                 // t0
    ldr x4, [x24, sapphire.TK_KIND]
    cbz x4, .pd_body_done       // TOK_EOF
    cmp x4, sapphire.TOK_NEWLINE
    b.ne .pd_line
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .pd_body

.pd_line:
    ldr x26, [x24, sapphire.TK_LINE]  // lline (load before checking TOK_IDENT!)
    str x26, [sp, 288]              // cur_line for sh_push_op
    cmp x4, sapphire.TOK_LPAREN
    b.eq .pd_tuple_sample
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x25, [x24, sapphire.TK_TEXT]  // kw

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
    str x0, [sp, 192]           // [sp, 192] = is_while (0=if, 1=while, 0x10000|dst=cmp expr)
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x0, 2
    b.hs .pd_cf_no_depth
    ldr x5, [sp, 216]
    cmp x5, SH_CF_MAX_DEPTH
    b.hs .pd_line_err
.pd_cf_no_depth:
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    mov x5, -1
    cmp x4, sapphire.TOK_LT
    b.ne .cf_le
    mov x5, SH_CMP_LT
    b .cf_cmp1
.cf_le:
    cmp x4, sapphire.TOK_LE
    b.ne .cf_gt
    mov x5, SH_CMP_LE
    b .cf_cmp1
.cf_gt:
    cmp x4, sapphire.TOK_GT
    b.ne .cf_ge
    mov x5, SH_CMP_GT
    b .cf_cmp1
.cf_ge:
    cmp x4, sapphire.TOK_GE
    b.ne .cf_eq
    mov x5, SH_CMP_GE
    b .cf_cmp1
.cf_eq:
    cmp x4, sapphire.TOK_EQEQ
    b.ne .cf_neq
    mov x5, SH_CMP_EQ
    b .cf_cmp1
.cf_neq:
    cmp x4, sapphire.TOK_NEQ
    b.ne .cf_bang
    mov x5, SH_CMP_NE
    b .cf_cmp1
.cf_bang:
    cmp x4, sapphire.TOK_BANG
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 248]           // rhs_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    // Check if this is `vD = cmp <type> <vA> <op> <vB>` (encoded as 0x10000 | dst_v in [sp, 192])
    ldr x5, [sp, 192]
    cmp x5, 2
    b.lo .cf_expect_kw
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
    mov w2, SH_OP_CMP
    ldr x3, [sp, 192]
    and w3, w3, 0xff            // dst_v
    ldr x4, [sp, 240]           // lhs_v
    ldr x5, [sp, 248]           // rhs_v
    ldr x6, [sp, 200]           // imm32 = cmp | (cmptype << 8)
    bl sh_push_op
    b .pd_body
.cf_expect_kw:
    // Expect 'then' (if) or 'do' (while) + EOL
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x0, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, sapphire.TK_TEXT]   // alias name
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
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

    // Check `texture <alias> @ <slot>` (vertex or fragment stage, slot 0..3)
    mov x0, x25
    adr x1, sh_s_texture
    bl sys.strcaseeq
    cbz x0, .pd_not_tex
    ldr x0, [sp, 272]
    cbz x0, .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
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
    cmp x0, SH_TEX_MAX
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
    mov x2, SH_ALIAS_TEX
    ldr x3, [sp, 192]
    bl sh_push_alias
    b .pd_body
.pd_not_tex:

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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x27, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_AT
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x0, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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

    // Check `store_shared32 [<off>], <val>`
    mov x0, x25
    adr x1, sh_s_st_sh32
    bl sys.strcaseeq
    cbz x0, .pd_not_st_sh
    ldr x0, [sp, 264]
    cbz x0, .pd_line_err        // requires shared=<bytes> > 0
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    mov w2, SH_OP_STORE_SHARED_U32
    mov w3, 0
    ldr x4, [sp, 200]
    mov w5, w27
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_not_st_sh:

    // Check `barrier` (compute stage only)
    mov x0, x25
    adr x1, sh_s_barrier
    bl sys.strcaseeq
    cbz x0, .pd_not_bar
    ldr x0, [sp, 272]
    cbnz x0, .pd_line_err       // barrier is valid only in shader compute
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
    mov w2, SH_OP_BARRIER
    mov w3, 0
    mov w4, 0
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body
.pd_not_bar:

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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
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
    ldr x4, [x24, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_rhs_const
    ldr x25, [x24, sapphire.TK_TEXT]

    // RHS Form 1: load32 <buf>[<off_vreg>]
    mov x0, x25
    adr x1, sh_s_load32
    bl sys.strcaseeq
    cbz x0, .pd_rhs_ld_sh
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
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

    // RHS Form 1a: load_shared32 [<off_vreg>]
.pd_rhs_ld_sh:
    mov x0, x25
    adr x1, sh_s_ld_sh32
    bl sys.strcaseeq
    cbz x0, .pd_rhs_atom
    ldr x0, [sp, 264]
    cbz x0, .pd_line_err        // requires shared=<bytes> > 0
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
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
    mov w2, SH_OP_LOAD_SHARED_U32
    ldr x3, [sp, 192]
    mov w4, w27
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body

    // RHS Form 1a2: atomic_add32 <buf>[<off_vreg>], <val_vreg>
.pd_rhs_atom:
    mov x0, x25
    adr x1, sh_s_atom_add
    bl sys.strcaseeq
    cbz x0, .pd_rhs_cmp
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 240]           // off_v
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RBRACKET
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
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
    mov w2, SH_OP_ATOMIC_ADD_U32
    ldr x3, [sp, 192]           // dst_v
    ldr x4, [sp, 240]           // off_v
    mov w5, w27                 // val_v
    ldr x6, [sp, 200]           // imm32 = bid
    bl sh_push_op
    b .pd_body

    // RHS Form 1a: Hardware branchless comparison: `vD = cmp <u32|f32|s32> <vA> <op> <vB>`
.pd_rhs_cmp:
    mov x0, x25
    adr x1, sh_s_cmp
    bl sys.strcaseeq
    cbz x0, .pd_rhs_builtin
    ldr x0, [sp, 192]           // dst_v
    orr x0, x0, 0x10000         // tag as SH_OP_CMP for .pd_cf_common
    b .pd_cf_common

    // RHS Form 1b: Math / Conversion builtins: fn(a), fn(a, b), fma(a, b, c),
    // and fragment barycentric interpolation: bary(slot) / bary_last(slot)
.pd_rhs_builtin:
    ldr x1, [x22]
    add x1, x1, 1
    cmp x1, x21
    b.ge .pd_rhs_sys
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LPAREN
    b.ne .pd_rhs_sys
    // Check bary(slot) / bary_last(slot) first
    mov x0, x25
    adr x1, sh_s_bary
    bl sys.strcaseeq
    cbnz x0, .pd_bary_0
    mov x0, x25
    adr x1, sh_s_bary_last
    bl sys.strcaseeq
    cbz x0, .pd_not_bary
    mov x27, 1                  // ei = 1
    b .pd_bary_parse
.pd_bary_0:
    mov x27, 0                  // ei = 0
.pd_bary_parse:
    ldr x0, [sp, 272]
    cmp x0, 2
    b.ne .pd_line_err           // bary()/bary_last() valid only in shader fragment
    ldr x1, [x22]
    add x1, x1, 2               // consume fn and '('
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
    cmp x0, 64
    b.hs .pd_line_err
    str x0, [sp, 200]           // vpc_slot
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RPAREN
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
    mov w2, SH_OP_BARY_F
    ldr x3, [sp, 192]           // dst_v
    ldr x4, [sp, 200]           // src0 = vpc_slot
    mov w5, 0
    mov w6, w27                 // imm32 = ei (0 or 1)
    bl sh_push_op
    b .pd_body
.pd_not_bary:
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
    // Parse arg0 (for fsub(imm, vA), arg0 may be an immediate literal -> SH_OP_FRSUB_IMM!)
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .bi_arg0_imm
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .bi_arg0_imm
    mov x27, x0                 // arg0 = vreg
    str xzr, [sp, 248]          // arg1 = 0
    mov x25, 0                  // arg2 = 0
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .bi_after_arg0
.bi_arg0_imm:
    // Only fsub(imm, vA) -> SH_OP_FRSUB_IMM accepts an immediate as arg0
    ldr x5, [sp, 200]
    cmp x5, SH_OP_FSUB
    b.ne .pd_line_err
    mov x5, SH_OP_FRSUB_IMM
    str x5, [sp, 200]
    ldr x1, [x22]
    mov x10, 0
    mov x11, x1
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_MINUS
    b.ne .bi0_chk_plus
    movi w10, 0x80000000
    add x11, x11, 1
    b .bi0_chk_fl
.bi0_chk_plus:
    cmp x4, sapphire.TOK_PLUS
    b.ne .bi0_chk_fl
    add x11, x11, 1
.bi0_chk_fl:
    cmp x11, x21
    b.ge .bi0_int
    mov x0, x20
    mov x1, x11
    stp x10, x11, [sp, -16]!
    bl lexer.tok_ptr
    ldp x10, x11, [sp], 16
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_FLOAT
    b.ne .bi0_int
    ldr x0, [x0, sapphire.TK_TEXT]
    mov x1, 1
    stp x10, x11, [sp, -16]!
    bl ieee.parse_float_bits
    ldp x10, x11, [sp], 16
    cbz x1, .pd_line_err
    eor w0, w0, w10
    mov w25, w0
    add x11, x11, 1
    str x11, [x22]
    b .bi0_comma
.bi0_int:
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
    mov x25, x0                 // imm32
.bi0_comma:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    mov x27, x0                 // src0 = vA
    str xzr, [sp, 248]          // arg1 = 0
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .bi_rparen
.bi_after_arg0:
    ldr x6, [sp, 240]
    cmp x6, 1
    b.eq .bi_rparen
    // Expect ',' + arg1 (for fadd/fsub/fmul/fmin/fmax, arg1 may be a vreg OR an immediate float/hex literal!)
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .bi_arg1_imm
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .bi_arg1_imm
    str x0, [sp, 248]           // arg1 = vreg
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    ldr x6, [sp, 240]
    cmp x6, 2
    b.eq .bi_rparen
    b .bi_arg2_parse
.bi_arg1_imm:
    // Immediate 2nd operand supported for fadd..fmax (18..22 -> 59..63) AND fma(vA, imm, vC) -> SH_OP_FMAMK (65)!
    ldr x5, [sp, 200]
    cmp x5, SH_OP_FMA
    b.eq .bi_arg1_fmamk
    cmp x5, SH_OP_FADD
    b.lo .pd_line_err
    cmp x5, SH_OP_FMAX
    b.hi .pd_line_err
    add x5, x5, (SH_OP_FADD_IMM - SH_OP_FADD)
    str x5, [sp, 200]
    b .bi_arg1_parse_imm
.bi_arg1_fmamk:
    mov x5, SH_OP_FMAMK
    str x5, [sp, 200]
.bi_arg1_parse_imm:
    // Check optional [+-] TOK_FLOAT literal first, else integer/hex expression via sh_eval_const
    ldr x1, [x22]
    mov x10, 0                  // sign bit (0 or 0x80000000)
    mov x11, x1                 // probe idx
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_MINUS
    b.ne .bi_imm_chk_plus
    movi w10, 0x80000000
    add x11, x11, 1
    b .bi_imm_chk_fl
.bi_imm_chk_plus:
    cmp x4, sapphire.TOK_PLUS
    b.ne .bi_imm_chk_fl
    add x11, x11, 1
.bi_imm_chk_fl:
    cmp x11, x21
    b.ge .bi_imm_int
    mov x0, x20
    mov x1, x11
    stp x10, x11, [sp, -16]!
    bl lexer.tok_ptr
    ldp x10, x11, [sp], 16
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_FLOAT
    b.ne .bi_imm_int
    ldr x0, [x0, sapphire.TK_TEXT]
    mov x1, 1
    stp x10, x11, [sp, -16]!
    bl ieee.parse_float_bits
    ldp x10, x11, [sp], 16
    cbz x1, .pd_line_err
    eor w0, w0, w10
    mov w25, w0
    add x11, x11, 1
    str x11, [x22]
    b .bi_arg1_imm_done
.bi_imm_int:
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
    mov x25, x0                 // imm32 (u32 or f32 bits)
.bi_arg1_imm_done:
    ldr x5, [sp, 200]
    cmp x5, SH_OP_FMAMK
    b.eq .bi_fmamk_arg2
    str xzr, [sp, 248]          // arg1 = 0
    b .bi_rparen
.bi_fmamk_arg2:
    // Expect ',' + vC (stored in src1=[sp,248]; imm32 stays in x25!)
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 248]           // src1 = vC
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .bi_rparen
.bi_arg2_parse:
    // Expect ',' + arg2 (fma: vreg OR immediate -> SH_OP_FMAAK!)
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .bi_arg2_imm
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .bi_arg2_imm
    mov x25, x0                 // arg2 = vreg
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    b .bi_rparen
.bi_arg2_imm:
    // Immediate 3rd arg only for fma(vA, vB, imm) -> SH_OP_FMAAK (66)!
    ldr x5, [sp, 200]
    cmp x5, SH_OP_FMA
    b.ne .pd_line_err
    mov x5, SH_OP_FMAAK
    str x5, [sp, 200]
    ldr x1, [x22]
    mov x10, 0
    mov x11, x1
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_MINUS
    b.ne .bi2_chk_plus
    movi w10, 0x80000000
    add x11, x11, 1
    b .bi2_chk_fl
.bi2_chk_plus:
    cmp x4, sapphire.TOK_PLUS
    b.ne .bi2_chk_fl
    add x11, x11, 1
.bi2_chk_fl:
    cmp x11, x21
    b.ge .bi2_int
    mov x0, x20
    mov x1, x11
    stp x10, x11, [sp, -16]!
    bl lexer.tok_ptr
    ldp x10, x11, [sp], 16
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_FLOAT
    b.ne .bi2_int
    ldr x0, [x0, sapphire.TK_TEXT]
    mov x1, 1
    stp x10, x11, [sp, -16]!
    bl ieee.parse_float_bits
    ldp x10, x11, [sp], 16
    cbz x1, .pd_line_err
    eor w0, w0, w10
    mov w25, w0
    add x11, x11, 1
    str x11, [x22]
    b .bi_rparen
.bi2_int:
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
    mov x25, x0                 // imm32
.bi_rparen:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RPAREN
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

    // RHS Form 2: instance_id | local_id.{x,y,z} | wg_id.{x,y,z} | global_id.{x,y,z} | in_pos/col/uv.{x,y,z,w}
.pd_rhs_sys:
    mov x0, x25
    adr x1, sh_s_instance_id
    bl sys.strcaseeq
    cbz x0, .pd_rhs_sys_dot
    ldr x0, [sp, 272]
    cmp x0, 1
    b.ne .pd_line_err           // instance_id valid only in shader vertex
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
    mov w2, SH_OP_MOV_SYS
    ldr x3, [sp, 192]
    mov w4, SH_SYS_INSTANCE_ID
    mov w5, 0
    mov w6, 0
    bl sh_push_op
    b .pd_body

.pd_rhs_sys_dot:
    ldr x1, [x22]
    add x2, x1, 2
    cmp x2, x21
    b.ge .pd_rhs_unif
    mov x0, x20
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .pd_rhs_unif
    mov x27, -1
    mov x0, x25
    adr x1, sh_s_local_id
    bl sys.strcaseeq
    cbz x0, .pd_sys_wg
    mov x27, SH_SYS_LOCAL_ID_X
    b .pd_sys_ax3
.pd_sys_wg:
    mov x0, x25
    adr x1, sh_s_wg_id
    bl sys.strcaseeq
    cbz x0, .pd_sys_gl
    mov x27, SH_SYS_WG_ID_X
    b .pd_sys_ax3
.pd_sys_gl:
    mov x0, x25
    adr x1, sh_s_global_id
    bl sys.strcaseeq
    cbz x0, .pd_sys_ipos
    mov x27, SH_SYS_GLOBAL_ID_X
    b .pd_sys_ax3
.pd_sys_ipos:
    mov x0, x25
    adr x1, sh_s_in_pos
    bl sys.strcaseeq
    cbz x0, .pd_sys_icol
    mov x27, SH_SYS_IN_POS_X
    b .pd_sys_ax4
.pd_sys_icol:
    mov x0, x25
    adr x1, sh_s_in_col
    bl sys.strcaseeq
    cbz x0, .pd_sys_iuv
    mov x27, SH_SYS_IN_COL_X
    b .pd_sys_ax4
.pd_sys_iuv:
    mov x0, x25
    adr x1, sh_s_in_uv
    bl sys.strcaseeq
    cbz x0, .pd_rhs_unif
    mov x27, SH_SYS_IN_UV_X
    b .pd_sys_ax4
.pd_sys_ax3:
    ldr x0, [sp, 272]
    cbnz x0, .pd_line_err       // local_id/wg_id/global_id valid only in shader compute
    mov x4, 0                   // allow_w = 0
    b .pd_sys_ax
.pd_sys_ax4:
    ldr x0, [sp, 272]
    cmp x0, 1
    b.ne .pd_line_err           // in_pos/in_col valid only in shader vertex
    mov x4, 1                   // allow_w = 1
.pd_sys_ax:
    str x4, [sp, 200]
    mov x0, x20
    ldr x1, [x22]
    add x1, x1, 2
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x5, [x0, sapphire.TK_TEXT]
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
    b.eq .pd_ax_ok
    ldr x4, [sp, 200]
    cbz x4, .pd_line_err
    add x27, x27, 1
    cmp w6, 'w'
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
    ldr x27, [x0, sapphire.TK_KIND]   // op_kind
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_rhs_imm
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_rhs_imm
    mov x25, x0                 // rhs_v
    mov w2, 0xff
    cmp x27, sapphire.TOK_PLUS
    b.ne .bo_sub
    mov w2, SH_OP_ADD_U32
    b .bo_chk
.bo_sub:
    cmp x27, sapphire.TOK_MINUS
    b.ne .bo_mul
    mov w2, SH_OP_SUB_U32
    b .bo_chk
.bo_mul:
    cmp x27, sapphire.TOK_STAR
    b.ne .bo_and
    mov w2, SH_OP_MUL_U32
    b .bo_chk
.bo_and:
    cmp x27, sapphire.TOK_AMP
    b.ne .bo_or
    mov w2, SH_OP_AND_U32
    b .bo_chk
.bo_or:
    cmp x27, sapphire.TOK_PIPE
    b.ne .bo_xor
    mov w2, SH_OP_OR_U32
    b .bo_chk
.bo_xor:
    cmp x27, sapphire.TOK_CARET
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

    cmp x27, sapphire.TOK_SHL
    b.eq .io_shift
    cmp x27, sapphire.TOK_SHR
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
    cmp x27, sapphire.TOK_PLUS
    b.ne .io_sub
    mov w2, SH_OP_ADD_U32_IMM
    b .io_emit
.io_sub:
    cmp x27, sapphire.TOK_MINUS
    b.ne .io_and
    neg w6, w6
    mov w2, SH_OP_ADD_U32_IMM
    b .io_emit
.io_and:
    cmp x27, sapphire.TOK_AMP
    b.ne .io_or
    mov w2, SH_OP_AND_U32_IMM
    b .io_emit
.io_or:
    cmp x27, sapphire.TOK_PIPE
    b.ne .pd_line_err_noskip
    mov w2, SH_OP_OR_U32_IMM
    b .io_emit
.io_shift:
    cbnz x1, .pd_line_err_noskip
    cmp x0, 32
    b.hs .pd_line_err_noskip
    mov w6, w0
    mov w2, SH_OP_SHL_U32_IMM
    cmp x27, sapphire.TOK_SHL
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_MINUS
    b.eq .pd_flt_neg
    cmp x4, sapphire.TOK_PLUS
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
    ldr x4, [x0, sapphire.TK_KIND]
.pd_flt_chk:
    cmp x4, sapphire.TOK_FLOAT
    b.ne .pd_rhs_int
    // Parse exact IEEE-754 f32 bit pattern via ieee.parse_float_bits(text, is_f32=1)
    str x1, [sp, 200]           // save fpos
    ldr x0, [x0, sapphire.TK_TEXT]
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

    // ---- Tuple Texture Sample: (r, g, b, a) = sample2d(tex_alias, u, v) ----
    // Vertex or fragment stage; requires 4 strictly consecutive vregs.
.pd_tuple_sample:
    ldr x0, [sp, 272]
    cbz x0, .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1               // skip '('
    str x1, [x22]
    mov x27, 0                  // idx 0..3
.ts_rlp:
    ldr x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    cbnz x27, .ts_chk_seq
    cmp x0, SH_VREG_MAX - 3
    b.hs .pd_line_err
    str x0, [sp, 192]           // dst_base = r0
    b .ts_sep
.ts_chk_seq:
    ldr x4, [sp, 192]
    add x4, x4, x27
    cmp x0, x4
    b.ne .pd_line_err           // must be strictly consecutive vregs!
.ts_sep:
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x27, 3
    b.eq .ts_rparen
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    add x27, x27, 1
    b .ts_rlp
.ts_rparen:
    cmp x4, sapphire.TOK_RPAREN
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, sh_s_sample2d
    bl sys.strcaseeq
    cbz x0, .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_LPAREN
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    mov x3, SH_ALIAS_TEX
    bl find_alias
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 200]           // tex_idx
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 240]           // u_vreg
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .pd_line_err
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .pd_line_err
    ldr x2, [x0, sapphire.TK_TEXT]
    ldr x0, [sp, 160]
    ldr x1, [sp, 168]
    bl resolve_vreg
    cmp x0, 0
    b.lt .pd_line_err
    str x0, [sp, 248]           // v_vreg
    ldr x1, [x22]
    add x1, x1, 1
    str x1, [x22]
    cmp x1, x21
    b.ge .pd_line_err
    mov x0, x20
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_RPAREN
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
    mov w2, SH_OP_SAMPLE_TEX2D
    ldr x3, [sp, 192]           // dst_base
    ldr x4, [sp, 240]           // u_vreg
    ldr x5, [sp, 248]           // v_vreg
    ldr x6, [sp, 200]           // tex_idx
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
    ldr x5, [x28, sapphire.ST_SHADER_LEN]
    ldr x6, [x28, sapphire.ST_SHADER_CAP]
    cmp x5, x6
    b.lt .pd_st_ok
    // Dynamically grow ST_SHADERS: new_cap = cap * 2
    lsl x6, x6, 1
    str x6, [x28, sapphire.ST_SHADER_CAP]
    lsl x0, x6, 7               // * 128 (SD_SIZE)
    bl sys.alloc
    ldr x7, [x28, sapphire.ST_SHADERS]
    ldr x5, [x28, sapphire.ST_SHADER_LEN]
    lsl x8, x5, 4               // qwords = len * 16 (128 bytes per ShaderDecl)
    mov x9, 0
.pd_st_cp:
    cmp x9, x8
    b.ge .pd_st_cp_done
    ldr x10, [x7, x9, lsl 3]
    str x10, [x0, x9, lsl 3]
    add x9, x9, 1
    b .pd_st_cp
.pd_st_cp_done:
    str x0, [x28, sapphire.ST_SHADERS]
.pd_st_ok:
    add x6, x5, 1
    str x6, [x28, sapphire.ST_SHADER_LEN]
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
    ldr w1, [sp, 136]
    str w1, [x0, SD_NUM_BUFS]
    ldr w1, [sp, 272]
    str w1, [x0, SD_STAGE]
    ldr x1, [sp, 144]
    str x1, [x0, SD_OPS]
    ldr x1, [sp, 152]
    str x1, [x0, SD_OP_LEN]
    str x23, [x0, SD_FILE]
    ldr x1, [sp, 104]
    str x1, [x0, SD_LINE]
    ldr x1, [sp, 296]
    str x1, [x0, SD_EXP_ID]
    ldr x1, [sp, 280]
    str x1, [x0, SD_OP_LINES]
    ldr x1, [sp, 160]
    str x1, [x0, SD_ALIASES]
    ldr x1, [sp, 168]
    str x1, [x0, SD_ALIAS_LEN]
.pd_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 320
    ret

// ============================================================================
// Low-level Adreno A7xx ir3 Encoders (Bit-Exact Mirror of src/shader.c)
// ============================================================================
// lower_target(x0=ShaderDecl*, x1=target, x2=ShaderMeta*, x3=ShaderProvSink*_or_0)
//   -> x0=bytes_ptr, x1=bytes_len, x2=gpu_target_id (1..5)
lower_target:
    stp x29, x30, [sp, -400]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 392] = prov_sink (ShaderProvSink* or 0)
    mov x19, x0                 // ShaderDecl*
    mov x20, x1                 // target
    mov x21, x2                 // ShaderMeta*
    str x3,  [sp, 392]          // prov_sink

    // Populate common meta fields
    ldr x3, [x19, SD_OP_LEN]
    str x3, [x21, SMETA_OP_COUNT]
    ldr w4, [x19, SD_NUM_BUFS]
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
    b.ge .lt_ir_prov
    ldr x5, [x25, x26, lsl 3]
    str x5, [x24, x26, lsl 3]
    add x26, x26, 1
    b .lt_ir_cp
.lt_ir_prov:
    ldr x27, [sp, 392]
    cbz x27, .lt_ir_done
    ldr x5, [x27, shir.ShaderProvSink.recs]
    cbz x5, .lt_ir_done
    ldr x6, [x27, shir.ShaderProvSink.rec_cap]
    mov x26, 0
.lt_ir_plp:
    cmp x26, x22
    b.ge .lt_ir_pdone
    cmp x26, x6
    b.hs .lt_ir_pdone
    add x7, x5, x26, lsl 4
    lsl w8, w26, 3
    str w8, [x7, shir.ShaderProvRec.byte_off]
    mov w8, 8
    str w8, [x7, shir.ShaderProvRec.byte_len]
    str w26, [x7, shir.ShaderProvRec.ir_op_idx]
    str wzr, [x7, shir.ShaderProvRec.flags]
    add x26, x26, 1
    b .lt_ir_plp
.lt_ir_pdone:
    str x26, [x27, shir.ShaderProvSink.rec_cnt]
.lt_ir_done:
    str x23, [x21, SMETA_SIZE]
    str x22, [x21, SMETA_INSTRLEN]
    mov x0, x24
    mov x1, x23
    mov x2, GPU_TGT_SHADER_IR
    b .lt_ret

    // Target 2: adreno_a7xx (delegates directly to Layer 1 std/gpu/adreno/ir3.hydro!)
.lt_adreno:
    mov x0, x20
    adr x1, sh_s_tgt_a7
    bl sys.strcaseeq
    cbz x0, .lt_spirv

    // Allocate generous buffer: (op_len * 16 + 32) * 8 bytes
    ldr x22, [x19, SD_OP_LEN]
    lsl x23, x22, 4
    add x23, x23, 32            // cap_insns
    lsl x0, x23, 3
    bl sys.alloc
    mov x24, x0                 // out_buf (u64*)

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
    ldr w5, [x19, SD_STAGE]
    orr w4, w4, w5, lsl 8
    str w4,  [sp, 88 + shir.ShaderIr.num_bufs]

    add x0, sp, 88
    mov x1, x24
    mov x2, x23
    add x3, sp, 128
    ldr x4, [sp, 392]
    bl gpu_ir3.lower_with_prov
    cbz x0, .lt_bad

    ldr x25, [sp, 128 + shir.ShaderArtifact.code_bytes]
    ldr w26, [sp, 128 + shir.ShaderArtifact.instr_units]
    str x25, [x21, SMETA_SIZE]
    str x26, [x21, SMETA_INSTRLEN]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.full_regs]
    str x4,  [x21, SMETA_FULLREGS]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.const_vec4s]
    str x4,  [x21, SMETA_CONSTVEC4S]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.flags]
    str x4,  [x21, SMETA_BSTACK]
    mov x0, x24
    mov x1, x25
    mov x2, GPU_TGT_IR3
    b .lt_ret

    // Target 3: spirv10 (compute, vertex & fragment; delegates directly to Layer 1 std/gpu/spirv.hydro!)
.lt_spirv:
    mov x0, x20
    adr x1, sh_s_tgt_spv
    bl sys.strcaseeq
    cbz x0, .lt_rdna2

    // Allocate generous u32 buffer: (op_len * 128 + 1024) words (covers preamble + 32 vregs + 78-word sample2d ops)
    ldr x22, [x19, SD_OP_LEN]
    lsl x23, x22, 7
    add x23, x23, 1024          // cap_words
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
    ldr w5, [x19, SD_STAGE]
    orr w4, w4, w5, lsl 8
    str w4,  [sp, 88 + shir.ShaderIr.num_bufs]

    add x0, sp, 88
    mov x1, x24
    mov x2, x23
    add x3, sp, 128
    ldr x4, [sp, 392]
    bl gpu_spv.lower_with_prov
    cbz x0, .lt_bad

    ldr x25, [sp, 128 + shir.ShaderArtifact.code_bytes]
    ldr w26, [sp, 128 + shir.ShaderArtifact.instr_units]
    str x25, [x21, SMETA_SIZE]
    str x26, [x21, SMETA_INSTRLEN]
    mov x0, x24
    mov x1, x25
    mov x2, GPU_TGT_SPIRV10
    b .lt_ret

    // Targets 4 & 5: amd_rdna2 (GFX10.3 / gfx1030) & amd_rdna3 (GFX11 / gfx1100) Wave32
.lt_rdna2:
    mov w27, 0                  // 0 = rdna2, 1 = rdna3
    mov x0, x20
    adr x1, sh_s_tgt_r2
    bl sys.strcaseeq
    cbnz x0, .lt_rdna_go
    mov x0, x20
    adr x1, sh_s_tgt_r3
    bl sys.strcaseeq
    cbz x0, .lt_bad
    mov w27, 1
.lt_rdna_go:

    // Allocate generous u32 buffer: (op_len * 16 + 128) dwords
    ldr x22, [x19, SD_OP_LEN]
    lsl x23, x22, 4
    add x23, x23, 128           // cap_dwords
    lsl x0, x23, 2
    bl sys.alloc
    mov x24, x0                 // out_buf (u32*)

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
    ldr w5, [x19, SD_STAGE]
    orr w4, w4, w5, lsl 8
    str w4,  [sp, 88 + shir.ShaderIr.num_bufs]

    add x0, sp, 88
    mov x1, x24
    mov x2, x23
    add x3, sp, 128
    mov w4, gpu_rdna.RDNA_GEN_2
    mov w5, gpu_rdna.RDNA_GEN_3
    cmp w27, 0
    csel w4, w5, w4, ne
    ldr x5, [sp, 392]
    bl gpu_rdna.lower_with_prov
    cbz x0, .lt_bad

    ldr x25, [sp, 128 + shir.ShaderArtifact.code_bytes]
    ldr w26, [sp, 128 + shir.ShaderArtifact.instr_units]
    str x25, [x21, SMETA_SIZE]
    str x26, [x21, SMETA_INSTRLEN]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.full_regs]
    str x4,  [x21, SMETA_FULLREGS]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.const_vec4s]
    str x4,  [x21, SMETA_CONSTVEC4S]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.buf_cbase]
    str x4,  [x21, SMETA_BUF_CBASE]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.user_cbase]
    str x4,  [x21, SMETA_USER_CBASE]
    ldr w4,  [sp, 128 + shir.ShaderArtifact.flags]
    str x4,  [x21, SMETA_BSTACK]
    mov x0, x24
    mov x1, x25
    mov x2, GPU_TGT_RDNA2
    mov x3, GPU_TGT_RDNA3
    cmp w27, 0
    csel x2, x3, x2, ne
    b .lt_ret

.lt_bad:
    mov x0, 0
    mov x1, 0
    mov x2, 0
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
    ldr x9, [x0, sapphire.RG_ATTRS]
    mov x10, sapphire.REG_ATTR_NOBITS | sapphire.REG_ATTR_ADDRESS
    tst x9, x10
    b.ne .ea_err_nobits
.ea_reg_ok:

    // Parse target name (or `gpu.target` when --gpu is active)
    ldr x1, [x23]
    cmp x1, x22
    b.ge .ea_err_syn
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ea_err_syn
    ldr x24, [x0, sapphire.TK_TEXT]   // target_name
    ldr x1, [x23]
    add x1, x1, 1
    str x1, [x23]

    // Check `gpu.target`
    mov x0, x24
    adr x1, sh_s_gpu_ns
    bl sys.streq
    cbz x0, .ea_chk_meta
    ldr x1, [x23]
    add x2, x1, 1
    cmp x2, x22
    b.ge .ea_chk_meta
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .ea_chk_meta
    mov x0, x21
    ldr x1, [x23]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ea_err_syn
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, sh_s_target
    bl sys.strcaseeq
    cbz x0, .ea_err_syn
    ldr x1, [x23]
    add x1, x1, 2
    str x1, [x23]
    ldr x24, [x28, sapphire.ST_GPU_NAME]
    cbz x24, .ea_err_tgt

.ea_chk_meta:
    // Optional `, meta=<prefix>`
    ldr x1, [x23]
    cmp x1, x22
    b.ge .ea_eol
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .ea_eol
    ldr x1, [x23]
    add x1, x1, 1
    str x1, [x23]
    add x2, x1, 2
    cmp x2, x22
    b.ge .ea_err_syn
    mov x0, x21
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ea_err_syn
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, sh_s_meta
    bl sys.strcaseeq
    cbz x0, .ea_err_syn
    mov x0, x21
    ldr x1, [x23]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .ea_err_syn
    mov x0, x21
    ldr x1, [x23]
    add x1, x1, 2
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .ea_err_syn
    ldr x25, [x0, sapphire.TK_TEXT]   // meta_pfx
    ldr x1, [x23]
    add x1, x1, 3
    str x1, [x23]
    mov x0, x25
    bl core.is_reserved
    cbnz x0, .ea_err_meta
    ldr x0, [sp, 88]
    mov x1, x25
    bl core.find_mod_in_scope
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
    mov x19, x0                 // x19 = ShaderDecl* (target_mod no longer needed)

    // Allocate ShaderProvSink only when --defogger is active (zero overhead otherwise)
    str xzr, [sp, 216]          // prov_sink = 0
    ldr x4, [x28, sapphire.ST_DEFOGGER_PATH]
    cbz x4, .ea_do_lower
    mov x0, shir.ShaderProvSink.SIZE
    bl sys.alloc
    mov x20, x0                 // prov_sink*
    str x20, [sp, 216]
    ldr x5, [x19, SD_OP_LEN]
    lsl x5, x5, 5               // op_len * 32
    add x5, x5, 512             // rec_cap
    str x5, [x20, shir.ShaderProvSink.rec_cap]
    str xzr, [x20, shir.ShaderProvSink.rec_cnt]
    lsl x0, x5, 4               // * 16 bytes
    bl sys.alloc
    str x0, [x20, shir.ShaderProvSink.recs]
    mov x5, 256                 // reg_cap
    str x5, [x20, shir.ShaderProvSink.reg_cap]
    str xzr, [x20, shir.ShaderProvSink.reg_cnt]
    lsl x0, x5, 4
    bl sys.alloc
    str x0, [x20, shir.ShaderProvSink.regs]

.ea_do_lower:
    mov x0, x19                 // ShaderDecl*
    mov x1, x24                 // target_name
    add x2, sp, 120             // ShaderMeta*
    ldr x3, [sp, 216]           // ShaderProvSink* or 0
    bl lower_target
    cbz x0, .ea_err_tgt
    mov x25, x0                 // bytes_ptr
    mov x26, x1                 // bytes_len
    mov x24, x2                 // gpu_target_id

    // Emit single STMT_DATA with single DI_KIND=1 raw byte buffer
    bl core.mark_org_blocked
    mov x0, sapphire.DI_SIZE
    bl sys.alloc
    mov x27, x0
    mov x1, 1
    str x1, [x27, sapphire.DI_KIND]
    ldr x1, [sp, 232]
    str x1, [x27, sapphire.DI_LINE]
    str x25, [x27, sapphire.DI_PTR]
    str x26, [x27, sapphire.DI_LEN]

    mov x0, sapphire.STMT_DATA
    ldr x1, [sp, 224]           // file
    ldr x2, [sp, 232]           // line
    ldr x3, [sp, 88]            // mid
    ldr x4, [sp, 96]            // scope
    ldr x5, [sp, 104]           // bits
    bl core.add_stmt
    mov x1, 1
    str x1,  [x0, sapphire.SN_ARG1]   // data_width = 1
    str x27, [x0, sapphire.SN_ARG2]   // data_items = DataItem*
    str x1,  [x0, sapphire.SN_ARG3]   // data_count = 1

    // Record shader provenance for Defogger when --defogger is active
    ldr x4, [sp, 216]
    cbz x4, .ea_no_prov
    add x3, sp, 120             // ShaderMeta*
    ldr x5, [sp, 224]           // emit_file
    ldr x6, [sp, 232]           // emit_line
    ldr x7, [x28, sapphire.ST_CUR_EXP]
    sub sp, sp, debug_info.SEA_SIZE
    str x27, [sp, debug_info.SEA_DATA_ITEM]
    str x19, [sp, debug_info.SEA_DECL]
    str x24, [sp, debug_info.SEA_TARGET]
    str x3,  [sp, debug_info.SEA_META]
    str x4,  [sp, debug_info.SEA_PROV]
    str x5,  [sp, debug_info.SEA_EMIT_FILE]
    str x6,  [sp, debug_info.SEA_EMIT_LINE]
    str x7,  [sp, debug_info.SEA_EMIT_EXP]
    mov x0, sp
    bl debug_info.record_shader_emit
    add sp, sp, debug_info.SEA_SIZE
.ea_no_prov:

    // Determine metadata prefix: explicit meta= or immediately preceding non-local label
    ldr x25, [sp, 112]
    cbnz x25, .ea_def_meta
    ldr x0, [sp, 240]           // prev_lbl_sid
    cmp x0, 0
    b.lt .ea_ret
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_LABEL
    b.ne .ea_ret
    ldr x25, [x0, sapphire.SM_NAME]
    ldr x0, [sp, 88]
    mov x1, x25
    bl core.find_mod_in_scope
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
    ldr x6, [sp, 224]           // file
    ldr x7, [sp, 232]           // line
    sub sp, sp, 64
    str x0,  [sp, core_decl.ACIA_MOD]
    str x1,  [sp, core_decl.ACIA_SCOPE]
    str x3,  [sp, core_decl.ACIA_NAME]
    str x4,  [sp, core_decl.ACIA_LO]
    str xzr, [sp, core_decl.ACIA_HI]
    str x6,  [sp, core_decl.ACIA_FILE]
    str x7,  [sp, core_decl.ACIA_LINE]
    mov x0, sp
    bl core_decl.add_const_int
    add sp, sp, 64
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
sh_s_vertex:     byte "vertex", 0
sh_s_fragment:   byte "fragment", 0
sh_s_local:      byte "local", 0
sh_s_end:        byte "end", 0
sh_s_end_shader: byte "end_shader", 0
sh_s_buffer:     byte "buffer", 0
sh_s_uniform:    byte "uniform", 0
sh_s_texture:    byte "texture", 0
sh_s_sample2d:   byte "sample2d", 0
sh_s_let:        byte "let", 0
sh_s_load32:     byte "load32", 0
sh_s_store32:    byte "store32", 0
sh_s_shared:     byte "shared", 0
sh_s_ld_sh32:    byte "load_shared32", 0
sh_s_st_sh32:    byte "store_shared32", 0
sh_s_barrier:    byte "barrier", 0
sh_s_atom_add:   byte "atomic_add32", 0
sh_s_bary:       byte "bary", 0
sh_s_bary_last:  byte "bary_last", 0
sh_s_local_id:   byte "local_id", 0
sh_s_wg_id:      byte "wg_id", 0
sh_s_global_id:  byte "global_id", 0
sh_s_in_pos:     byte "in_pos", 0
sh_s_in_col:     byte "in_col", 0
sh_s_in_uv:      byte "in_uv", 0
sh_s_instance_id: byte "instance_id", 0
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
sh_s_fnma:       byte "fnma", 0
sh_s_fneg:       byte "fneg", 0
sh_s_fabs:       byte "fabs", 0
sh_s_frcp:       byte "frcp", 0
sh_s_frsq:       byte "frsq", 0
sh_s_fsqrt:      byte "fsqrt", 0
sh_s_ffloor:     byte "ffloor", 0
sh_s_fsin:       byte "fsin", 0
sh_s_fsin_t:     byte "fsin_turn", 0
sh_s_fcos_t:     byte "fcos_turn", 0
sh_s_fcos:       byte "fcos", 0
sh_s_fexp2:      byte "fexp2", 0
sh_s_flog2:      byte "flog2", 0
sh_s_ffract:     byte "ffract", 0
sh_s_sel:        byte "sel", 0
sh_s_f16_lo:     byte "f16_lo", 0
sh_s_f16_hi:     byte "f16_hi", 0
sh_s_pack_f16:   byte "pack_f16", 0
sh_s_ddx:        byte "ddx", 0
sh_s_ddy:        byte "ddy", 0
sh_s_cmp:        byte "cmp", 0
sh_s_u2f:        byte "u32_to_f32", 0
sh_s_f2u:        byte "f32_to_u32", 0
sh_s_s2f:        byte "s32_to_f32", 0
sh_s_f2s:        byte "f32_to_s32", 0
sh_s_tgt_ir:     byte "shader_ir", 0
sh_s_tgt_a7:     byte "adreno_a7xx", 0
sh_s_tgt_spv:    byte "spirv10", 0
sh_s_tgt_r2:     byte "amd_rdna2", 0
sh_s_tgt_r3:     byte "amd_rdna3", 0
sh_s_gpu_ns:     byte "gpu", 0
sh_s_target:     byte "target", 0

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
sh_m_ea_tgt:     byte "unknown shader emit target (supported: adreno_a7xx, amd_rdna2, amd_rdna3, spirv10, shader_ir)", 0

align 8
sh_res_tbl:
    qword sh_s_local_id, sh_s_wg_id, sh_s_global_id, sh_s_in_pos, sh_s_in_col, sh_s_in_uv, sh_s_instance_id
    qword sh_s_buffer, sh_s_uniform, sh_s_texture, sh_s_sample2d, sh_s_let
    qword sh_s_load32, sh_s_store32, sh_s_end_shader, sh_s_end
    qword sh_s_shared, sh_s_ld_sh32, sh_s_st_sh32, sh_s_barrier, sh_s_atom_add
    qword sh_s_bary, sh_s_bary_last
    qword sh_s_shader, sh_s_compute, sh_s_vertex, sh_s_fragment, sh_s_local, sh_s_as, sh_s_meta
    qword sh_s_if, sh_s_then, sh_s_else, sh_s_elseif, sh_s_while, sh_s_do
    qword sh_s_repeat, sh_s_until, sh_s_match, sh_s_when
    qword sh_s_u32, sh_s_f32, sh_s_s32
    qword sh_s_fadd, sh_s_fsub, sh_s_fmul, sh_s_fmin, sh_s_fmax, sh_s_fma
    qword sh_s_fneg, sh_s_fabs, sh_s_frcp, sh_s_frsq, sh_s_fsqrt, sh_s_ffloor
    qword sh_s_fsin, sh_s_fcos, sh_s_fexp2, sh_s_flog2, sh_s_ffract, sh_s_sel
    qword sh_s_f16_lo, sh_s_f16_hi, sh_s_pack_f16, sh_s_ddx, sh_s_ddy
    qword sh_s_u2f, sh_s_f2u, sh_s_s2f, sh_s_f2s, 0

align 8
sh_builtin_tbl:
    qword sh_s_fadd,   SH_OP_FADD,       2
    qword sh_s_fsub,   SH_OP_FSUB,       2
    qword sh_s_fmul,   SH_OP_FMUL,       2
    qword sh_s_fmin,   SH_OP_FMIN,       2
    qword sh_s_fmax,   SH_OP_FMAX,       2
    qword sh_s_fma,    SH_OP_FMA,        3
    qword sh_s_fnma,   SH_OP_FNMA,       3
    qword sh_s_sel,    SH_OP_SELECT,     3
    qword sh_s_fneg,   SH_OP_FNEG,       1
    qword sh_s_fabs,   SH_OP_FABS,       1
    qword sh_s_frcp,   SH_OP_FRCP,       1
    qword sh_s_frsq,   SH_OP_FRSQ,       1
    qword sh_s_fsqrt,  SH_OP_FSQRT,      1
    qword sh_s_ffloor, SH_OP_FFLOOR,     1
    qword sh_s_fsin,   SH_OP_FSIN,       1
    qword sh_s_fcos,   SH_OP_FCOS,       1
    qword sh_s_fsin_t, SH_OP_FSIN_TURN,  1
    qword sh_s_fcos_t, SH_OP_FCOS_TURN,  1
    qword sh_s_fexp2,  SH_OP_FEXP2,      1
    qword sh_s_flog2,  SH_OP_FLOG2,      1
    qword sh_s_ffract, SH_OP_FFRACT,     1
    qword sh_s_f16_lo, SH_OP_F16_LO_TO_F32, 1
    qword sh_s_f16_hi, SH_OP_F16_HI_TO_F32, 1
    qword sh_s_pack_f16, SH_OP_PACK_F16, 2
    qword sh_s_ddx,    SH_OP_DDX,        1
    qword sh_s_ddy,    SH_OP_DDY,        1
    qword sh_s_u2f,    SH_OP_U32_TO_F32, 1
    qword sh_s_f2u,    SH_OP_F32_TO_U32, 1
    qword sh_s_s2f,    SH_OP_S32_TO_F32, 1
    qword sh_s_f2s,    SH_OP_F32_TO_S32, 1
    qword 0, 0, 0

sh_meta_fields:
    qword sh_mf_size, sh_mf_ilen, sh_mf_fregs, sh_mf_cv4, sh_mf_bcb, sh_mf_ucb
    qword sh_mf_opc, sh_mf_nbuf, sh_mf_lx, sh_mf_ly, sh_mf_lz, sh_mf_bstack
