// Kyogre Advisor Backend (written in AArch64 assembly)
// Implements:
//   - Machine-checkable routine contracts (AArch64 & x86-64: GP, FP/SIMD, flags, stack_max, stack_net, noreturn)
//   - Explicit CPU feature tier verification (direct + transitive cross-region)
//   - Core proven optimization rules (zero-branch, branch-to-next, redundant-move,
//     zero-idiom, smaller-immediate, test-immediate-zero, multiply-add, address-arithmetic)
//   - Comment suppression (`// advise:ignore <rule>`) and CLI `--hide <rule>` / `--contracts` / `--explain`

// ---- Flag Bitmasks ----
XF_CF  = 1
XF_PF  = 2
XF_AF  = 4
XF_ZF  = 8
XF_SF  = 16
XF_OF  = 32
XF_ALL = 63

AF_N   = 1
AF_Z   = 2
AF_C   = 4
AF_V   = 8
AF_ALL = 15

XREG_ALL = 0xFFFF
AREG_ALL = 0xFFFFFFFF

// ---- Per-Statement CFG Record (80 bytes) ----
CF_SUCC0     = 0
CF_SUCC1     = 8
CF_INBR      = 16
CF_RFLAGS    = 24
CF_KFLAGS    = 32
CF_RREGS     = 40
CF_WREGS     = 48
CF_META      = 56   // bit0=escapes, bit1=uncond_br, bit2=cond_br, bit3=call, bit4=ret
CF_BRTGT     = 64   // branch target Expr*
CF_LIVE_F    = 72   // lo32=live_in_f, hi32=live_out_f
CF_LIVE_R    = 80   // lo32=reg_live_in, hi32=reg_live_out
CF_SIZE      = 88

CFM_ESCAPES  = 1
CFM_UNCOND   = 2
CFM_COND     = 4
CFM_CALL     = 8
CFM_RET      = 16

// ---- ContractState Layout (560 bytes) ----
CS_VISITED = 0
CS_SDEPTH  = 8
CS_MREGS   = 16
CS_MVECS   = 24
CS_MFLAGS  = 32
CS_NSLOTS  = 40
CS_SLOTS   = 48     // 32 slots * 16B (off, reg_num)
CS_VAL_GP  = 560
CS_PRES_GP = 568
CS_UNSP_GP = 576
CS_VAL_VEC = 584
CS_PRES_VEC = 592
CS_UNSP_VEC = 600
CS_SIZE    = 608

// ---- AdviseFinding Layout (64 bytes) ----
FD_RULE = 0
FD_FILE = 8
FD_LINE = 16
FD_MSG  = 24
FD_ACT  = 32
FD_CAN  = 40
FD_EVS  = 48
FD_CS   = 56
FD_SIZE = 64

// ---- AdviseCtx Layout (80 bytes, passed in x27 or stored on stack) ----
AC_ORIG_BIN   = 0
AC_SYM2STMT   = 8
AC_CFG        = 16
AC_CFG_CONV   = 24
AC_FINDINGS   = 32
AC_FIND_LEN   = 40
AC_CT_HDR     = 48  // 1 if "# Kyogre Contract Verification\n" already emitted
AC_SIZE       = 56

// ============================================================================
// Arena String Builder Helpers (build null-terminated strings directly in arena)
// ============================================================================

align 4
// sb_begin() -> x0 = start_ptr
sb_begin:
    ldr x0, [x28, kyogre.ST_ARENA_CUR]
    ret

// sb_ch(w0=byte)
sb_ch:
    ldr x1, [x28, kyogre.ST_ARENA_CUR]
    ldr x2, [x28, kyogre.ST_ARENA_END]
    cmp x1, x2
    b.ge .sbc_ret
    strb w0, [x1], 1
    str x1, [x28, kyogre.ST_ARENA_CUR]
.sbc_ret:
    ret

// sb_cstr(x0=str)
sb_cstr:
    cbz x0, .sbs_ret
    ldr x1, [x28, kyogre.ST_ARENA_CUR]
    ldr x2, [x28, kyogre.ST_ARENA_END]
.sbs_lp:
    ldrb w3, [x0], 1
    cbz w3, .sbs_done
    cmp x1, x2
    b.ge .sbs_done
    strb w3, [x1], 1
    b .sbs_lp
.sbs_done:
    str x1, [x28, kyogre.ST_ARENA_CUR]
.sbs_ret:
    ret

// sb_u64(x0=val)
sb_u64:
    stp x29, x30, [sp, -48]!
    add x2, sp, 44
    mov x3, 0
    mov x4, 10
    cbnz x0, .sbu_lp
    mov w0, '0'
    bl sb_ch
    ldp x29, x30, [sp], 48
    ret
.sbu_lp:
    cbz x0, .sbu_emit
    udiv x5, x0, x4
    msub x6, x5, x4, x0
    add w6, w6, '0'
    sub x2, x2, 1
    strb w6, [x2]
    add x3, x3, 1
    mov x0, x5
    b .sbu_lp
.sbu_emit:
    cbz x3, .sbu_ret
    ldrb w0, [x2], 1
    stp x2, x3, [sp, 16]
    bl sb_ch
    ldp x2, x3, [sp, 16]
    sub x3, x3, 1
    b .sbu_emit
.sbu_ret:
    ldp x29, x30, [sp], 48
    ret

// sb_i64(x0=signed val)
sb_i64:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    tbz x19, 63, .sbi_pos
    mov w0, '-'
    bl sb_ch
    neg x19, x19
.sbi_pos:
    mov x0, x19
    bl sb_u64
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// sb_end(x0=start_ptr) -> x0=start_ptr (terminates with 0 and 8-aligns arena_cur)
sb_end:
    ldr x1, [x28, kyogre.ST_ARENA_CUR]
    ldr x2, [x28, kyogre.ST_ARENA_END]
    cmp x1, x2
    b.ge .sbe_al
    strb wzr, [x1], 1
.sbe_al:
    add x1, x1, 7
    and x1, x1, -8
    str x1, [x28, kyogre.ST_ARENA_CUR]
    ret

// ============================================================================
// String & Prefix Utilities
// ============================================================================

align 4
// str_has_prefix(x0=str, x1=prefix) -> x0=1/0
str_has_prefix:
.shp_lp:
    ldrb w2, [x1], 1
    cbz w2, .shp_yes
    ldrb w3, [x0], 1
    cmp w2, w3
    b.ne .shp_no
    b .shp_lp
.shp_yes:
    mov x0, 1
    ret
.shp_no:
    mov x0, 0
    ret

// ============================================================================
// Hiding & Comment Suppression
// ============================================================================

align 4
// is_rule_hidden(x0=rule_id) -> x0=1/0
is_rule_hidden:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    ldr x20, [x28, kyogre.ST_ADV_HIDES]
    ldr x21, [x28, kyogre.ST_ADV_HIDE_LEN]
    cbz x20, .irh_no
    mov x22, 0
.irh_lp:
    cmp x22, x21
    b.ge .irh_no
    ldr x0, [x20, x22, lsl 3]
    mov x1, x19
    bl sys.streq
    cbnz x0, .irh_yes
    add x22, x22, 1
    b .irh_lp
.irh_yes:
    mov x0, 1
    b .irh_ret
.irh_no:
    mov x0, 0
.irh_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// comment_ignores_rule(x0=comment_text, x1=rule_id) -> x0=1/0
comment_ignores_rule:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // p
    mov x20, x1                 // rule_id
    cbz x19, .cir_no
    cbz x20, .cir_no
    // Skip leading ws
.cir_ws0:
    ldrb w2, [x19]
    cmp w2, ' '
    b.eq .cir_ws0n
    cmp w2, 9
    b.eq .cir_ws0n
    cmp w2, 13
    b.ne .cir_pfx
.cir_ws0n:
    add x19, x19, 1
    b .cir_ws0
.cir_pfx:
    mov x0, x19
    adr x1, d_s_adv_ign
    bl str_has_prefix
    cbz x0, .cir_no
    add x19, x19, 13
    ldrb w2, [x19]
    cmp w2, ' '
    b.eq .cir_toks
    cmp w2, 9
    b.ne .cir_no
.cir_toks:
    mov x0, x20
    bl sys.strlen
    mov x21, x0                 // rlen
.cir_tlp:
    ldrb w2, [x19]
    cbz w2, .cir_no
    cmp w2, ' '
    b.eq .cir_sk
    cmp w2, 9
    b.eq .cir_sk
    cmp w2, ','
    b.eq .cir_sk
    cmp w2, 13
    b.eq .cir_sk
    cmp w2, 10
    b.eq .cir_no
    mov x22, x19                // tok start
.cir_tw:
    ldrb w2, [x19]
    cbz w2, .cir_tchk
    cmp w2, ' '
    b.eq .cir_tchk
    cmp w2, 9
    b.eq .cir_tchk
    cmp w2, ','
    b.eq .cir_tchk
    cmp w2, 13
    b.eq .cir_tchk
    cmp w2, 10
    b.eq .cir_tchk
    add x19, x19, 1
    b .cir_tw
.cir_tchk:
    sub x3, x19, x22
    cmp x3, x21
    b.ne .cir_tlp
    mov x4, 0
.cir_cmp:
    cmp x4, x21
    b.ge .cir_yes
    ldrb w5, [x22, x4]
    ldrb w6, [x20, x4]
    cmp w5, w6
    b.ne .cir_tlp
    add x4, x4, 1
    b .cir_cmp
.cir_sk:
    add x19, x19, 1
    b .cir_tlp
.cir_yes:
    mov x0, 1
    b .cir_ret
.cir_no:
    mov x0, 0
.cir_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
d_s_adv_ign: byte "advise:ignore", 0

align 4
// is_suppressed_at(x0=file, x1=line, x2=rule_id) -> x0=1/0
is_suppressed_at:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // file
    mov x20, x1                 // line
    mov x21, x2                 // rule_id
    cbz x19, .isa_no
    ldr x22, [x28, kyogre.ST_ADV_IGNORES]
    ldr x23, [x28, kyogre.ST_ADV_IGNORE_LEN]
    cbz x22, .isa_no
    mov x24, 0
.isa_lp:
    cmp x24, x23
    b.ge .isa_no
    mov x3, kyogre.AI_IGN_SIZE
    madd x4, x24, x3, x22
    ldr x5, [x4, kyogre.AI_IGN_LINE]
    cmp x5, x20
    b.ne .isa_nx
    ldr x0, [x4, kyogre.AI_IGN_FILE]
    mov x1, x19
    str x4, [sp, -16]!
    bl sys.streq
    ldr x4, [sp], 16
    cbz x0, .isa_nx
    ldr x0, [x4, kyogre.AI_IGN_TEXT]
    mov x1, x21
    bl comment_ignores_rule
    cbnz x0, .isa_yes
.isa_nx:
    add x24, x24, 1
    b .isa_lp
.isa_yes:
    mov x0, 1
    b .isa_ret
.isa_no:
    mov x0, 0
.isa_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ============================================================================
// Register Naming & Formatting Helpers
// ============================================================================

align 4
// x64_reg64_name(x0=rnum) -> x0=cstr
x64_reg64_name:
    cmp x0, 16
    b.hs xr_unk
    adr x1, x64_r64_tbl
    ldr x0, [x1, x0, lsl 3]
    ret
xr_unk:
    adr x0, s_qmark
    ret

// x64_reg32_name(x0=rnum) -> x0=cstr
x64_reg32_name:
    cmp x0, 16
    b.hs xr_unk
    adr x1, x64_r32_tbl
    ldr x0, [x1, x0, lsl 3]
    ret

// x64_reg16_name(x0=rnum) -> x0=cstr
x64_reg16_name:
    cmp x0, 16
    b.hs xr_unk
    adr x1, x64_r16_tbl
    ldr x0, [x1, x0, lsl 3]
    ret

// x64_reg8_name(x0=rnum) -> x0=cstr
x64_reg8_name:
    cmp x0, 16
    b.hs xr_unk
    adr x1, x64_r8_tbl
    ldr x0, [x1, x0, lsl 3]
    ret

// x64_reg_name(x0=cls, x1=num) -> x0=cstr
x64_reg_name:
    cmp x0, x86_enc.XR_GP64
    b.ne .xrn_32
    mov x0, x1
    b x64_reg64_name
.xrn_32:
    cmp x0, x86_enc.XR_GP32
    b.ne .xrn_16
    mov x0, x1
    b x64_reg32_name
.xrn_16:
    cmp x0, x86_enc.XR_GP16
    b.ne .xrn_8
    mov x0, x1
    b x64_reg16_name
.xrn_8:
    cmp x0, x86_enc.XR_GP8
    b.ne .xrn_8h
    mov x0, x1
    b x64_reg8_name
.xrn_8h:
    cmp x0, x86_enc.XR_GP8H
    b.ne xr_unk
    sub x1, x1, 4
    cmp x1, 4
    b.hs xr_unk
    adr x2, x64_r8h_tbl
    ldr x0, [x2, x1, lsl 3]
    ret

align 8
x64_r64_tbl:
    qword d_xn_rax, d_xn_rcx, d_xn_rdx, d_xn_rbx, d_xn_rsp, d_xn_rbp, d_xn_rsi, d_xn_rdi
    qword d_xn_r8,  d_xn_r9,  d_xn_r10, d_xn_r11, d_xn_r12, d_xn_r13, d_xn_r14, d_xn_r15
x64_r32_tbl:
    qword d_xn_eax, d_xn_ecx, d_xn_edx, d_xn_ebx, d_xn_esp, d_xn_ebp, d_xn_esi, d_xn_edi
    qword d_xn_r8d, d_xn_r9d, d_xn_r10d,d_xn_r11d,d_xn_r12d,d_xn_r13d,d_xn_r14d,d_xn_r15d
x64_r16_tbl:
    qword d_xn_ax,  d_xn_cx,  d_xn_dx,  d_xn_bx,  d_xn_sp,  d_xn_bp,  d_xn_si,  d_xn_di
    qword d_xn_r8w, d_xn_r9w, d_xn_r10w,d_xn_r11w,d_xn_r12w,d_xn_r13w,d_xn_r14w,d_xn_r15w
x64_r8_tbl:
    qword d_xn_al,  d_xn_cl,  d_xn_dl,  d_xn_bl,  d_xn_spl, d_xn_bpl, d_xn_sil, d_xn_dil
    qword d_xn_r8b, d_xn_r9b, d_xn_r10b,d_xn_r11b,d_xn_r12b,d_xn_r13b,d_xn_r14b,d_xn_r15b
x64_r8h_tbl:
    qword d_xn_ah,  d_xn_ch,  d_xn_dh,  d_xn_bh

d_xn_rax: byte "rax",0
d_xn_rcx: byte "rcx",0
d_xn_rdx: byte "rdx",0
d_xn_rbx: byte "rbx",0
d_xn_rsp: byte "rsp",0
d_xn_rbp: byte "rbp",0
d_xn_rsi: byte "rsi",0
d_xn_rdi: byte "rdi",0
d_xn_r8:  byte "r8",0
d_xn_r9:  byte "r9",0
d_xn_r10: byte "r10",0
d_xn_r11: byte "r11",0
d_xn_r12: byte "r12",0
d_xn_r13: byte "r13",0
d_xn_r14: byte "r14",0
d_xn_r15: byte "r15",0
d_xn_eax: byte "eax",0
d_xn_ecx: byte "ecx",0
d_xn_edx: byte "edx",0
d_xn_ebx: byte "ebx",0
d_xn_esp: byte "esp",0
d_xn_ebp: byte "ebp",0
d_xn_esi: byte "esi",0
d_xn_edi: byte "edi",0
d_xn_r8d: byte "r8d",0
d_xn_r9d: byte "r9d",0
d_xn_r10d: byte "r10d",0
d_xn_r11d: byte "r11d",0
d_xn_r12d: byte "r12d",0
d_xn_r13d: byte "r13d",0
d_xn_r14d: byte "r14d",0
d_xn_r15d: byte "r15d",0
d_xn_ax:  byte "ax",0
d_xn_cx:  byte "cx",0
d_xn_dx:  byte "dx",0
d_xn_bx:  byte "bx",0
d_xn_sp:  byte "sp",0
d_xn_bp:  byte "bp",0
d_xn_si:  byte "si",0
d_xn_di:  byte "di",0
d_xn_r8w: byte "r8w",0
d_xn_r9w: byte "r9w",0
d_xn_r10w: byte "r10w",0
d_xn_r11w: byte "r11w",0
d_xn_r12w: byte "r12w",0
d_xn_r13w: byte "r13w",0
d_xn_r14w: byte "r14w",0
d_xn_r15w: byte "r15w",0
d_xn_al:  byte "al",0
d_xn_cl:  byte "cl",0
d_xn_dl:  byte "dl",0
d_xn_bl:  byte "bl",0
d_xn_spl: byte "spl",0
d_xn_bpl: byte "bpl",0
d_xn_sil: byte "sil",0
d_xn_dil: byte "dil",0
d_xn_r8b: byte "r8b",0
d_xn_r9b: byte "r9b",0
d_xn_r10b: byte "r10b",0
d_xn_r11b: byte "r11b",0
d_xn_r12b: byte "r12b",0
d_xn_r13b: byte "r13b",0
d_xn_r14b: byte "r14b",0
d_xn_r15b: byte "r15b",0
d_xn_ah:  byte "ah",0
d_xn_ch:  byte "ch",0
d_xn_dh:  byte "dh",0
d_xn_bh:  byte "bh",0
s_qmark: byte "?", 0

align 4
// sb_a64_reg(x0=cls, x1=num) — appends AArch64 register name to arena sb
sb_a64_reg:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    cmp x19, a64_enc.RCLS_SP
    b.ne .sar_wsp
    adr x0, d_s_sp
    bl sb_cstr
    b .sar_ret
.sar_wsp:
    cmp x19, a64_enc.RCLS_WSP
    b.ne .sar_x
    adr x0, d_s_wsp
    bl sb_cstr
    b .sar_ret
.sar_x:
    cmp x19, a64_enc.RCLS_X
    b.ne .sar_w
    cmp x20, 31
    b.ne .sar_xn
    adr x0, d_s_xzr
    bl sb_cstr
    b .sar_ret
.sar_xn:
    mov w0, 'x'
    bl sb_ch
    mov x0, x20
    bl sb_u64
    b .sar_ret
.sar_w:
    cmp x19, a64_enc.RCLS_W
    b.ne .sar_unk
    cmp x20, 31
    b.ne .sar_wn
    adr x0, d_s_wzr
    bl sb_cstr
    b .sar_ret
.sar_wn:
    mov w0, 'w'
    bl sb_ch
    mov x0, x20
    bl sb_u64
    b .sar_ret
.sar_unk:
    mov w0, '?'
    bl sb_ch
.sar_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
d_s_sp:  byte "sp", 0
d_s_wsp: byte "wsp", 0
d_s_xzr: byte "xzr", 0
d_s_wzr: byte "wzr", 0

align 4
// sb_reg_mask(x0=gp_mask, x1=vec_mask, x2=flags_bool) — appends comma-separated register list or "none"
sb_reg_mask:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // gp_mask
    mov x20, x1                 // vec_mask
    mov x21, x2                 // flags
    mov x22, 1                  // first = 1
    ldr x23, [x28, kyogre.ST_ARCH]
    mov x24, 0                  // r = 0
    cmp x23, kyogre.ARCH_AARCH64
    mov x5, 31
    mov x6, 16
    csel x5, x5, x6, eq         // max_r
    str x5, [sp, -16]!
.srm_gp:
    ldr x5, [sp]
    cmp x24, x5
    b.ge .srm_gp_done
    mov x6, 1
    lsl x6, x6, x24
    tst x19, x6
    b.eq .srm_gp_nx
    cbnz x22, .srm_gp_nc
    adr x0, s_cma
    bl sb_cstr
.srm_gp_nc:
    mov x22, 0
    cmp x23, kyogre.ARCH_AARCH64
    b.ne .srm_gp_x
    mov w0, 'x'
    bl sb_ch
    mov x0, x24
    bl sb_u64
    b .srm_gp_nx
.srm_gp_x:
    mov x0, x24
    bl x64_reg64_name
    bl sb_cstr
.srm_gp_nx:
    add x24, x24, 1
    b .srm_gp
.srm_gp_done:
    add sp, sp, 16
    // Vector regs
    mov x24, 0
    cmp x23, kyogre.ARCH_AARCH64
    mov x5, 32
    mov x6, 16
    csel x5, x5, x6, eq
    str x5, [sp, -16]!
.srm_vec:
    ldr x5, [sp]
    cmp x24, x5
    b.ge .srm_vec_done
    mov x6, 1
    lsl x6, x6, x24
    tst x20, x6
    b.eq .srm_vec_nx
    cbnz x22, .srm_vec_nc
    adr x0, s_cma
    bl sb_cstr
.srm_vec_nc:
    mov x22, 0
    cmp x23, kyogre.ARCH_AARCH64
    b.ne .srm_vec_x
    mov w0, 'v'
    bl sb_ch
    mov x0, x24
    bl sb_u64
    b .srm_vec_nx
.srm_vec_x:
    adr x0, d_s_xmm
    bl sb_cstr
    mov x0, x24
    bl sb_u64
.srm_vec_nx:
    add x24, x24, 1
    b .srm_vec
.srm_vec_done:
    add sp, sp, 16
    cbz x21, .srm_chk_empty
    cbnz x22, .srm_fl_nc
    adr x0, s_cma
    bl sb_cstr
.srm_fl_nc:
    mov x22, 0
    adr x0, d_s_flags
    bl sb_cstr
.srm_chk_empty:
    cbz x22, .srm_ret
    adr x0, d_s_none
    bl sb_cstr
.srm_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
s_cma:   byte ", ", 0
d_s_xmm:   byte "xmm", 0
d_s_flags: byte "flags", 0
d_s_none:  byte "none", 0

align 4
// sb_target_expr(x0=Expr*) — appends human-readable branch target name
sb_target_expr:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    cbz x19, .ste_def
    ldr x1, [x19, kyogre.EX_KIND]
    cmp x1, kyogre.EXPR_SYM
    b.eq .ste_sym
    cmp x1, kyogre.EXPR_LOCAL
    b.eq .ste_sym
    cmp x1, kyogre.EXPR_QUAL
    b.eq .ste_qual
    cmp x1, kyogre.EXPR_PRIV_SYM
    b.eq .ste_priv
.ste_def:
    adr x0, d_s_tgt
    bl sb_cstr
    b .ste_ret
.ste_sym:
    ldr x0, [x19, kyogre.EX_B]
    bl sb_cstr
    b .ste_ret
.ste_qual:
    ldr x0, [x19, kyogre.EX_A]
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [x19, kyogre.EX_B]
    bl sb_cstr
    b .ste_ret
.ste_priv:
    adr x0, d_s_dotL
    bl sb_cstr
    ldr x0, [x19, kyogre.EX_LO]
    bl sb_u64
.ste_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
d_s_tgt:  byte "<target>", 0
d_s_dotL: byte ".L", 0

// ============================================================================
// Symbol Resolution & Pure Constant Evaluation Helpers
// ============================================================================

align 4
// resolve_expr_to_label_sym(x0=Stmt*, x1=Expr*) -> x0=sym_idx or -1
resolve_expr_to_label_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // st
    mov x20, x1                 // expr
    cbz x20, .rel_none
    ldr x21, [x20, kyogre.EX_KIND]
    cmp x21, kyogre.EXPR_PRIV_SYM
    b.eq .rel_priv
    cmp x21, kyogre.EXPR_SYM
    b.eq .rel_sym
    cmp x21, kyogre.EXPR_LOCAL
    b.eq .rel_loc
    cmp x21, kyogre.EXPR_QUAL
    b.eq .rel_qual
    b .rel_none

.rel_priv:
    ldr x0, [x20, kyogre.EX_LO]
    cmp x0, 0
    b.lt .rel_none
    ldr x1, [x28, kyogre.ST_SYM_LEN]
    cmp x0, x1
    b.ge .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_PRIVATE_LABEL
    b.ne .rel_none
    mov x0, x22
    b .rel_ret

.rel_sym:
    ldr x0, [x19, kyogre.SN_MOD]
    ldr x1, [x20, kyogre.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .rel_none
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cbnz x1, .rel_none          // SYM_LABEL == 0
    mov x0, x22
    b .rel_ret

.rel_loc:
    ldr x0, [x19, kyogre.SN_SCOPE]
    ldr x1, [x20, kyogre.EX_B]
    bl core.find_local_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_LOCAL_LABEL
    b.ne .rel_none
    mov x0, x22
    b .rel_ret

.rel_qual:
    ldr x0, [x20, kyogre.EX_A]
    bl core.find_mod_by_name
    cmp x0, 0
    b.lt .rel_none
    ldr x1, [x20, kyogre.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .rel_none
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cbnz x1, .rel_none          // SYM_LABEL == 0
    mov x0, x22
    b .rel_ret

.rel_none:
    mov x0, -1
.rel_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// eval_pure_i64(x0=Stmt*, x1=Expr*) -> x0=i64_val, x1=ok(1/0)
eval_pure_i64:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // st
    mov x20, x1                 // expr
    cbz x20, .epi_fail
    ldr x2, [x19, kyogre.SN_MOD]
    str x2, [x28, kyogre.ST_CUR_MOD]
    ldr x2, [x19, kyogre.SN_SCOPE]
    str x2, [x28, kyogre.ST_CUR_SCOPE]
    ldr x2, [x19, kyogre.SN_OFFSET]
    ldr x3, [x28, kyogre.ST_ORG]
    add x2, x2, x3
    str x2, [x28, kyogre.ST_CUR_DOLLAR]
    ldr x2, [x19, kyogre.SN_FRAME_ID]
    str x2, [x28, kyogre.ST_EVAL_FRAME]
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    str xzr, [x28, kyogre.ST_HAD_UNRES]
    mov x21, 0
    ldr x22, [x28, kyogre.ST_ERR_COUNT]
    mov x0, x20
    bl expr.eval
    // Restore err_count (advisor queries must not poison global err_count)
    str x22, [x28, kyogre.ST_ERR_COUNT]
    // Check unresolved or address/label_dep
    tst x2, kyogre.EVF_UNRES | kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    b.ne .epi_fail
    ldr x3, [x28, kyogre.ST_HAD_UNRES]
    cbnz x3, .epi_fail
    // Must fit signed 64-bit: hi == (lo >> 63 arithmetic)
    asr x3, x0, 63
    cmp x1, x3
    b.ne .epi_fail
    mov x1, 1
    b .epi_ret
.epi_fail:
    mov x0, 0
    mov x1, 0
.epi_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// eval_pure_u32(x0=Stmt*, x1=Expr*) -> x0=u64_val, x1=ok(1/0) (fits unsigned 32-bit, nonneg)
eval_pure_u32:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    cbz x20, .epu_fail
    ldr x2, [x19, kyogre.SN_MOD]
    str x2, [x28, kyogre.ST_CUR_MOD]
    ldr x2, [x19, kyogre.SN_SCOPE]
    str x2, [x28, kyogre.ST_CUR_SCOPE]
    ldr x2, [x19, kyogre.SN_OFFSET]
    ldr x3, [x28, kyogre.ST_ORG]
    add x2, x2, x3
    str x2, [x28, kyogre.ST_CUR_DOLLAR]
    ldr x2, [x19, kyogre.SN_FRAME_ID]
    str x2, [x28, kyogre.ST_EVAL_FRAME]
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    str xzr, [x28, kyogre.ST_HAD_UNRES]
    ldr x3, [x28, kyogre.ST_ERR_COUNT]
    str x3, [sp, -16]!
    mov x0, x20
    bl expr.eval
    ldr x3, [sp], 16
    str x3, [x28, kyogre.ST_ERR_COUNT]
    tst x2, kyogre.EVF_UNRES | kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    b.ne .epu_fail
    ldr x3, [x28, kyogre.ST_HAD_UNRES]
    cbnz x3, .epu_fail
    cbnz x1, .epu_fail          // must be >= 0 and hi == 0
    lsr x3, x0, 32
    cbnz x3, .epu_fail          // must fit u32
    mov x1, 1
    b .epu_ret
.epu_fail:
    mov x0, 0
    mov x1, 0
.epu_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ============================================================================
// Finding Push Helper
// ============================================================================

align 4
// push_finding(x0=ctx, x1=rule_id, x2=file, x3=line, x4=msg, x5=act, x6=can, x7=evs, [sp]=cs)
push_finding:
    ldr x9, [x0, AC_FIND_LEN]
    cmp x9, 1024
    b.ge .pf_ret
    ldr x10, [x0, AC_FINDINGS]
    mov x11, FD_SIZE
    madd x10, x9, x11, x10
    str x1, [x10, FD_RULE]
    str x2, [x10, FD_FILE]
    str x3, [x10, FD_LINE]
    str x4, [x10, FD_MSG]
    str x5, [x10, FD_ACT]
    str x6, [x10, FD_CAN]
    str x7, [x10, FD_EVS]
    ldr x11, [sp]
    str x11, [x10, FD_CS]
    add x9, x9, 1
    str x9, [x0, AC_FIND_LEN]
.pf_ret:
    ret

// ============================================================================
// x86 & AArch64 Register Bit & Condition Helpers
// ============================================================================

align 4
// x86_reg_bit(x0=cls, x1=num) -> x0=bitmask
x86_reg_bit:
    cmp x0, x86_enc.XR_GP64
    b.eq .xrb_gp
    cmp x0, x86_enc.XR_GP32
    b.eq .xrb_gp
    cmp x0, x86_enc.XR_GP16
    b.eq .xrb_gp
    cmp x0, x86_enc.XR_GP8
    b.eq .xrb_gp
    cmp x0, x86_enc.XR_GP8H
    b.ne .xrb_zero
    sub x1, x1, 4
    cmp x1, 4
    b.hs .xrb_zero
    mov x0, 1
    lsl x0, x0, x1
    ret
.xrb_gp:
    cmp x1, 16
    b.hs .xrb_zero
    mov x0, 1
    lsl x0, x0, x1
    ret
.xrb_zero:
    mov x0, 0
    ret

// x86_op_read_regs(x0=X86Op*) -> x0=mask
x86_op_read_regs:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x2, [x19, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .xorr_mem
    ldr x0, [x19, x86_enc.XO_RCLS]
    ldr x1, [x19, x86_enc.XO_RNUM]
    bl x86_reg_bit
    b .xorr_ret
.xorr_mem:
    cmp x2, x86_enc.XOP_MEM
    b.ne .xorr_z
    ldr x0, [x19, x86_enc.XO_BASE_CLS]
    ldr x1, [x19, x86_enc.XO_BASE_NUM]
    bl x86_reg_bit
    mov x20, x0
    ldr x0, [x19, x86_enc.XO_IDX_CLS]
    ldr x1, [x19, x86_enc.XO_IDX_NUM]
    bl x86_reg_bit
    orr x0, x0, x20
    b .xorr_ret
.xorr_z:
    mov x0, 0
.xorr_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// x86_cc_read_flags(x0=cc_str) -> x0=XF_* mask (0 if not cc)
x86_cc_read_flags:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    // z, e, nz, ne -> XF_ZF
    adr x1, d_cc_z
    bl sys.streq
    cbnz x0, .xcc_zf
    mov x0, x19
    adr x1, d_cc_e
    bl sys.streq
    cbnz x0, .xcc_zf
    mov x0, x19
    adr x1, d_cc_nz
    bl sys.streq
    cbnz x0, .xcc_zf
    mov x0, x19
    adr x1, d_cc_ne
    bl sys.streq
    cbnz x0, .xcc_zf
    // c, b, nae, nc, ae, nb -> XF_CF
    mov x0, x19
    adr x1, d_cc_c
    bl sys.streq
    cbnz x0, .xcc_cf
    mov x0, x19
    adr x1, d_cc_b
    bl sys.streq
    cbnz x0, .xcc_cf
    mov x0, x19
    adr x1, d_cc_nae
    bl sys.streq
    cbnz x0, .xcc_cf
    mov x0, x19
    adr x1, d_cc_nc
    bl sys.streq
    cbnz x0, .xcc_cf
    mov x0, x19
    adr x1, d_cc_ae
    bl sys.streq
    cbnz x0, .xcc_cf
    mov x0, x19
    adr x1, d_cc_nb
    bl sys.streq
    cbnz x0, .xcc_cf
    // s, ns -> XF_SF
    mov x0, x19
    adr x1, d_cc_s
    bl sys.streq
    cbnz x0, .xcc_sf
    mov x0, x19
    adr x1, d_cc_ns
    bl sys.streq
    cbnz x0, .xcc_sf
    // o, no -> XF_OF
    mov x0, x19
    adr x1, d_cc_o
    bl sys.streq
    cbnz x0, .xcc_of
    mov x0, x19
    adr x1, d_cc_no
    bl sys.streq
    cbnz x0, .xcc_of
    // p, pe, np, po -> XF_PF
    mov x0, x19
    adr x1, d_cc_p
    bl sys.streq
    cbnz x0, .xcc_pf
    mov x0, x19
    adr x1, d_cc_pe
    bl sys.streq
    cbnz x0, .xcc_pf
    mov x0, x19
    adr x1, d_cc_np
    bl sys.streq
    cbnz x0, .xcc_pf
    mov x0, x19
    adr x1, d_cc_po
    bl sys.streq
    cbnz x0, .xcc_pf
    // be, na, a, nbe -> CF|ZF
    mov x0, x19
    adr x1, d_cc_be
    bl sys.streq
    cbnz x0, .xcc_cz
    mov x0, x19
    adr x1, d_cc_na
    bl sys.streq
    cbnz x0, .xcc_cz
    mov x0, x19
    adr x1, d_cc_a
    bl sys.streq
    cbnz x0, .xcc_cz
    mov x0, x19
    adr x1, d_cc_nbe
    bl sys.streq
    cbnz x0, .xcc_cz
    // l, nge, ge, nl -> SF|OF
    mov x0, x19
    adr x1, d_cc_l
    bl sys.streq
    cbnz x0, .xcc_so
    mov x0, x19
    adr x1, d_cc_nge
    bl sys.streq
    cbnz x0, .xcc_so
    mov x0, x19
    adr x1, d_cc_ge
    bl sys.streq
    cbnz x0, .xcc_so
    mov x0, x19
    adr x1, d_cc_nl
    bl sys.streq
    cbnz x0, .xcc_so
    // le, ng, g, nle -> ZF|SF|OF
    mov x0, x19
    adr x1, d_cc_le
    bl sys.streq
    cbnz x0, .xcc_zso
    mov x0, x19
    adr x1, d_cc_ng
    bl sys.streq
    cbnz x0, .xcc_zso
    mov x0, x19
    adr x1, d_cc_g
    bl sys.streq
    cbnz x0, .xcc_zso
    mov x0, x19
    adr x1, d_cc_nle
    bl sys.streq
    cbnz x0, .xcc_zso
    mov x0, 0
    b .xcc_ret
.xcc_zf:  mov x0, XF_ZF
    b .xcc_ret
.xcc_cf:  mov x0, XF_CF
    b .xcc_ret
.xcc_sf:  mov x0, XF_SF
    b .xcc_ret
.xcc_of:  mov x0, XF_OF
    b .xcc_ret
.xcc_pf:  mov x0, XF_PF
    b .xcc_ret
.xcc_cz:  mov x0, XF_CF | XF_ZF
    b .xcc_ret
.xcc_so:  mov x0, XF_SF | XF_OF
    b .xcc_ret
.xcc_zso: mov x0, XF_ZF | XF_SF | XF_OF
.xcc_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
d_cc_z:   byte "z",0
d_cc_e:   byte "e",0
d_cc_nz:  byte "nz",0
d_cc_ne:  byte "ne",0
d_cc_c:   byte "c",0
d_cc_b:   byte "b",0
d_cc_nae: byte "nae",0
d_cc_nc:  byte "nc",0
d_cc_ae:  byte "ae",0
d_cc_nb:  byte "nb",0
d_cc_s:   byte "s",0
d_cc_ns:  byte "ns",0
d_cc_o:   byte "o",0
d_cc_no:  byte "no",0
d_cc_p:   byte "p",0
d_cc_pe:  byte "pe",0
d_cc_np:  byte "np",0
d_cc_po:  byte "po",0
d_cc_be:  byte "be",0
d_cc_na:  byte "na",0
d_cc_a:   byte "a",0
d_cc_nbe: byte "nbe",0
d_cc_l:   byte "l",0
d_cc_nge: byte "nge",0
d_cc_ge:  byte "ge",0
d_cc_nl:  byte "nl",0
d_cc_le:  byte "le",0
d_cc_ng:  byte "ng",0
d_cc_g:   byte "g",0
d_cc_nle: byte "nle",0

align 4
// a64_reg_bit(x0=cls, x1=num) -> x0=bitmask
a64_reg_bit:
    cmp x0, a64_enc.RCLS_SP
    b.eq .arb_sp
    cmp x0, a64_enc.RCLS_WSP
    b.eq .arb_sp
    cmp x0, a64_enc.RCLS_X
    b.eq .arb_gp
    cmp x0, a64_enc.RCLS_W
    b.ne .arb_z
.arb_gp:
    cmp x1, 31
    b.hs .arb_z
    mov x0, 1
    lsl x0, x0, x1
    ret
.arb_sp:
    mov x0, 1 << 31
    ret
.arb_z:
    mov x0, 0
    ret

// a64_op_read_regs(x0=A64Op*) -> x0=mask
a64_op_read_regs:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x2, [x19, a64_enc.AO_KIND]
    cmp x2, a64_enc.AOP_REG
    b.ne .aorr_mem
    ldr x0, [x19, a64_enc.AO_A]
    ldr x1, [x19, a64_enc.AO_B]
    bl a64_reg_bit
    b .aorr_ret
.aorr_mem:
    cmp x2, a64_enc.AOP_MEM
    b.ne .aorr_z
    ldr x1, [x19, a64_enc.AO_B]
    cmp x1, 31
    b.ne .aorr_bx
    mov x20, 1 << 31
    b .aorr_midx
.aorr_bx:
    mov x20, 1
    lsl x20, x20, x1
.aorr_midx:
    ldr x2, [x19, a64_enc.AO_A]
    cmp x2, a64_enc.AMEM_REG
    b.ne .aorr_mret
    ldr x1, [x19, a64_enc.AO_D]
    cmp x1, 31
    b.hs .aorr_mret
    mov x3, 1
    lsl x3, x3, x1
    orr x20, x20, x3
.aorr_mret:
    mov x0, x20
    b .aorr_ret
.aorr_z:
    mov x0, 0
.aorr_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// a64_cond_read_flags(x0=cond 0..15) -> x0=AF_*
a64_cond_read_flags:
    cmp x0, 16
    b.hs .acrf_all
    adr x1, d_acrf_tbl
    ldrb w0, [x1, x0]
    ret
.acrf_all:
    mov x0, AF_ALL
    ret
d_acrf_tbl:
    byte AF_Z, AF_Z, AF_C, AF_C, AF_N, AF_N, AF_V, AF_V
    byte AF_C | AF_Z, AF_C | AF_Z, AF_N | AF_V, AF_N | AF_V
    byte AF_Z | AF_N | AF_V, AF_Z | AF_N | AF_V, 0, 0

// ============================================================================
// CFG Builder & Backward Flag/GPR Liveness
// ============================================================================

align 4
// analyze_a64_cfg_entry(x0=A64Insn*, x1=CfgRec*)
analyze_a64_cfg_entry:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ins
    mov x20, x1                 // rec
    cbz x19, .aa_esc
    ldr x21, [x19, a64_enc.AI_MNEM]
    cbz x21, .aa_esc
    ldr x22, [x19, a64_enc.AI_NOPS]
    add x23, x19, a64_enc.AI_OPS

    // ret
    mov x0, x21
    adr x1, m_ret
    bl sys.streq
    cbz x0, .aa_bl
    mov x2, CFM_ESCAPES | CFM_RET
    str x2, [x20, CF_META]
    b .aa_set_esc_rf
.aa_bl:
    mov x0, x21
    adr x1, m_bl
    bl sys.streq
    cbz x0, .aa_b
    mov x2, CFM_ESCAPES | CFM_CALL
    str x2, [x20, CF_META]
    cmp x22, 1
    b.ne .aa_set_esc_rf
    ldr x3, [x23, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .aa_set_esc_rf
    ldr x3, [x23, a64_enc.AO_E]
    str x3, [x20, CF_BRTGT]
    b .aa_set_esc_rf
.aa_b:
    mov x0, x21
    adr x1, m_b
    bl sys.streq
    cbz x0, .aa_bcc
    cmp x22, 1
    b.ne .aa_esc
    ldr x3, [x23, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .aa_esc
    mov x2, CFM_UNCOND
    str x2, [x20, CF_META]
    ldr x3, [x23, a64_enc.AO_E]
    str x3, [x20, CF_BRTGT]
    b .aa_ret
.aa_bcc:
    ldrb w2, [x21]
    cmp w2, 'b'
    b.ne .aa_cbz
    ldrb w2, [x21, 1]
    cmp w2, '.'
    b.ne .aa_cbz
    cmp x22, 1
    b.ne .aa_esc
    ldr x3, [x23, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .aa_esc
    add x0, x21, 2
    bl a64_enc.parse_cond
    cmp x0, 0
    b.lt .aa_esc
    bl a64_cond_read_flags
    str x0, [x20, CF_RFLAGS]
    mov x2, CFM_COND
    str x2, [x20, CF_META]
    ldr x3, [x23, a64_enc.AO_E]
    str x3, [x20, CF_BRTGT]
    b .aa_ret
.aa_cbz:
    mov x0, x21
    adr x1, m_cbz
    bl sys.streq
    cbnz x0, .aa_is_cbz
    mov x0, x21
    adr x1, m_cbnz
    bl sys.streq
    cbz x0, .aa_tbz
.aa_is_cbz:
    cmp x22, 2
    b.ne .aa_esc
    add x4, x23, a64_enc.AO_SIZE
    ldr x3, [x4, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .aa_esc
    ldr x3, [x4, a64_enc.AO_E]
    str x3, [x20, CF_BRTGT]
    mov x0, x23
    bl a64_op_read_regs
    str x0, [x20, CF_RREGS]
    mov x2, CFM_COND
    str x2, [x20, CF_META]
    b .aa_ret
.aa_tbz:
    mov x0, x21
    adr x1, m_tbz
    bl sys.streq
    cbnz x0, .aa_is_tbz
    mov x0, x21
    adr x1, m_tbnz
    bl sys.streq
    cbz x0, .aa_cmp
.aa_is_tbz:
    cmp x22, 3
    b.ne .aa_esc
    add x4, x23, 2 * a64_enc.AO_SIZE
    ldr x3, [x4, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .aa_esc
    ldr x3, [x4, a64_enc.AO_E]
    str x3, [x20, CF_BRTGT]
    mov x0, x23
    bl a64_op_read_regs
    str x0, [x20, CF_RREGS]
    mov x2, CFM_COND
    str x2, [x20, CF_META]
    b .aa_ret
.aa_cmp:
    mov x0, x21
    adr x1, m_cmp
    bl sys.streq
    cbnz x0, .aa_is_cmp
    mov x0, x21
    adr x1, m_cmn
    bl sys.streq
    cbnz x0, .aa_is_cmp
    mov x0, x21
    adr x1, m_tst
    bl sys.streq
    cbz x0, .aa_flag_alu
.aa_is_cmp:
    mov x24, 0
    mov x5, 0
.aa_cmp_lp:
    cmp x24, x22
    b.ge .aa_cmp_dn
    mov x6, a64_enc.AO_SIZE
    madd x0, x24, x6, x23
    str x5, [sp, -16]!
    bl a64_op_read_regs
    ldr x5, [sp], 16
    orr x5, x5, x0
    add x24, x24, 1
    b .aa_cmp_lp
.aa_cmp_dn:
    str x5, [x20, CF_RREGS]
    mov x2, AF_ALL
    str x2, [x20, CF_KFLAGS]
    b .aa_ret

.aa_flag_alu:
    // adds, subs, ands, bics, negs
    mov x0, x21
    adr x1, m_adds
    bl sys.streq
    cbnz x0, .aa_is_falu
    mov x0, x21
    adr x1, m_subs
    bl sys.streq
    cbnz x0, .aa_is_falu
    mov x0, x21
    adr x1, m_ands
    bl sys.streq
    cbnz x0, .aa_is_falu
    mov x0, x21
    adr x1, m_bics
    bl sys.streq
    cbnz x0, .aa_is_falu
    mov x0, x21
    adr x1, m_negs
    bl sys.streq
    cbz x0, .aa_csel
.aa_is_falu:
    mov x2, AF_ALL
    str x2, [x20, CF_KFLAGS]
    b .aa_rd_op0_rest

.aa_csel:
    // csel, csinc, csinv, csneg, cset, csetm, cinc, cinv, cneg
    mov x0, x21
    adr x1, d_m_csel
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_csinc
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_csinv
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_csneg
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_cset
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_csetm
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_cinc
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_cinv
    bl sys.streq
    cbnz x0, .aa_is_csel
    mov x0, x21
    adr x1, d_m_cneg
    bl sys.streq
    cbz x0, .aa_movk
.aa_is_csel:
    cbz x22, .aa_esc
    sub x4, x22, 1
    mov x6, a64_enc.AO_SIZE
    madd x4, x4, x6, x23
    ldr x3, [x4, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_COND
    b.ne .aa_esc
    ldr x0, [x4, a64_enc.AO_A]
    bl a64_cond_read_flags
    str x0, [x20, CF_RFLAGS]
    b .aa_rd_op0_rest

.aa_movk:
    mov x0, x21
    adr x1, d_m_movk
    bl sys.streq
    cbz x0, .aa_ldp
    cbz x22, .aa_ret
    mov x0, x23
    bl a64_op_read_regs
    str x0, [x20, CF_RREGS]
    b .aa_ret

.aa_ldp:
    mov x0, x21
    adr x1, m_ldp
    bl sys.streq
    cbz x0, .aa_stp
    cmp x22, 3
    b.lt .aa_ret
    mov x0, x23
    bl a64_op_read_regs
    mov x24, x0
    add x0, x23, a64_enc.AO_SIZE
    bl a64_op_read_regs
    orr x0, x0, x24
    str x0, [x20, CF_WREGS]
    add x0, x23, 2 * a64_enc.AO_SIZE
    bl a64_op_read_regs
    str x0, [x20, CF_RREGS]
    b .aa_ret

.aa_stp:
    mov x0, x21
    adr x1, m_stp
    bl sys.streq
    cbnz x0, .aa_store_all
    mov x0, x21
    adr x1, m_str
    bl sys.streq
    cbnz x0, .aa_store_all
    mov x0, x21
    adr x1, m_strb
    bl sys.streq
    cbnz x0, .aa_store_all
    mov x0, x21
    adr x1, m_strh
    bl sys.streq
    cbnz x0, .aa_store_all
    mov x0, x21
    adr x1, m_stur
    bl sys.streq
    cbnz x0, .aa_store_all
    mov x0, x21
    adr x1, m_nop
    bl sys.streq
    cbnz x0, .aa_ret
    // Check pure flag-preserving ALU / loads
    adr x24, d_aa_pure_tbl
.aa_pt_lp:
    ldr x1, [x24], 8
    cbz x1, .aa_esc
    mov x0, x21
    bl sys.streq
    cbnz x0, .aa_rd_op0_rest
    b .aa_pt_lp

.aa_store_all:
    mov x24, 0
    mov x5, 0
.aa_sa_lp:
    cmp x24, x22
    b.ge .aa_sa_dn
    mov x6, a64_enc.AO_SIZE
    madd x0, x24, x6, x23
    str x5, [sp, -16]!
    bl a64_op_read_regs
    ldr x5, [sp], 16
    orr x5, x5, x0
    add x24, x24, 1
    b .aa_sa_lp
.aa_sa_dn:
    str x5, [x20, CF_RREGS]
    b .aa_ret

.aa_rd_op0_rest:
    cbz x22, .aa_ret
    mov x0, x23
    bl a64_op_read_regs
    str x0, [x20, CF_WREGS]
    mov x24, 1
    mov x5, 0
.aa_ro_lp:
    cmp x24, x22
    b.ge .aa_ro_dn
    mov x6, a64_enc.AO_SIZE
    madd x0, x24, x6, x23
    str x5, [sp, -16]!
    bl a64_op_read_regs
    ldr x5, [sp], 16
    orr x5, x5, x0
    add x24, x24, 1
    b .aa_ro_lp
.aa_ro_dn:
    str x5, [x20, CF_RREGS]
    b .aa_ret

.aa_esc:
    mov x2, CFM_ESCAPES
    str x2, [x20, CF_META]
.aa_set_esc_rf:
    mov x2, AF_ALL
    str x2, [x20, CF_RFLAGS]
    mov x2, AREG_ALL
    str x2, [x20, CF_RREGS]
.aa_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 8
d_aa_pure_tbl:
    qword m_add, m_sub, m_and, d_m_orr, d_m_eor, d_m_bic, d_m_orn, d_m_eon
    qword d_m_mvn, d_m_neg, m_mov, d_m_movz, d_m_movn, d_m_adr, d_m_adrp
    qword d_m_lsl, d_m_lsr, d_m_asr, d_m_ror, m_mul, d_m_mneg, d_m_madd, d_m_msub
    qword d_m_udiv, d_m_sdiv, d_m_rbit, d_m_rev, d_m_rev16, d_m_rev32, d_m_clz, d_m_cls
    qword d_m_sxtb, d_m_sxth, d_m_sxtw, d_m_uxtb, d_m_uxth
    qword m_ldr, m_ldrb, m_ldrh, d_m_ldrsb, d_m_ldrsh, m_ldrsw, m_ldur
    qword 0

m_ret:   byte "ret",0
m_bl:    byte "bl",0
m_b:     byte "b",0
m_cbz:   byte "cbz",0
m_cbnz:  byte "cbnz",0
m_tbz:   byte "tbz",0
m_tbnz:  byte "tbnz",0
m_cmp:   byte "cmp",0
m_cmn:   byte "cmn",0
m_tst:   byte "tst",0
m_adds:  byte "adds",0
m_subs:  byte "subs",0
m_ands:  byte "ands",0
m_bics:  byte "bics",0
m_negs:  byte "negs",0
d_m_csel:  byte "csel",0
d_m_csinc: byte "csinc",0
d_m_csinv: byte "csinv",0
d_m_csneg: byte "csneg",0
d_m_cset:  byte "cset",0
d_m_csetm: byte "csetm",0
d_m_cinc:  byte "cinc",0
d_m_cinv:  byte "cinv",0
d_m_cneg:  byte "cneg",0
d_m_movk:  byte "movk",0
m_ldp:   byte "ldp",0
m_stp:   byte "stp",0
m_str:   byte "str",0
m_strb:  byte "strb",0
m_strh:  byte "strh",0
m_stur:  byte "stur",0
m_nop:   byte "nop",0
m_add:   byte "add",0
m_sub:   byte "sub",0
m_and:   byte "and",0
d_m_orr:   byte "orr",0
d_m_eor:   byte "eor",0
d_m_bic:   byte "bic",0
d_m_orn:   byte "orn",0
d_m_eon:   byte "eon",0
d_m_mvn:   byte "mvn",0
d_m_neg:   byte "neg",0
m_mov:   byte "mov",0
d_m_movz:  byte "movz",0
d_m_movn:  byte "movn",0
d_m_adr:   byte "adr",0
d_m_adrp:  byte "adrp",0
d_m_lsl:   byte "lsl",0
d_m_lsr:   byte "lsr",0
d_m_asr:   byte "asr",0
d_m_ror:   byte "ror",0
m_mul:   byte "mul",0
d_m_mneg:  byte "mneg",0
d_m_madd:  byte "madd",0
d_m_msub:  byte "msub",0
d_m_udiv:  byte "udiv",0
d_m_sdiv:  byte "sdiv",0
d_m_rbit:  byte "rbit",0
d_m_rev:   byte "rev",0
d_m_rev16: byte "rev16",0
d_m_rev32: byte "rev32",0
d_m_clz:   byte "clz",0
d_m_cls:   byte "cls",0
d_m_sxtb:  byte "sxtb",0
d_m_sxth:  byte "sxth",0
d_m_sxtw:  byte "sxtw",0
d_m_uxtb:  byte "uxtb",0
d_m_uxth:  byte "uxth",0
m_ldr:   byte "ldr",0
m_ldrb:  byte "ldrb",0
m_ldrh:  byte "ldrh",0
d_m_ldrsb: byte "ldrsb",0
d_m_ldrsh: byte "ldrsh",0
m_ldrsw: byte "ldrsw",0
m_ldur:  byte "ldur",0

align 4
// analyze_x86_cfg_entry(x0=X86Insn*, x1=CfgRec*)
analyze_x86_cfg_entry:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // ins
    mov x20, x1                 // rec
    cbz x19, .ax_esc
    ldr x21, [x19, x86_enc.XI_MNEM]
    cbz x21, .ax_esc
    ldr x22, [x19, x86_enc.XI_NOPS]
    add x23, x19, x86_enc.XI_OPS

    // ret
    mov x0, x21
    adr x1, m_ret
    bl sys.streq
    cbz x0, .ax_call
    mov x2, CFM_ESCAPES | CFM_RET
    str x2, [x20, CF_META]
    b .ax_set_esc_rf
.ax_call:
    mov x0, x21
    adr x1, xm_call
    bl sys.streq
    cbz x0, .ax_jmp
    mov x2, CFM_ESCAPES | CFM_CALL
    str x2, [x20, CF_META]
    cmp x22, 1
    b.ne .ax_set_esc_rf
    ldr x3, [x23, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_IMM
    b.ne .ax_set_esc_rf
    ldr x3, [x23, x86_enc.XO_BASE_CLS]
    str x3, [x20, CF_BRTGT]
    b .ax_set_esc_rf
.ax_jmp:
    mov x0, x21
    adr x1, xm_jmp
    bl sys.streq
    cbz x0, .ax_jcc
    cmp x22, 1
    b.ne .ax_esc
    ldr x3, [x23, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_IMM
    b.ne .ax_esc
    mov x2, CFM_UNCOND
    str x2, [x20, CF_META]
    ldr x3, [x23, x86_enc.XO_BASE_CLS]
    str x3, [x20, CF_BRTGT]
    b .ax_ret
.ax_jcc:
    ldrb w2, [x21]
    cmp w2, 'j'
    b.ne .ax_setcc
    cmp x22, 1
    b.ne .ax_setcc
    ldr x3, [x23, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_IMM
    b.ne .ax_setcc
    add x0, x21, 1
    bl x86_cc_read_flags
    cbz x0, .ax_setcc
    str x0, [x20, CF_RFLAGS]
    mov x2, CFM_COND
    str x2, [x20, CF_META]
    ldr x3, [x23, x86_enc.XO_BASE_CLS]
    str x3, [x20, CF_BRTGT]
    b .ax_ret
.ax_setcc:
    mov x0, x21
    adr x1, xm_set
    bl str_has_prefix
    cbz x0, .ax_cmov
    add x0, x21, 3
    bl x86_cc_read_flags
    cbz x0, .ax_cmov
    str x0, [x20, CF_RFLAGS]
    cbz x22, .ax_ret
    mov x0, x23
    bl x86_op_read_regs
    str x0, [x20, CF_RREGS]
    b .ax_ret
.ax_cmov:
    mov x0, x21
    adr x1, xm_cmov
    bl str_has_prefix
    cbz x0, .ax_mov
    add x0, x21, 4
    bl x86_cc_read_flags
    cbz x0, .ax_mov
    str x0, [x20, CF_RFLAGS]
    cmp x22, 2
    b.ne .ax_ret
    mov x0, x23
    bl x86_op_read_regs
    mov x24, x0
    add x0, x23, x86_enc.XO_SIZE
    bl x86_op_read_regs
    orr x0, x0, x24
    str x0, [x20, CF_RREGS]
    b .ax_ret
.ax_mov:
    mov x0, x21
    adr x1, m_mov
    bl sys.streq
    cbnz x0, .ax_is_mov
    mov x0, x21
    adr x1, xm_movzx
    bl sys.streq
    cbnz x0, .ax_is_mov
    mov x0, x21
    adr x1, xm_movsx
    bl sys.streq
    cbnz x0, .ax_is_mov
    mov x0, x21
    adr x1, xm_movsxd
    bl sys.streq
    cbnz x0, .ax_is_mov
    mov x0, x21
    adr x1, xm_lea
    bl sys.streq
    cbz x0, .ax_push
.ax_is_mov:
    cmp x22, 2
    b.ne .ax_ret
    add x0, x23, x86_enc.XO_SIZE
    bl x86_op_read_regs
    mov x24, x0                 // read
    ldr x3, [x23, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_REG
    b.ne .ax_mov_m0
    ldr x0, [x23, x86_enc.XO_RCLS]
    ldr x1, [x23, x86_enc.XO_RNUM]
    cmp x0, x86_enc.XR_GP64
    b.eq .ax_mov_fw
    cmp x0, x86_enc.XR_GP32
    b.eq .ax_mov_fw
    bl x86_reg_bit
    orr x24, x24, x0
    str x24, [x20, CF_RREGS]
    b .ax_ret
.ax_mov_fw:
    bl x86_reg_bit
    str x0, [x20, CF_WREGS]
    str x24, [x20, CF_RREGS]
    b .ax_ret
.ax_mov_m0:
    mov x0, x23
    bl x86_op_read_regs
    orr x24, x24, x0
    str x24, [x20, CF_RREGS]
    b .ax_ret

.ax_push:
    mov x0, x21
    adr x1, xm_push
    bl sys.streq
    cbz x0, .ax_pop
    mov x24, 1 << 4
    cbz x22, .ax_p_st
    mov x0, x23
    bl x86_op_read_regs
    orr x24, x24, x0
.ax_p_st:
    str x24, [x20, CF_RREGS]
    b .ax_ret
.ax_pop:
    mov x0, x21
    adr x1, xm_pop
    bl sys.streq
    cbz x0, .ax_nop
    mov x24, 1 << 4
    str x24, [x20, CF_RREGS]
    cbz x22, .ax_ret
    ldr x3, [x23, x86_enc.XO_KIND]
    cmp x3, x86_enc.XOP_REG
    b.ne .ax_ret
    ldr x0, [x23, x86_enc.XO_RCLS]
    ldr x1, [x23, x86_enc.XO_RNUM]
    bl x86_reg_bit
    str x0, [x20, CF_WREGS]
    b .ax_ret
.ax_nop:
    mov x0, x21
    adr x1, m_nop
    bl sys.streq
    cbnz x0, .ax_ret

    // cmp / test
    mov x0, x21
    adr x1, m_cmp
    bl sys.streq
    cbnz x0, .ax_cmp_test
    mov x0, x21
    adr x1, xm_test
    bl sys.streq
    cbz x0, .ax_alu
.ax_cmp_test:
    mov x2, XF_ALL
    str x2, [x20, CF_KFLAGS]
    cmp x22, 2
    b.ne .ax_ret
    mov x0, x23
    bl x86_op_read_regs
    mov x24, x0
    add x0, x23, x86_enc.XO_SIZE
    bl x86_op_read_regs
    orr x0, x0, x24
    str x0, [x20, CF_RREGS]
    b .ax_ret

.ax_alu:
    // add, sub, and, or, xor -> kill XF_ALL
    mov x0, x21
    adr x1, m_add
    bl sys.streq
    cbnz x0, .ax_is_alu
    mov x0, x21
    adr x1, m_sub
    bl sys.streq
    cbnz x0, .ax_is_alu
    mov x0, x21
    adr x1, m_and
    bl sys.streq
    cbnz x0, .ax_is_alu
    mov x0, x21
    adr x1, d_xm_or
    bl sys.streq
    cbnz x0, .ax_is_alu
    mov x0, x21
    adr x1, d_xm_xor
    bl sys.streq
    cbz x0, .ax_inc
    // xor r32/r64, same_r32/r64 is a zero-idiom (does not read the prior value)
    cmp x22, 2
    b.ne .ax_is_alu
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .ax_is_alu
    add x5, x23, x86_enc.XO_SIZE
    ldr x4, [x5, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .ax_is_alu
    ldr x6, [x23, x86_enc.XO_RCLS]
    ldr x7, [x5, x86_enc.XO_RCLS]
    cmp x6, x7
    b.ne .ax_is_alu
    ldr x4, [x23, x86_enc.XO_RNUM]
    ldr x7, [x5, x86_enc.XO_RNUM]
    cmp x4, x7
    b.ne .ax_is_alu
    cmp x6, x86_enc.XR_GP32
    b.eq .ax_xor_self
    cmp x6, x86_enc.XR_GP64
    b.ne .ax_is_alu
.ax_xor_self:
    mov x2, XF_ALL
    str x2, [x20, CF_KFLAGS]
    b .ax_ret
.ax_is_alu:
    mov x2, XF_ALL
    str x2, [x20, CF_KFLAGS]
    cmp x22, 2
    b.ne .ax_ret
    mov x0, x23
    bl x86_op_read_regs
    mov x24, x0
    add x0, x23, x86_enc.XO_SIZE
    bl x86_op_read_regs
    orr x0, x0, x24
    str x0, [x20, CF_RREGS]
    b .ax_ret
.ax_inc:
    mov x0, x21
    adr x1, d_xm_inc
    bl sys.streq
    cbnz x0, .ax_is_id
    mov x0, x21
    adr x1, d_xm_dec
    bl sys.streq
    cbz x0, .ax_esc
.ax_is_id:
    mov x2, XF_PF | XF_AF | XF_ZF | XF_SF | XF_OF
    str x2, [x20, CF_KFLAGS]
    cbz x22, .ax_ret
    mov x0, x23
    bl x86_op_read_regs
    str x0, [x20, CF_RREGS]
    b .ax_ret

.ax_esc:
    mov x2, CFM_ESCAPES
    str x2, [x20, CF_META]
.ax_set_esc_rf:
    mov x2, XF_ALL
    str x2, [x20, CF_RFLAGS]
    mov x2, XREG_ALL
    str x2, [x20, CF_RREGS]
.ax_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
xm_call:   byte "call",0
xm_jmp:    byte "jmp",0
xm_set:    byte "set",0
xm_cmov:   byte "cmov",0
xm_movzx:  byte "movzx",0
xm_movsx:  byte "movsx",0
xm_movsxd: byte "movsxd",0
xm_lea:    byte "lea",0
xm_push:   byte "push",0
xm_pop:    byte "pop",0
xm_test:   byte "test",0
d_xm_or:     byte "or",0
d_xm_xor:    byte "xor",0
d_xm_inc:    byte "inc",0
d_xm_dec:    byte "dec",0

align 4
// build_cfg(x0=AdviseCtx*)
build_cfg:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // ctx
    ldr x20, [x28, kyogre.ST_STMT_LEN]
    // Allocate sym_to_stmt[sym_len + 1]
    ldr x21, [x28, kyogre.ST_SYM_LEN]
    add x0, x21, 1
    lsl x0, x0, 3
    bl sys.alloc
    mov x22, x0
    str x22, [x19, AC_SYM2STMT]
    mov x23, 0
    mov x4, -1
.bc_s2s_init:
    cmp x23, x21
    b.ge .bc_s2s_fill
    str x4, [x22, x23, lsl 3]
    add x23, x23, 1
    b .bc_s2s_init
.bc_s2s_fill:
    mov x23, 0
.bc_s2s_lp:
    cmp x23, x20
    b.ge .bc_alloc_cfg
    mov x0, x23
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cbnz x1, .bc_s2s_nx         // STMT_LABEL == 0
    ldr x2, [x0, kyogre.SN_ARG1]
    cmp x2, 0
    b.lt .bc_s2s_nx
    cmp x2, x21
    b.ge .bc_s2s_nx
    str x23, [x22, x2, lsl 3]
.bc_s2s_nx:
    add x23, x23, 1
    b .bc_s2s_lp

.bc_alloc_cfg:
    add x0, x20, 1
    mov x1, CF_SIZE
    mul x0, x0, x1
    bl sys.alloc
    mov x24, x0                 // cfg array
    str x24, [x19, AC_CFG]

    ldr x25, [x28, kyogre.ST_ARCH]
    // x26 = all_flags, x27 = all_regs
    cmp x25, kyogre.ARCH_AARCH64
    mov x26, AF_ALL
    mov x3, XF_ALL
    csel x26, x26, x3, eq
    mov x27, AREG_ALL
    mov x3, XREG_ALL
    csel x27, x27, x3, eq

    mov x23, 0
.bc_init_lp:
    cmp x23, x20
    b.ge .bc_liveness
    mov x1, CF_SIZE
    madd x9, x23, x1, x24       // rec = &cfg[i]
    mov x4, -1
    str x4, [x9, CF_SUCC0]
    str x4, [x9, CF_SUCC1]

    mov x0, x23
    bl core.stmt_ptr
    mov x10, x0                 // st
    ldr x1, [x10, kyogre.SN_KIND]
    cbz x1, .bc_fall            // STMT_LABEL
    cmp x1, kyogre.STMT_ANCHOR
    b.eq .bc_fall
    cmp x1, kyogre.STMT_INSN
    b.ne .bc_non_insn

    stp x9, x10, [sp, -16]!
    ldr x0, [x10, kyogre.SN_ARG1]
    mov x1, x9
    cmp x25, kyogre.ARCH_AARCH64
    b.ne .bc_ax86
    bl analyze_a64_cfg_entry
    b .bc_a_dn
.bc_ax86:
    bl analyze_x86_cfg_entry
.bc_a_dn:
    ldp x9, x10, [sp], 16
    ldr x3, [x9, CF_META]
    tst x3, CFM_ESCAPES
    b.ne .bc_init_nx
    tst x3, CFM_UNCOND
    b.ne .bc_uncond
    tst x3, CFM_COND
    b.ne .bc_cond
.bc_fall:
    add x4, x23, 1
    cmp x4, x20
    b.ge .bc_init_nx
    str x4, [x9, CF_SUCC0]
    b .bc_init_nx
.bc_non_insn:
    mov x3, CFM_ESCAPES
    str x3, [x9, CF_META]
    str x26, [x9, CF_RFLAGS]
    str x27, [x9, CF_RREGS]
    b .bc_init_nx
.bc_uncond:
    stp x9, x10, [sp, -16]!
    mov x0, x10
    ldr x1, [x9, CF_BRTGT]
    bl resolve_expr_to_label_sym
    ldp x9, x10, [sp], 16
    cmp x0, 0
    b.lt .bc_br_esc
    ldr x4, [x22, x0, lsl 3]
    cmp x4, 0
    b.lt .bc_br_esc
    str x4, [x9, CF_SUCC0]
    mov x1, CF_SIZE
    madd x5, x4, x1, x24
    ldr x6, [x5, CF_INBR]
    add x6, x6, 1
    str x6, [x5, CF_INBR]
    b .bc_init_nx
.bc_cond:
    add x4, x23, 1
    cmp x4, x20
    b.ge .bc_c_tgt
    str x4, [x9, CF_SUCC0]
.bc_c_tgt:
    stp x9, x10, [sp, -16]!
    mov x0, x10
    ldr x1, [x9, CF_BRTGT]
    bl resolve_expr_to_label_sym
    ldp x9, x10, [sp], 16
    cmp x0, 0
    b.lt .bc_br_esc
    ldr x4, [x22, x0, lsl 3]
    cmp x4, 0
    b.lt .bc_br_esc
    str x4, [x9, CF_SUCC1]
    mov x1, CF_SIZE
    madd x5, x4, x1, x24
    ldr x6, [x5, CF_INBR]
    add x6, x6, 1
    str x6, [x5, CF_INBR]
    b .bc_init_nx
.bc_br_esc:
    mov x3, CFM_ESCAPES
    str x3, [x9, CF_META]
    str x26, [x9, CF_RFLAGS]
    str x27, [x9, CF_RREGS]
.bc_init_nx:
    add x23, x23, 1
    b .bc_init_lp

.bc_liveness:
    mov x21, 0                  // iter = 0
.bc_fp_outer:
    cmp x21, 128
    b.ge .bc_no_conv
    add x21, x21, 1
    mov x22, 0                  // changed = 0
    mov x23, x20
.bc_fp_inner:
    cbz x23, .bc_fp_chk
    sub x23, x23, 1
    mov x1, CF_SIZE
    madd x9, x23, x1, x24       // rec
    mov x0, x23
    bl core.stmt_ptr
    ldr x2, [x0, kyogre.SN_KIND]
    cbz x2, .bc_lv_passthru     // STMT_LABEL
    cmp x2, kyogre.STMT_ANCHOR
    b.eq .bc_lv_passthru
    cmp x2, kyogre.STMT_INSN
    b.ne .bc_lv_esc
    ldr x3, [x9, CF_META]
    tst x3, CFM_ESCAPES
    b.ne .bc_lv_esc

    // succ0 live_in
    ldr x4, [x9, CF_SUCC0]
    cmp x4, 0
    b.lt .bc_s0_all
    mov x1, CF_SIZE
    madd x5, x4, x1, x24
    ldr w6, [x5, CF_LIVE_F]     // out_f
    ldr w7, [x5, CF_LIVE_R]     // out_r
    b .bc_chk_s1
.bc_s0_all:
    mov x6, x26
    mov x7, x27
.bc_chk_s1:
    tst x3, CFM_COND
    b.eq .bc_comp_in
    ldr x4, [x9, CF_SUCC1]
    cmp x4, 0
    b.lt .bc_s1_all
    mov x1, CF_SIZE
    madd x5, x4, x1, x24
    ldr w8, [x5, CF_LIVE_F]
    ldr w10, [x5, CF_LIVE_R]
    orr x6, x6, x8
    orr x7, x7, x10
    b .bc_comp_in
.bc_s1_all:
    orr x6, x6, x26
    orr x7, x7, x27
.bc_comp_in:
    ldr x8, [x9, CF_RFLAGS]
    ldr x10, [x9, CF_KFLAGS]
    bic x11, x6, x10
    orr x8, x8, x11             // in_f
    ldr x12, [x9, CF_RREGS]
    ldr x13, [x9, CF_WREGS]
    bic x14, x7, x13
    orr x12, x12, x14           // in_r
    b .bc_lv_upd

.bc_lv_passthru:
    ldr x4, [x9, CF_SUCC0]
    cmp x4, 0
    b.lt .bc_lv_esc
    mov x1, CF_SIZE
    madd x5, x4, x1, x24
    ldr w6, [x5, CF_LIVE_F]
    ldr w7, [x5, CF_LIVE_R]
    mov x8, x6
    mov x12, x7
    b .bc_lv_upd

.bc_lv_esc:
    mov x6, x26
    mov x8, x26
    mov x7, x27
    mov x12, x27

.bc_lv_upd:
    // Pack: live_f = in_f | (out_f << 32), live_r = in_r | (out_r << 32)
    orr x14, x8, x6, lsl 32
    orr x15, x12, x7, lsl 32
    ldr x4, [x9, CF_LIVE_F]
    ldr x5, [x9, CF_LIVE_R]
    cmp x4, x14
    b.ne .bc_lv_chg
    cmp x5, x15
    b.eq .bc_fp_inner
.bc_lv_chg:
    str x14, [x9, CF_LIVE_F]
    str x15, [x9, CF_LIVE_R]
    mov x22, 1
    b .bc_fp_inner

.bc_fp_chk:
    cbnz x22, .bc_fp_outer
    mov x0, 1
    str x0, [x19, AC_CFG_CONV]
    b .bc_ret

.bc_no_conv:
    str xzr, [x19, AC_CFG_CONV]
.bc_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

align 4
// find_single_entry_prev_insn(x0=ctx, x1=idx) -> x0=prev_idx or -1
find_single_entry_prev_insn:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // ctx
    mov x20, x1                 // idx
    cbz x20, .fsp_no
    ldr x21, [x19, AC_CFG]
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .fsp_no
.fsp_lp:
    cbz x20, .fsp_no
    sub x20, x20, 1
    mov x0, x20
    bl core.stmt_ptr
    mov x22, x0
    ldr x1, [x22, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_ANCHOR
    b.ne .fsp_lbl
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .fsp_no
    b .fsp_lp
.fsp_lbl:
    cbnz x1, .fsp_insn          // STMT_LABEL == 0
    ldr x0, [x22, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .fsp_no
    bl core.sym_ptr
    ldr x2, [x0, kyogre.SM_KIND]
    cmp x2, kyogre.SYM_PRIVATE_LABEL
    b.ne .fsp_no
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .fsp_no
    b .fsp_lp
.fsp_insn:
    cmp x1, kyogre.STMT_INSN
    b.ne .fsp_no
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_UNCOND | CFM_ESCAPES
    b.ne .fsp_no
    mov x0, x20
    b .fsp_ret
.fsp_no:
    mov x0, -1
.fsp_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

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

// cstate_invalidate_slot(x0=ContractState*, x1=frame_off)
cstate_invalidate_slot:
    ldr x2, [x0, CS_NSLOTS]
    add x3, x0, CS_SLOTS
    mov x4, 0
.cis_lp:
    cmp x4, x2
    b.ge .cis_ret
    lsl x5, x4, 4
    ldr x6, [x3, x5]
    cmp x6, x1
    b.ne .cis_nx
    sub x2, x2, 1
    str x2, [x0, CS_NSLOTS]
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
    ldr x3, [x19, CS_MREGS]
    mov x4, 1
    lsl x4, x4, x21
    tst x3, x4
    b.ne .css_ret
    b .css_ins
.css_vec:
    sub x5, x21, 100
    cmp x5, 32
    b.ge .css_ret
    ldr x3, [x19, CS_MVECS]
    mov x4, 1
    lsl x4, x4, x5
    tst x3, x4
    b.ne .css_ret
.css_ins:
    ldr x6, [x19, CS_NSLOTS]
    cmp x6, 32
    b.ge .css_ret
    add x7, x19, CS_SLOTS
    add x7, x7, x6, lsl 4
    stp x20, x21, [x7]
    add x6, x6, 1
    str x6, [x19, CS_NSLOTS]
.css_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// cstate_try_restore(x0=ContractState*, x1=frame_off, x2=reg_num) -> x0=1/0
cstate_try_restore:
    ldr x3, [x0, CS_NSLOTS]
    add x4, x0, CS_SLOTS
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
    ldr x9, [x0, CS_MREGS]
    mov x10, 1
    lsl x10, x10, x2
    bic x9, x9, x10
    str x9, [x0, CS_MREGS]
    ldr x9, [x0, CS_VAL_GP]
    orr x9, x9, x10
    str x9, [x0, CS_VAL_GP]
    ldr x9, [x0, CS_PRES_GP]
    orr x9, x9, x10
    str x9, [x0, CS_PRES_GP]
    ldr x9, [x0, CS_UNSP_GP]
    bic x9, x9, x10
    str x9, [x0, CS_UNSP_GP]
    mov x0, 1
    ret
.ctr_vec:
    sub x11, x2, 100
    ldr x9, [x0, CS_MVECS]
    mov x10, 1
    lsl x10, x10, x11
    bic x9, x9, x10
    str x9, [x0, CS_MVECS]
    ldr x9, [x0, CS_VAL_VEC]
    orr x9, x9, x10
    str x9, [x0, CS_VAL_VEC]
    ldr x9, [x0, CS_PRES_VEC]
    orr x9, x9, x10
    str x9, [x0, CS_PRES_VEC]
    ldr x9, [x0, CS_UNSP_VEC]
    bic x9, x9, x10
    str x9, [x0, CS_UNSP_VEC]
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
    mov x2, CS_SIZE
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
    ldr x3, [x0, CS_VAL_GP]
    orr x3, x3, x1
    str x3, [x0, CS_VAL_GP]
    ldr x3, [x0, CS_PRES_GP]
    bic x3, x3, x1
    str x3, [x0, CS_PRES_GP]
    ldr x3, [x0, CS_UNSP_GP]
    bic x3, x3, x1
    str x3, [x0, CS_UNSP_GP]
    ldr x3, [x0, CS_VAL_VEC]
    orr x3, x3, x2
    str x3, [x0, CS_VAL_VEC]
    ldr x3, [x0, CS_PRES_VEC]
    bic x3, x3, x2
    str x3, [x0, CS_PRES_VEC]
    ldr x3, [x0, CS_UNSP_VEC]
    bic x3, x3, x2
    str x3, [x0, CS_UNSP_VEC]
    ret

// cstate_clobber(x0=state, x1=gp_mask, x2=vec_mask)
cstate_clobber:
    ldr x3, [x0, CS_VAL_GP]
    bic x3, x3, x1
    str x3, [x0, CS_VAL_GP]
    ldr x3, [x0, CS_PRES_GP]
    bic x3, x3, x1
    str x3, [x0, CS_PRES_GP]
    ldr x3, [x0, CS_UNSP_GP]
    orr x3, x3, x1
    str x3, [x0, CS_UNSP_GP]
    ldr x3, [x0, CS_VAL_VEC]
    bic x3, x3, x2
    str x3, [x0, CS_VAL_VEC]
    ldr x3, [x0, CS_PRES_VEC]
    bic x3, x3, x2
    str x3, [x0, CS_PRES_VEC]
    ldr x3, [x0, CS_UNSP_VEC]
    orr x3, x3, x2
    str x3, [x0, CS_UNSP_VEC]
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
    ldr x5, [x19, CS_UNSP_GP]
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
    adr x1, d_xm_xor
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
    bl x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, CS_UNSP_GP]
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
    bl x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, CS_UNSP_GP]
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
    bl x86_reg_bit
    mov x4, x0
    mov x0, x5
    ldr x5, [x19, CS_UNSP_GP]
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
    ldr x3, [x19, CS_VAL_GP]
    bic x21, x2, x3
    ldr x2, [x20, kyogre.CT_IN_VEC]
    ldr x3, [x19, CS_VAL_VEC]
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
    ldr x2, [x19, CS_VISITED]
    cbnz x2, .csm_have
    bl cstate_copy
    mov x2, 1
    str x2, [x19, CS_VISITED]
    mov x0, 1
    mov x1, 0
    b .csm_ret
.csm_have:
    ldr x2, [x19, CS_SDEPTH]
    ldr x3, [x20, CS_SDEPTH]
    cmp x2, x3
    b.eq .csm_union
    mov x0, 0
    mov x1, 1
    b .csm_ret
.csm_union:
    mov x21, 0                  // changed
    ldr x2, [x19, CS_MREGS]
    ldr x3, [x20, CS_MREGS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_u2
    str x4, [x19, CS_MREGS]
    mov x21, 1
.csm_u2:
    ldr x2, [x19, CS_MVECS]
    ldr x3, [x20, CS_MVECS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_u3
    str x4, [x19, CS_MVECS]
    mov x21, 1
.csm_u3:
    ldr x2, [x19, CS_MFLAGS]
    ldr x3, [x20, CS_MFLAGS]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_isect
    str x4, [x19, CS_MFLAGS]
    mov x21, 1
.csm_isect:
    // Merge value provenance: defined/preserved must hold on every path;
    // unspecified propagates if any path clobbers the value.
    mov x10, 0
.csm_val_lp:
    cmp x10, 4
    b.ge .csm_unsp
    mov x11, CS_VAL_GP
    add x11, x11, x10, lsl 3
    cmp x10, 2
    b.lt .csm_val_off
    mov x11, CS_VAL_VEC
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
    ldr x2, [x19, CS_UNSP_GP]
    ldr x3, [x20, CS_UNSP_GP]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_uv
    str x4, [x19, CS_UNSP_GP]
    mov x21, 1
.csm_uv:
    ldr x2, [x19, CS_UNSP_VEC]
    ldr x3, [x20, CS_UNSP_VEC]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .csm_slots
    str x4, [x19, CS_UNSP_VEC]
    mov x21, 1
.csm_slots:
    // Intersect dst->slots with src->slots
    ldr x22, [x19, CS_NSLOTS]   // old_ns
    ldr x5, [x20, CS_NSLOTS]    // src_ns
    add x6, x19, CS_SLOTS
    add x7, x20, CS_SLOTS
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
    str x8, [x19, CS_NSLOTS]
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
    ldr x9, [x0, AC_CT_HDR]
    cbnz x9, .pcl_body
    mov x9, 1
    str x9, [x0, AC_CT_HDR]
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
    ldr x24, [x19, AC_SYM2STMT]

    // Pre-allocate reusable states[stmt_len+1] and wl[stmt_len*4+16]
    add x0, x22, 1
    mov x1, CS_SIZE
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
    // If inside an unemitted region, skip silently
    ldr x3, [x0, kyogre.SM_REG_IDX]
    cmp x3, 0
    b.lt .cc_not_placed
    mov x0, x3
    bl core.reg_ptr
    ldr x4, [x0, kyogre.RG_EMITTED]
    cbz x4, .cc_next
.cc_not_placed:
    bl sb_begin
    mov x26, x0
    adr x0, d_s_ct_unpl1
    bl sb_cstr
    ldr x0, [x25, kyogre.CT_NAME]
    bl sb_cstr
    adr x0, d_s_ct_unpl2
    bl sb_cstr
    mov x0, x26
    bl sb_end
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
    mov x2, CS_SIZE
    mul x1, x1, x2
.cc_z_lp:
    cbz x1, .cc_z_dn
    stp xzr, xzr, [x0], 16
    sub x1, x1, 16
    b .cc_z_lp
.cc_z_dn:
    // Mark states[entry_idx].visited = 1; push entry_idx on wl
    ldr x0, [sp, 128]
    mov x1, CS_SIZE
    madd x0, x26, x1, x0
    mov x2, 1
    str x2, [x0, CS_VISITED]
    ldr x3, [x25, kyogre.CT_IN_MASK]
    str x3, [x0, CS_VAL_GP]
    str x3, [x0, CS_PRES_GP]
    ldr x3, [x25, kyogre.CT_IN_VEC]
    str x3, [x0, CS_VAL_VEC]
    str x3, [x0, CS_PRES_VEC]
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
    mov x2, CS_SIZE
    madd x1, x26, x2, x1
    bl cstate_copy
    ldr x1, [sp, 296 + CS_MREGS]
    ldr x2, [sp, 296 + CS_MVECS]
    stp x1, x2, [sp]

    // Update peak_stack
    ldr x1, [sp, 296 + CS_SDEPTH]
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
    adr x1, m_stp
    bl sys.streq
    cbnz x0, .ca_after_read
    ldr x0, [sp, 24]
    adr x1, m_str
    bl sys.streq
    cbnz x0, .ca_after_read
    ldr x0, [sp, 24]
    adr x1, m_ldp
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
    adr x1, m_ret
    bl sys.streq
    cbz x0, .ca_svc
    b .cc_do_ret

.ca_svc:
    ldr x0, [sp, 24]
    adr x1, d_cm_svc
    bl sys.streq
    cbz x0, .ca_br
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 1
    str x1, [sp, 296 + CS_MREGS]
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
    cbz x4, .ca_indir
.ca_mech:
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x1, [x4, 8]            // target Expr*
    mov x0, x27
    str x4, [sp, 48]
    bl resolve_expr_to_label_sym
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
    ldr x4, [sp, 296 + CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MVECS]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .ca_mech_net
    ldr x6, [sp, 296 + CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_MAX]
    add x6, x6, x7
    ldr x8, [sp, 192]
    cmp x6, x8
    csel x8, x6, x8, hi
    str x8, [sp, 192]
.ca_mech_net:
    tst x5, kyogre.CT_FLG_HAS_SNET
    b.eq .ca_mech_kind
    ldr x6, [sp, 296 + CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + CS_SDEPTH]
.ca_mech_kind:
    ldr x4, [sp, 48]
    ldr x5, [x4]                // 1=call, 2=tail
    cmp x5, 1
    b.ne .ca_mech_tail
    mov x1, 1
    str x1, [sp, 256]
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, 1 << 30
    str x6, [sp, 296 + CS_MREGS]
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
    adr x1, m_bl
    bl sys.streq
    cbz x0, .ca_b
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 1 << 30         // LR clobbered
    str x1, [sp, 296 + CS_MREGS]
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_bl_unp
    ldr x12, [sp, 40]
    ldr x3, [x12, a64_enc.AO_KIND]
    cmp x3, a64_enc.AOP_IMM
    b.ne .ca_bl_unp
    mov x0, x27
    ldr x1, [x12, a64_enc.AO_E]
    bl resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_bl_unp
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_NAME]
    ldr x0, [x0, kyogre.SM_MOD]
    bl find_contract_for_sym
    cbz x0, .ca_bl_unp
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
    ldr x4, [sp, 296 + CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .ca_bl_sm
    mov x4, 1
    str x4, [sp, 296 + CS_MFLAGS]
.ca_bl_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .ca_bl_sn
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    ldr x6, [sp, 296 + CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + CS_SDEPTH]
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
    adr x1, m_b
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
    bl resolve_expr_to_label_sym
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
    adr x1, m_cbz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, m_cbnz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, m_tbz
    bl sys.streq
    cbnz x0, .ca_is_cbr
    ldr x0, [sp, 24]
    adr x1, m_tbnz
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
    bl resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    ldr x1, [x24, x0, lsl 3]
    str x1, [sp, 264]
    b .cc_propagate

.ca_stp:
    ldr x0, [sp, 24]
    adr x1, m_stp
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
    bl eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_stp_off_ok:
    mov x9, x0                  // off
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A] // mem_mode
    ldr x11, [sp, 296 + CS_SDEPTH] // eff_depth
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_stp_regs
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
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
    ldr x11, [sp, 296 + CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
    b .cc_propagate

.ca_ldp:
    ldr x0, [sp, 24]
    adr x1, m_ldp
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
    bl eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_ldp_off_ok:
    mov x9, x0                  // off
    ldr x12, [sp, 40]
    add x13, x12, 2 * a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A] // mem_mode
    ldr x11, [sp, 296 + CS_SDEPTH] // access_depth
    mov x14, x9                 // access_off
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_ldp_post_chk
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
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
    ldr x9, [sp, 296 + CS_MVECS]
    orr x9, x9, x8
    str x9, [sp, 296 + CS_MVECS]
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
    ldr x9, [sp, 296 + CS_MREGS]
    orr x9, x9, x8
    str x9, [sp, 296 + CS_MREGS]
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
    ldr x9, [sp, 296 + CS_MVECS]
    orr x9, x9, x8
    str x9, [sp, 296 + CS_MVECS]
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
    ldr x11, [sp, 296 + CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
    b .cc_propagate

.ca_str:
    ldr x0, [sp, 24]
    adr x1, m_str
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, m_strb
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, m_strh
    bl sys.streq
    cbnz x0, .ca_is_str
    ldr x0, [sp, 24]
    adr x1, m_stur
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
    bl eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_str_off_ok:
    mov x9, x0
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A]
    ldr x11, [sp, 296 + CS_SDEPTH]
    mov x14, x9
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_str_chk
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
    mov x14, 0
.ca_str_chk:
    sub x15, x11, x14           // slot_off
    stp x9, x10, [sp, 48]
    str x15, [sp, 64]
    ldr x0, [sp, 24]
    adr x1, m_str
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
    ldr x11, [sp, 296 + CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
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
    ldr x5, [sp, 296 + CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + CS_MREGS]
    b .cc_propagate

.ca_ldr:
    ldr x0, [sp, 24]
    adr x1, m_ldr
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, m_ldrb
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, m_ldrh
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, m_ldrsw
    bl sys.streq
    cbnz x0, .ca_is_ldr
    ldr x0, [sp, 24]
    adr x1, m_ldur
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
    bl eval_pure_i64
    cbz x1, .ca_nonconst_sp
.ca_ldr_off_ok:
    mov x9, x0
    ldr x12, [sp, 40]
    add x13, x12, a64_enc.AO_SIZE
    ldr x10, [x13, a64_enc.AO_A]
    ldr x11, [sp, 296 + CS_SDEPTH]
    mov x5, x9
    cmp x10, a64_enc.AMEM_PRE
    b.ne .ca_ldr_pchk
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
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
    adr x1, m_ldr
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
    ldr x11, [sp, 296 + CS_SDEPTH]
    sub x11, x11, x9
    str x11, [sp, 296 + CS_SDEPTH]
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
    ldr x5, [sp, 296 + CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + CS_MREGS]
.ca_ldr_mark:
    ldr x0, [sp, 72]
    cbnz x0, .cc_propagate
    ldp x14, x15, [sp, 48]
    cmp x14, 0
    b.lt .ca_ldr_mv
    mov x4, 1
    lsl x4, x4, x14
    ldr x5, [sp, 296 + CS_MREGS]
    orr x5, x5, x4
    str x5, [sp, 296 + CS_MREGS]
    mov x1, x4
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
.ca_ldr_mv:
    cmp x15, 0
    b.lt .cc_propagate
    mov x4, 1
    lsl x4, x4, x15
    ldr x5, [sp, 296 + CS_MVECS]
    orr x5, x5, x4
    str x5, [sp, 296 + CS_MVECS]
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
    ldr x5, [sp, 296 + CS_MVECS]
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
    str x5, [sp, 296 + CS_MVECS]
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
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
    b .cc_propagate

.ca_sp_adj:
    ldr x0, [sp, 24]
    adr x1, m_add
    bl sys.streq
    cbnz x0, .ca_is_spadj
    ldr x0, [sp, 24]
    adr x1, m_sub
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
    bl eval_pure_i64
    cbz x1, .ca_dyn_sp
    mov x9, x0
    ldr x0, [sp, 24]
    adr x1, m_sub
    bl sys.streq
    ldr x11, [sp, 296 + CS_SDEPTH]
    cbz x0, .ca_sp_add
    add x11, x11, x9
    b .ca_sp_st
.ca_sp_add:
    sub x11, x11, x9
.ca_sp_st:
    str x11, [sp, 296 + CS_SDEPTH]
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
    str x2, [sp, 296 + CS_MFLAGS]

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
    ldr x6, [sp, 296 + CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MVECS]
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
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define

.ca_pair_chk:
    // Non-SP stp/ldp/ldnp pre/post base update & 2nd loaded reg
    ldr x0, [sp, 24]
    adr x1, m_stp
    bl sys.streq
    cbnz x0, .ca_pc_wb
    ldr x0, [sp, 24]
    adr x1, m_ldp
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
    ldr x6, [sp, 296 + CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MVECS]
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
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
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
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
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
    adr x1, m_ret
    bl sys.streq
    cbnz x0, .cc_do_ret

    // 2. syscall
    ldr x0, [sp, 24]
    adr x1, d_xm_syscall
    bl sys.streq
    cbz x0, .cx_call
    ldr x1, [sp, 296 + CS_MREGS]
    mov x2, (1 << 0) | (1 << 1) | (1 << 11)
    orr x1, x1, x2
    str x1, [sp, 296 + CS_MREGS]
    mov x1, 1
    str x1, [sp, 296 + CS_MFLAGS]
    ldr x2, [x25, kyogre.CT_FLAGS]
    tst x2, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate

.cx_call:
    ldr x0, [sp, 24]
    adr x1, xm_call
    bl sys.streq
    cbz x0, .cx_jmp
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    cbnz x4, .cx_mech_call
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .ca_indir
    ldr x12, [sp, 40]
    ldr x2, [x12, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .ca_indir
    mov x0, x27
    ldr x1, [x12, x86_enc.XO_BASE_CLS]
    bl resolve_expr_to_label_sym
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
    cbz x1, .cx_apply_effects
    mov x1, 2
    str x1, [sp, 904]
.cx_apply_effects:
    ldr x0, [sp, 264]
    ldr x2, [x0, kyogre.CT_OUT_MASK]
    ldr x3, [x0, kyogre.CT_CLOB_MASK]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .cx_c_sm
    mov x4, 1
    str x4, [sp, 296 + CS_MFLAGS]
.cx_c_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cx_c_sn
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    ldr x6, [sp, 296 + CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + CS_SDEPTH]
.cx_c_nr:
    tst x5, kyogre.CT_FLG_NORETURN
    b.eq .cc_propagate
    str xzr, [sp, 256]
    b .cc_propagate

.cx_mech_call:
    ldr x4, [x27, kyogre.SN_MECH_CALL]
    ldr x1, [x4, 8]
    mov x0, x27
    bl resolve_expr_to_label_sym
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
    ldr x4, [sp, 296 + CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MVECS]
    ldr x0, [sp, 264]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cx_mc_net
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    ldr x6, [sp, 296 + CS_SDEPTH]
    ldr x7, [x0, kyogre.CT_STACK_NET]
    add x6, x6, x7
    str x6, [sp, 296 + CS_SDEPTH]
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
    adr x1, xm_jmp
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
    bl resolve_expr_to_label_sym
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
    bl x86_cc_read_flags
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
    bl resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .ca_b_unp
    ldr x1, [x24, x0, lsl 3]
    str x1, [sp, 264]
    b .cc_propagate

.cx_push:
    ldr x0, [sp, 24]
    adr x1, xm_push
    bl sys.streq
    cbz x0, .cx_pop
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_gen
    ldr x1, [sp, 296 + CS_SDEPTH]
    add x1, x1, 8
    str x1, [sp, 296 + CS_SDEPTH]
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
    adr x1, xm_pop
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
    ldr x1, [sp, 296 + CS_SDEPTH]
    mov x2, x4
    bl cstate_try_restore
    cbnz x0, .cx_pop_dec
    ldr x4, [sp, 48]
    mov x5, 1
    lsl x5, x5, x4
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
.cx_pop_dec:
    ldr x1, [sp, 296 + CS_SDEPTH]
    sub x1, x1, 8
    str x1, [sp, 296 + CS_SDEPTH]
    b .cc_propagate

.cx_rsp_adj:
    ldr x0, [sp, 24]
    adr x1, m_sub
    bl sys.streq
    cbnz x0, .cx_is_ra
    ldr x0, [sp, 24]
    adr x1, m_add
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
    str x2, [sp, 296 + CS_MFLAGS]
    add x13, x12, x86_enc.XO_SIZE
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_IMM
    b.ne .ca_dyn_sp
    mov x0, x27
    ldr x1, [x13, x86_enc.XO_BASE_CLS]
    bl eval_pure_i64
    cbz x1, .ca_dyn_sp
    mov x9, x0
    ldr x0, [sp, 24]
    adr x1, m_sub
    bl sys.streq
    ldr x11, [sp, 296 + CS_SDEPTH]
    cbz x0, .cx_ra_add
    add x11, x11, x9
    b .cx_ra_st
.cx_ra_add:
    sub x11, x11, x9
.cx_ra_st:
    str x11, [sp, 296 + CS_SDEPTH]
    b .cc_propagate

.cx_spec:
    // movsb, stosb, cpuid, xgetbv, div/idiv/1-op mul, xchg, mov [rsp+off]/mov r64,[rsp+off]
    ldr x0, [sp, 24]
    adr x1, d_xm_movsb
    bl sys.streq
    cbz x0, .cx_stosb
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, (1 << 6) | (1 << 7)
    ldr x9, [sp, 16]
    ldr x2, [x9, x86_enc.XI_REP]
    cbz x2, .cx_ms_st
    orr x1, x1, 1 << 1
.cx_ms_st:
    str x1, [sp, 296 + CS_MREGS]
    b .cc_propagate
.cx_stosb:
    ldr x0, [sp, 24]
    adr x1, d_xm_stosb
    bl sys.streq
    cbz x0, .cx_cpuid
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 1 << 7
    ldr x9, [sp, 16]
    ldr x2, [x9, x86_enc.XI_REP]
    cbz x2, .cx_sb_st
    orr x1, x1, 1 << 1
.cx_sb_st:
    str x1, [sp, 296 + CS_MREGS]
    b .cc_propagate
.cx_cpuid:
    ldr x0, [sp, 24]
    adr x1, d_xm_cpuid
    bl sys.streq
    cbz x0, .cx_xgetbv
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 15              // rax,rcx,rdx,rbx
    str x1, [sp, 296 + CS_MREGS]
    b .cc_propagate
.cx_xgetbv:
    ldr x0, [sp, 24]
    adr x1, d_xm_xgetbv
    bl sys.streq
    cbz x0, .cx_div
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 1
    orr x1, x1, 4
    str x1, [sp, 296 + CS_MREGS]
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
    adr x1, m_mul
    bl sys.streq
    cbz x0, .cx_xchg
    ldr x11, [sp, 32]
    cmp x11, 1
    b.ne .cx_xchg
.cx_is_div:
    ldr x1, [sp, 296 + CS_MREGS]
    orr x1, x1, 1
    orr x1, x1, 4
    str x1, [sp, 296 + CS_MREGS]
    mov x1, 1
    str x1, [sp, 296 + CS_MFLAGS]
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
    bl x86_reg_bit
    ldr x2, [sp, 296 + CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + CS_MREGS]
.cx_xc1:
    ldr x12, [sp, 40]
    add x13, x12, x86_enc.XO_SIZE
    ldr x2, [x13, x86_enc.XO_KIND]
    cmp x2, x86_enc.XOP_REG
    b.ne .cc_propagate
    ldr x0, [x13, x86_enc.XO_RCLS]
    ldr x1, [x13, x86_enc.XO_RNUM]
    bl x86_reg_bit
    ldr x2, [sp, 296 + CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + CS_MREGS]
    b .cc_propagate

.cx_mov_rsp:
    // Track GP spill/restore (`mov`) AND XMM spill/restore (`movdqu`/`movdqa`/`movups`/`movaps`)
    mov x14, 0                  // is_xmm_mov = 0
    ldr x0, [sp, 24]
    adr x1, m_mov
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
    bl eval_pure_i64
    cbz x1, .cc_propagate
.cx_mrs_ok:
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    bl eval_pure_i64
    cbz x1, .cx_mrl_fail
.cx_mrl_ok:
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    ldr x6, [sp, 296 + CS_MREGS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MREGS]
    mov x1, x5
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate
.cx_mrl_fxmm:
    ldr x6, [sp, 296 + CS_MVECS]
    orr x6, x6, x5
    str x6, [sp, 296 + CS_MVECS]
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
    str x1, [sp, 296 + CS_MFLAGS]
    b .cc_propagate
.cx_s_vza:
    ldr x0, [sp, 24]
    adr x1, d_xm_vzeroall
    bl sys.streq
    cbz x0, .cx_s_vzu
    ldr x1, [sp, 296 + CS_MVECS]
    mov x2, 0xFFFF
    orr x1, x1, x2
    str x1, [sp, 296 + CS_MVECS]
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
    bl x86_reg_bit
    ldr x2, [sp, 296 + CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + CS_MREGS]
    mov x1, x0
    mov x2, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate
.cx_s_mv:
    mov x2, 1
    lsl x2, x2, x1
    ldr x3, [sp, 296 + CS_MVECS]
    orr x3, x3, x2
    str x3, [sp, 296 + CS_MVECS]
    mov x1, 0
    add x0, sp, 296
    bl cstate_define
    b .cc_propagate

.cx_gp_gen:
    // writes_flags unless mov/movzx/movsx/movsxd/lea/nop/bswap/cmov*/set*
    ldr x10, [sp, 24]
    mov x0, x10
    adr x1, xm_cmov
    bl str_has_prefix
    cbnz x0, .cx_gp_dst
    ldr x0, [sp, 24]
    adr x1, xm_set
    bl str_has_prefix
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
    str x1, [sp, 296 + CS_MFLAGS]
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
    bl x86_reg_bit
    cmp x0, 1 << 4
    b.eq .ca_dyn_sp
    ldr x2, [sp, 296 + CS_MREGS]
    orr x2, x2, x0
    str x2, [sp, 296 + CS_MREGS]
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
    ldr x4, [sp, 296 + CS_MREGS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MREGS]
    ldr x2, [x0, kyogre.CT_OUT_VEC]
    ldr x3, [x0, kyogre.CT_CLOB_VEC]
    orr x2, x2, x3
    ldr x4, [sp, 296 + CS_MVECS]
    orr x4, x4, x2
    str x4, [sp, 296 + CS_MVECS]
    ldr x5, [x0, kyogre.CT_FLAGS]
    tst x5, kyogre.CT_FLG_CLOB_FLAGS
    b.eq .cc_tc_sm
    mov x4, 1
    str x4, [sp, 296 + CS_MFLAGS]
.cc_tc_sm:
    tst x5, kyogre.CT_FLG_HAS_SMAX
    b.eq .cc_tc_nr
    ldr x6, [sp, 296 + CS_SDEPTH]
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
    ldr x2, [sp, 296 + CS_VAL_GP]
    bic x1, x1, x2
    ldr x2, [x25, kyogre.CT_OUT_VEC]
    ldr x3, [sp, 296 + CS_VAL_VEC]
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
    ldr x3, [sp, 296 + CS_MREGS]
    orr x2, x2, x3
    str x2, [sp, 168]
    ldr x2, [sp, 176]
    ldr x3, [sp, 296 + CS_MVECS]
    orr x2, x2, x3
    str x2, [sp, 176]
    ldr x2, [sp, 184]
    ldr x3, [sp, 296 + CS_MFLAGS]
    orr x2, x2, x3
    str x2, [sp, 184]
    ldr x4, [x25, kyogre.CT_FLAGS]
    tst x4, kyogre.CT_FLG_NORETURN
    b.eq .cc_ret_net
    mov x1, 1
    str x1, [sp, 240]
.cc_ret_net:
    ldr x2, [sp, 296 + CS_SDEPTH]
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
    ldr x1, [sp, 296 + CS_MREGS]
    ldp x2, x3, [sp]           // prior modified GP/vector
    bic x1, x1, x2
    ldr x4, [sp, 296 + CS_UNSP_GP]
    bic x1, x1, x4
    ldr x5, [sp, 296 + CS_MVECS]
    bic x2, x5, x3
    ldr x4, [sp, 296 + CS_UNSP_VEC]
    bic x2, x2, x4
    add x0, sp, 296
    bl cstate_define
    ldr x1, [sp, 296 + CS_SDEPTH]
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
    mov x2, CS_SIZE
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
    mov x2, CS_SIZE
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
    mov x10, CS_SIZE
    madd x11, x6, x10, x5
    ldr x12, [x11, CS_VISITED]
    cbz x12, .cc_nr_nx
    ldr x13, [x11, CS_MREGS]
    orr x7, x7, x13
    ldr x13, [x11, CS_MVECS]
    orr x8, x8, x13
    ldr x13, [x11, CS_MFLAGS]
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
    bl sb_begin
    mov x26, x0
    adr x0, d_s_ct_p1
    bl sb_cstr
    ldr x0, [sp, 168]
    ldr x1, [sp, 176]
    ldr x2, [sp, 184]
    bl sb_reg_mask
    adr x0, d_s_ct_p2
    bl sb_cstr
    ldp x0, x1, [sp, 48]
    ldr x2, [x25, kyogre.CT_FLAGS]
    and x2, x2, kyogre.CT_FLG_CLOB_FLAGS
    bl sb_reg_mask
    adr x0, d_s_ct_p3
    bl sb_cstr
    ldr x0, [sp, 192]
    bl sb_u64
    adr x0, d_s_ct_p4
    bl sb_cstr
    ldr x0, [sp, 216]
    bl sb_i64
    mov x0, x26
    bl sb_end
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
    bl sb_begin
    mov x26, x0
    mov x27, 0                  // has_part
    ldp x1, x2, [sp, 64]        // bad_regs, bad_vecs
    orr x3, x1, x2
    cbz x3, .cc_v_flg
    adr x0, d_s_ct_vreg1
    bl sb_cstr
    ldp x0, x1, [sp, 64]
    mov x2, 0
    bl sb_reg_mask
    mov w0, ')'
    bl sb_ch
    mov x27, 1
.cc_v_flg:
    ldp x3, x4, [sp, 80]
    cbz x3, .cc_v_smax
    cbz x27, .cc_vf_nc
    adr x0, d_s_semi
    bl sb_cstr
.cc_vf_nc:
    adr x0, d_s_ct_vflg
    bl sb_cstr
    mov x27, 1
.cc_v_smax:
    ldp x3, x4, [sp, 80]
    cbz x4, .cc_v_snet
    cbz x27, .cc_vs_nc
    adr x0, d_s_semi
    bl sb_cstr
.cc_vs_nc:
    adr x0, d_s_ct_vsm1
    bl sb_cstr
    ldr x0, [sp, 192]
    bl sb_u64
    adr x0, d_s_ct_vsm2
    bl sb_cstr
    ldr x0, [x25, kyogre.CT_STACK_MAX]
    bl sb_u64
    mov x27, 1
.cc_v_snet:
    ldr x5, [sp, 208]
    cbz x5, .cc_v_nr
    cbz x27, .cc_vn_nc
    adr x0, d_s_semi
    bl sb_cstr
.cc_vn_nc:
    adr x0, d_s_ct_vsn1
    bl sb_cstr
    ldr x0, [sp, 216]
    bl sb_i64
    adr x0, d_s_ct_vsn2
    bl sb_cstr
    ldr x0, [sp, 272]
    bl sb_i64
    mov x27, 1
.cc_v_nr:
    ldr x6, [sp, 240]
    cbz x6, .cc_v_fin
    cbz x27, .cc_vnr_nc
    adr x0, d_s_semi
    bl sb_cstr
.cc_vnr_nc:
    adr x0, d_s_ct_vnr
    bl sb_cstr
.cc_v_fin:
    ldr x6, [sp, 904]
    cbz x6, .cc_v_real_fin
    cbz x27, .cc_vv_nc
    adr x0, d_s_semi
    bl sb_cstr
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
    bl sb_cstr
.cc_v_real_fin:
    mov x0, x26
    bl sb_end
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
    bl is_rule_hidden
    cbnz x0, .cc_next
    ldr x0, [x25, kyogre.CT_FILE]
    ldr x1, [x25, kyogre.CT_LINE]
    adr x2, d_r_cviol
    bl is_suppressed_at
    cbnz x0, .cc_next

    bl sb_begin
    str x0, [sp, 16]
    adr x0, d_s_cv_m1
    bl sb_cstr
    mov x0, x26
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [x25, kyogre.CT_NAME]
    bl sb_cstr
    adr x0, d_s_cv_m2
    bl sb_cstr
    mov x0, x27
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [sp, 16]
    bl sb_end
    str x0, [sp, 16]            // msg

    bl sb_begin
    str x0, [sp, 24]
    ldr x0, [sp, 168]
    ldr x1, [sp, 176]
    ldr x2, [sp, 184]
    bl sb_reg_mask
    ldr x0, [sp, 24]
    bl sb_end
    str x0, [sp, 24]            // act

    bl sb_begin
    str x0, [sp, 32]
    ldp x0, x1, [sp, 48]
    ldr x2, [x25, kyogre.CT_FLAGS]
    and x2, x2, kyogre.CT_FLG_CLOB_FLAGS
    bl sb_reg_mask
    ldr x0, [sp, 32]
    bl sb_end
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
    bl push_finding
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
    bl is_rule_hidden
    cbnz x0, .cc_next
    ldr x0, [x25, kyogre.CT_FILE]
    ldr x1, [x25, kyogre.CT_LINE]
    adr x2, d_r_cunpr
    bl is_suppressed_at
    cbnz x0, .cc_next

    bl sb_begin
    str x0, [sp, 16]
    adr x0, d_s_cu_m1
    bl sb_cstr
    mov x0, x26
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [x25, kyogre.CT_NAME]
    bl sb_cstr
    adr x0, d_s_cv_m2
    bl sb_cstr
    mov x0, x27
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [sp, 16]
    bl sb_end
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
    bl push_finding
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
    qword m_cmp, m_cmn, m_tst, m_adds, m_subs, m_ands, m_negs
    qword d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe, 0
d_ca_nodst_tbl:
    qword m_cmp, m_cmn, m_tst, d_cm_ccmp, d_cm_fcmp, d_cm_fcmpe
    qword m_nop, d_cm_dmb, d_cm_dsb, d_cm_isb, m_stp, d_cm_stnp, 0
d_cx_noflg_tbl:
    qword m_mov, xm_movzx, xm_movsx, xm_movsxd, xm_lea, m_nop, d_xm_bswap, 0
d_cx_nodst_tbl:
    qword m_cmp, xm_test, m_nop, d_xm_cld, d_xm_std, 0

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

// ============================================================================
// Region CPU Feature Verification (Direct + Transitive)
// ============================================================================

align 4
// x86_insn_req_features(x0=X86Insn*) -> x0=CPU_FEAT_* mask
x86_insn_req_features:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    ldr x20, [x19, x86_enc.XI_MNEM]
    cbz x20, .xrf_z
    // Check has_ymm
    mov x21, 0
    ldr x2, [x19, x86_enc.XI_NOPS]
    add x3, x19, x86_enc.XI_OPS
    mov x4, 0
.xrf_ylp:
    cmp x4, x2
    b.ge .xrf_fma
    mov x5, x86_enc.XO_SIZE
    madd x6, x4, x5, x3
    ldr x7, [x6, x86_enc.XO_KIND]
    cmp x7, x86_enc.XOP_REG
    b.ne .xrf_ynx
    ldr x7, [x6, x86_enc.XO_RCLS]
    cmp x7, x86_enc.XR_YMM
    b.ne .xrf_ynx
    mov x21, 1
    b .xrf_fma
.xrf_ynx:
    add x4, x4, 1
    b .xrf_ylp

.xrf_fma:
    mov x0, x20
    adr x1, d_fp_vfmadd
    bl str_has_prefix
    cbnz x0, .xrf_ret_fma
    mov x0, x20
    adr x1, d_fp_vfmsub
    bl str_has_prefix
    cbnz x0, .xrf_ret_fma
    mov x0, x20
    adr x1, d_fp_vfnmadd
    bl str_has_prefix
    cbnz x0, .xrf_ret_fma
    mov x0, x20
    adr x1, d_fp_vfnmsub
    bl str_has_prefix
    cbnz x0, .xrf_ret_fma

    // AVX2
    mov x0, x20
    adr x1, d_fp_vpbc
    bl str_has_prefix
    cbnz x0, .xrf_ret_avx2
    adr x22, d_avx2_tbl
.xrf_a2_lp:
    ldr x1, [x22], 8
    cbz x1, .xrf_vp_ymm
    mov x0, x20
    bl sys.streq
    cbnz x0, .xrf_ret_avx2
    b .xrf_a2_lp
.xrf_vp_ymm:
    cbz x21, .xrf_avx
    mov x0, x20
    adr x1, d_fp_vp
    bl str_has_prefix
    cbnz x0, .xrf_ret_avx2

.xrf_avx:
    ldrb w2, [x20]
    cmp w2, 'v'
    b.eq .xrf_ret_avx

    // SHA-NI
    mov x0, x20
    adr x1, d_fp_sha256
    bl str_has_prefix
    cbnz x0, .xrf_ret_shani

    // SSE4.1
    mov x0, x20
    adr x1, d_fp_pblend
    bl str_has_prefix
    cbnz x0, .xrf_ret_s41
    mov x0, x20
    adr x1, d_fp_blend
    bl str_has_prefix
    cbnz x0, .xrf_ret_s41
    mov x0, x20
    adr x1, d_fp_round
    bl str_has_prefix
    cbnz x0, .xrf_ret_s41
    adr x22, d_s41_tbl
.xrf_s4_lp:
    ldr x1, [x22], 8
    cbz x1, .xrf_z
    mov x0, x20
    bl sys.streq
    cbnz x0, .xrf_ret_s41
    b .xrf_s4_lp

.xrf_ret_fma:
    mov x0, kyogre.CPU_FEAT_FMA3 | kyogre.CPU_FEAT_AVX
    b .xrf_ret
.xrf_ret_avx2:
    mov x0, kyogre.CPU_FEAT_AVX2
    b .xrf_ret
.xrf_ret_avx:
    mov x0, kyogre.CPU_FEAT_AVX
    b .xrf_ret
.xrf_ret_shani:
    mov x0, kyogre.CPU_FEAT_SHANI
    b .xrf_ret
.xrf_ret_s41:
    mov x0, kyogre.CPU_FEAT_SSE41
    b .xrf_ret
.xrf_z:
    mov x0, 0
.xrf_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 8
d_avx2_tbl:
    qword d_f_vpermq, d_f_vpermd, d_f_vperm2i128, d_f_vinserti128, d_f_vextracti128, 0
d_s41_tbl:
    qword d_f_pmulld, d_f_pcmpeqq, d_f_pcmpgtq, xm_ptest, d_f_packusdw
    qword d_f_dpps, d_f_dppd, d_f_pminsb, d_f_pminsd, d_f_pminuw, d_f_pminud
    qword d_f_pmaxsb, d_f_pmaxsd, d_f_pmaxuw, d_f_pmaxud, 0

d_fp_vfmadd:     byte "vfmadd",0
d_fp_vfmsub:     byte "vfmsub",0
d_fp_vfnmadd:    byte "vfnmadd",0
d_fp_vfnmsub:    byte "vfnmsub",0
d_fp_sha256:     byte "sha256",0
d_fp_vpbc:       byte "vpbroadcast",0
d_fp_vp:         byte "vp",0
d_fp_pblend:     byte "pblend",0
d_fp_blend:      byte "blend",0
d_fp_round:      byte "round",0
d_f_vpermq:      byte "vpermq",0
d_f_vpermd:      byte "vpermd",0
d_f_vperm2i128:  byte "vperm2i128",0
d_f_vinserti128: byte "vinserti128",0
d_f_vextracti128: byte "vextracti128",0
d_f_pmulld:      byte "pmulld",0
d_f_pcmpeqq:     byte "pcmpeqq",0
d_f_pcmpgtq:     byte "pcmpgtq",0
d_f_packusdw:    byte "packusdw",0
d_f_dpps:        byte "dpps",0
d_f_dppd:        byte "dppd",0
d_f_pminsb:      byte "pminsb",0
d_f_pminsd:      byte "pminsd",0
d_f_pminuw:      byte "pminuw",0
d_f_pminud:      byte "pminud",0
d_f_pmaxsb:      byte "pmaxsb",0
d_f_pmaxsd:      byte "pmaxsd",0
d_f_pmaxuw:      byte "pmaxuw",0
d_f_pmaxud:      byte "pmaxud",0

align 4
// expand_cpu_features(x0=mask) -> x0=expanded
expand_cpu_features:
    tst x0, kyogre.CPU_FEAT_AVX2
    b.eq .ecf_avx
    orr x0, x0, kyogre.CPU_FEAT_AVX | kyogre.CPU_FEAT_SSE41 | kyogre.CPU_FEAT_SSE2
.ecf_avx:
    tst x0, kyogre.CPU_FEAT_AVX
    b.eq .ecf_s41
    orr x0, x0, kyogre.CPU_FEAT_SSE41 | kyogre.CPU_FEAT_SSE2
.ecf_s41:
    tst x0, kyogre.CPU_FEAT_SSE41
    b.eq .ecf_ret
    orr x0, x0, kyogre.CPU_FEAT_SSE2
.ecf_ret:
    ret

// first_missing_feat_name(x0=missing_mask) -> x0=cstr
first_missing_feat_name:
    tst x0, kyogre.CPU_FEAT_SHANI
    b.eq .fmf_f3
    adr x0, core.kf_shani
    ret
.fmf_f3:
    tst x0, kyogre.CPU_FEAT_FMA3
    b.eq .fmf_a2
    adr x0, core.kf_fma3
    ret
.fmf_a2:
    tst x0, kyogre.CPU_FEAT_AVX2
    b.eq .fmf_a
    adr x0, core.kf_avx2
    ret
.fmf_a:
    tst x0, kyogre.CPU_FEAT_AVX
    b.eq .fmf_s4
    adr x0, core.kf_avx
    ret
.fmf_s4:
    tst x0, kyogre.CPU_FEAT_SSE41
    b.eq .fmf_s2
    adr x0, core.kf_sse41
    ret
.fmf_s2:
    tst x0, kyogre.CPU_FEAT_SSE2
    b.eq .fmf_as
    adr x0, core.kf_sse2
    ret
.fmf_as:
    tst x0, kyogre.CPU_FEAT_ASIMD
    b.eq .fmf_unk
    adr x0, core.kf_asimd
    ret
.fmf_unk:
    adr x0, d_s_unk_f
    ret
d_s_unk_f: byte "unknown", 0

align 4
// stmt_direct_target_sym(x0=Stmt*) -> x0=sym_idx or -1
stmt_direct_target_sym:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    ldr x1, [x19, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .sdt_no
    ldr x20, [x19, kyogre.SN_ARG1]
    cbz x20, .sdt_no
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_AARCH64
    b.eq .sdt_a64
    // x86
    ldr x3, [x20, x86_enc.XI_MNEM]
    cbz x3, .sdt_no
    ldr x4, [x20, x86_enc.XI_NOPS]
    cmp x4, 1
    b.ne .sdt_no
    add x5, x20, x86_enc.XI_OPS
    ldr x6, [x5, x86_enc.XO_KIND]
    cmp x6, x86_enc.XOP_IMM
    b.ne .sdt_no
    ldrb w7, [x3]
    cmp w7, 'j'
    b.eq .sdt_x_ok
    mov x0, x3
    adr x1, xm_call
    bl sys.streq
    cbz x0, .sdt_no
.sdt_x_ok:
    add x5, x20, x86_enc.XI_OPS
    mov x0, x19
    ldr x1, [x5, x86_enc.XO_BASE_CLS]
    bl resolve_expr_to_label_sym
    b .sdt_ret
.sdt_a64:
    ldr x3, [x20, a64_enc.AI_MNEM]
    cbz x3, .sdt_no
    mov x0, x3
    adr x1, m_bl
    bl sys.streq
    cbnz x0, .sdt_a0
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, m_b
    bl sys.streq
    cbnz x0, .sdt_a0
    ldr x3, [x20, a64_enc.AI_MNEM]
    ldrb w4, [x3]
    cmp w4, 'b'
    b.ne .sdt_a_cb
    ldrb w4, [x3, 1]
    cmp w4, '.'
    b.eq .sdt_a0
.sdt_a_cb:
    mov x0, x3
    adr x1, m_cbz
    bl sys.streq
    cbnz x0, .sdt_a1
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, m_cbnz
    bl sys.streq
    cbnz x0, .sdt_a1
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, m_tbz
    bl sys.streq
    cbnz x0, .sdt_a2
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, m_tbnz
    bl sys.streq
    cbz x0, .sdt_no
.sdt_a2:
    mov x4, 2
    b .sdt_a_res
.sdt_a1:
    mov x4, 1
    b .sdt_a_res
.sdt_a0:
    mov x4, 0
.sdt_a_res:
    ldr x5, [x20, a64_enc.AI_NOPS]
    cmp x4, x5
    b.ge .sdt_no
    mov x6, a64_enc.AO_SIZE
    add x7, x20, a64_enc.AI_OPS
    madd x7, x4, x6, x7
    ldr x8, [x7, a64_enc.AO_KIND]
    cmp x8, a64_enc.AOP_IMM
    b.ne .sdt_no
    mov x0, x19
    ldr x1, [x7, a64_enc.AO_E]
    bl resolve_expr_to_label_sym
    b .sdt_ret
.sdt_no:
    mov x0, -1
.sdt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
// check_region_features(x0=AdviseCtx*)
check_region_features:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // ctx
    adr x0, d_r_cpuf
    bl is_rule_hidden
    cbnz x0, .crf_ret
    ldr x20, [x28, kyogre.ST_REG_LEN]
    cbz x20, .crf_ret
    ldr x21, [x28, kyogre.ST_STMT_LEN]
    ldr x22, [x28, kyogre.ST_ARCH]

    // Allocate eff_req[reg_len]
    lsl x0, x20, 3
    bl sys.alloc
    mov x23, x0                 // eff_req
    mov x24, 0
.crf_init_r:
    cmp x24, x20
    b.ge .crf_init_x
    mov x0, x24
    bl core.reg_ptr
    ldr x1, [x0, kyogre.RG_REQS]
    str x1, [x23, x24, lsl 3]
    add x24, x24, 1
    b .crf_init_r

.crf_init_x:
    cbnz x22, .crf_closure      // ARCH_X86 == 0
    mov x24, 0
.crf_ix_lp:
    cmp x24, x21
    b.ge .crf_closure
    mov x0, x24
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .crf_ix_nx
    ldr x25, [x0, kyogre.SN_SRC_REG]
    cmp x25, 0
    b.lt .crf_ix_nx
    cmp x25, x20
    b.ge .crf_ix_nx
    ldr x0, [x0, kyogre.SN_ARG1]
    cbz x0, .crf_ix_nx
    bl x86_insn_req_features
    ldr x2, [x23, x25, lsl 3]
    orr x2, x2, x0
    str x2, [x23, x25, lsl 3]
.crf_ix_nx:
    add x24, x24, 1
    b .crf_ix_lp

    // Transitive closure over direct calls/branches across regions
.crf_closure:
    mov x26, 0                  // changed
    mov x24, 0
.crf_cl_lp:
    cmp x24, x21
    b.ge .crf_cl_chk
    mov x0, x24
    bl core.stmt_ptr
    ldr x25, [x0, kyogre.SN_SRC_REG]
    cmp x25, 0
    b.lt .crf_cl_nx
    cmp x25, x20
    b.ge .crf_cl_nx
    bl stmt_direct_target_sym
    cmp x0, 0
    b.lt .crf_cl_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_REG_IDX]
    cmp x1, 0
    b.lt .crf_cl_nx
    cmp x1, x20
    b.ge .crf_cl_nx
    ldr x2, [x23, x25, lsl 3]
    ldr x3, [x23, x1, lsl 3]
    orr x4, x2, x3
    cmp x4, x2
    b.eq .crf_cl_nx
    str x4, [x23, x25, lsl 3]
    mov x26, 1
.crf_cl_nx:
    add x24, x24, 1
    b .crf_cl_lp
.crf_cl_chk:
    cbnz x26, .crf_closure

    // Scan statements in regions with REG_ATTR_HAS_REQUIRES
    mov x24, 0
.crf_scan:
    cmp x24, x21
    b.ge .crf_ret
    mov x0, x24
    bl core.stmt_ptr
    mov x25, x0                 // st
    ldr x1, [x25, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .crf_snx
    ldr x26, [x25, kyogre.SN_SRC_REG]
    cmp x26, 0
    b.lt .crf_snx
    cmp x26, x20
    b.ge .crf_snx
    mov x0, x26
    bl core.reg_ptr
    mov x27, x0                 // RegRec*
    ldr x1, [x27, kyogre.RG_ATTRS]
    tst x1, kyogre.REG_ATTR_HAS_REQUIRES
    b.eq .crf_snx
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, d_r_cpuf
    bl is_suppressed_at
    cbnz x0, .crf_snx

    ldr x0, [x27, kyogre.RG_REQS]
    bl expand_cpu_features
    str x0, [sp, 88]            // avail

    // 1. Direct x86 instruction check
    cbnz x22, .crf_trans        // ARCH_X86 == 0
    ldr x0, [x25, kyogre.SN_ARG1]
    cbz x0, .crf_trans
    bl x86_insn_req_features
    ldr x1, [sp, 88]
    bic x0, x0, x1
    cbz x0, .crf_trans
    bl first_missing_feat_name
    mov x9, x0                  // miss_name
    ldr x10, [x25, kyogre.SN_ARG1]
    ldr x10, [x10, x86_enc.XI_MNEM]
    stp x9, x10, [sp, -16]!
    bl sb_begin
    mov x11, x0
    str x11, [sp, -16]!
    adr x0, d_s_cf_d1
    bl sb_cstr
    ldr x0, [sp, 24]            // mnem
    bl sb_cstr
    adr x0, d_s_cf_d2
    bl sb_cstr
    ldr x0, [sp, 16]            // miss_name
    bl sb_cstr
    adr x0, d_s_cf_d3
    bl sb_cstr
    ldr x0, [x27, kyogre.RG_NAME]
    bl sb_cstr
    mov w0, '\''
    bl sb_ch
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0                  // msg
    ldp x9, x10, [sp], 16
    adr x0, d_s_cf_dcs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cpuf
    ldr x2, [x25, kyogre.SN_FILE]
    ldr x3, [x25, kyogre.SN_LINE]
    mov x5, x10
    adr x6, d_s_cf_dcan
    adr x7, d_s_cf_devs
    bl push_finding
    add sp, sp, 16
    b .crf_snx

    // 2. Transitive direct call/branch check
.crf_trans:
    mov x0, x25
    bl stmt_direct_target_sym
    cmp x0, 0
    b.lt .crf_snx
    bl core.sym_ptr
    mov x9, x0                  // target sym*
    ldr x10, [x9, kyogre.SM_REG_IDX]
    cmp x10, 0
    b.lt .crf_snx
    cmp x10, x20
    b.ge .crf_snx
    cmp x10, x26
    b.eq .crf_snx
    ldr x2, [x23, x10, lsl 3]
    ldr x1, [sp, 88]
    bic x0, x2, x1
    cbz x0, .crf_snx
    stp x9, x10, [sp, -16]!
    bl first_missing_feat_name
    mov x11, x0                 // miss_name
    ldr x0, [sp, 8]
    bl core.reg_ptr
    mov x12, x0                 // treg*
    ldp x9, x10, [sp], 16
    ldr x13, [x9, kyogre.SM_NAME]
    stp x11, x12, [sp, -16]!
    str x13, [sp, -16]!
    bl sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_cf_t1
    bl sb_cstr
    ldr x0, [sp, 16]            // sym_name
    bl sb_cstr
    adr x0, d_s_cf_t2
    bl sb_cstr
    ldr x12, [sp, 40]
    ldr x0, [x12, kyogre.RG_NAME]
    bl sb_cstr
    adr x0, d_s_cf_t3
    bl sb_cstr
    ldr x0, [sp, 32]            // miss_name
    bl sb_cstr
    adr x0, d_s_cf_d3
    bl sb_cstr
    ldr x0, [x27, kyogre.RG_NAME]
    bl sb_cstr
    mov w0, '\''
    bl sb_ch
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    ldr x13, [sp], 16
    add sp, sp, 16
    adr x0, d_s_cf_tcs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cpuf
    ldr x2, [x25, kyogre.SN_FILE]
    ldr x3, [x25, kyogre.SN_LINE]
    mov x5, x13
    adr x6, d_s_cf_tcan
    adr x7, d_s_cf_tevs
    bl push_finding
    add sp, sp, 16

.crf_snx:
    add x24, x24, 1
    b .crf_scan

.crf_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

d_r_cpuf:    byte "cpu-feature-mismatch", 0
d_s_cf_d1:   byte "instruction '", 0
d_s_cf_d2:   byte "' requires CPU feature '", 0
d_s_cf_d3:   byte "', which is not declared in region '", 0
d_s_cf_dcan: byte "move instruction to a region declaring the required feature or add it to `requires=`", 0
d_s_cf_devs: byte "enclosing region has explicit `requires=` without the required CPU extension", 0
d_s_cf_dcs:  byte "correctness (prevents #UD on CPUs without the extension)", 0
d_s_cf_t1:   byte "call/branch to '", 0
d_s_cf_t2:   byte "' (region '", 0
d_s_cf_t3:   byte "') transitively requires CPU feature '", 0
d_s_cf_tcan: byte "guard dispatch outside `requires=` baseline regions, add the feature to `requires=`, or annotate with `// advise:ignore cpu-feature-mismatch`", 0
d_s_cf_tevs: byte "callee region transitively requires a CPU extension absent from caller region's `requires=`", 0
d_s_cf_tcs:  byte "correctness (prevents #UD via unguarded cross-tier call)", 0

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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .czb_ret
    ldr x1, [x19, AC_CFG_CONV]
    cbz x1, .czb_ret
    adr x0, d_r_zbr
    bl is_rule_hidden
    cbnz x0, .czb_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    ldr x22, [x19, AC_SYM2STMT]
    mov x23, 0
.czb_lp:
    cmp x23, x20
    b.ge .czb_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0                 // bs
    ldr x1, [x24, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .czb_nx
    ldr x1, [x24, kyogre.SN_SUGAR]
    cbnz x1, .czb_nx
    ldr x25, [x24, kyogre.SN_ARG1]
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
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .czb_nx
    bl core.stmt_ptr
    mov x27, x0                 // cs_st
    ldr x1, [x27, kyogre.SN_SUGAR]
    cbnz x1, .czb_nx
    ldr x9, [x27, kyogre.SN_ARG1]
    cbz x9, .czb_nx
    ldr x0, [x9, a64_enc.AI_MNEM]
    adr x1, m_cmp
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
    bl eval_pure_i64
    ldp x4, x5, [sp], 16
    cbz x1, .czb_nx
    cbnz x0, .czb_nx            // must be #0
    // Require ALL NZCV dead on exit of b.eq/b.ne
    mov x6, CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, CF_LIVE_F]
    lsr x8, x8, 32              // live_out_f
    tst x8, AF_ALL
    b.ne .czb_nx
    // Resolve branch target & check +/- 1 MiB range
    stp x4, x5, [sp, -16]!
    add x2, x25, a64_enc.AI_OPS
    mov x0, x24
    ldr x1, [x2, a64_enc.AO_E]
    bl resolve_expr_to_label_sym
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
    ldr x7, [x0, kyogre.SN_OFFSET]
    ldr x8, [x27, kyogre.SN_OFFSET]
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
    ldr x0, [x27, kyogre.SN_FILE]
    ldr x1, [x27, kyogre.SN_LINE]
    adr x2, d_r_zbr
    bl is_suppressed_at
    ldp x4, x5, [sp], 16
    cbnz x0, .czb_nx

    // Build message: `cbz/cbnz r, tgt` replaces `cmp r, #0` + `b.eq/b.ne tgt`...
    stp x4, x5, [sp, -16]!
    bl sb_begin
    str x0, [sp, -16]!
    mov w0, '`'
    bl sb_ch
    adr x0, m_cbz
    adr x1, m_cbnz
    cbnz x26, .czb_m1
    mov x0, x1
.czb_m1:
    bl sb_cstr
    mov w0, ' '
    bl sb_ch
    ldp x0, x1, [sp, 16]
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    add x2, x25, a64_enc.AI_OPS
    ldr x0, [x2, a64_enc.AO_E]
    bl sb_target_expr
    adr x0, d_s_zb_m2
    bl sb_cstr
    ldp x0, x1, [sp, 16]
    bl sb_a64_reg
    adr x0, d_s_zb_m3
    bl sb_cstr
    ldr x0, [x25, a64_enc.AI_MNEM]
    bl sb_cstr
    mov w0, ' '
    bl sb_ch
    add x2, x25, a64_enc.AI_OPS
    ldr x0, [x2, a64_enc.AO_E]
    bl sb_target_expr
    adr x0, d_s_zb_m4
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    add sp, sp, 16

    adr x0, s_zb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_zbr
    ldr x2, [x27, kyogre.SN_FILE]
    ldr x3, [x27, kyogre.SN_LINE]
    adr x5, d_s_zb_act
    adr x6, d_s_zb_can
    adr x7, d_s_zb_evs
    bl push_finding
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
    bl is_rule_hidden
    cbnz x0, .cbn_ret
    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    ldr x22, [x19, AC_SYM2STMT]
    ldr x26, [x28, kyogre.ST_ARCH]
    mov x23, 0
.cbn_lp:
    cmp x23, x20
    b.ge .cbn_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0
    ldr x1, [x24, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cbn_nx
    ldr x1, [x24, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .cbn_nx
    ldr x1, [x24, kyogre.SN_SUGAR]
    cbnz x1, .cbn_nx
    ldr x1, [x24, kyogre.SN_SIZE_B]
    cbz x1, .cbn_nx
    mov x2, CF_SIZE
    madd x3, x23, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_UNCOND | CFM_COND
    b.eq .cbn_nx
    ldr x25, [x3, CF_BRTGT]
    cbz x25, .cbn_nx
    cmp x26, kyogre.ARCH_X86
    b.ne .cbn_res
    ldr x5, [x24, kyogre.SN_ARG1]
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
    bl resolve_expr_to_label_sym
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
    ldr x1, [x0, kyogre.SN_KIND]
    cbz x1, .cbn_gnx            // STMT_LABEL
    cmp x1, kyogre.STMT_ANCHOR
    b.ne .cbn_nx
.cbn_gnx:
    add x9, x9, 1
    b .cbn_gap
.cbn_match:
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_b2n
    bl is_suppressed_at
    cbnz x0, .cbn_nx

    bl sb_begin
    str x0, [sp, -16]!
    mov w0, '`'
    bl sb_ch
    ldr x5, [x24, kyogre.SN_ARG1]
    ldr x0, [x5]                // AI_MNEM == XI_MNEM == 0!
    bl sb_cstr
    mov w0, ' '
    bl sb_ch
    mov x0, x25
    bl sb_target_expr
    adr x0, d_s_b2n_m2
    bl sb_cstr
    ldr x0, [x24, kyogre.SN_SIZE_B]
    bl sb_u64
    adr x0, s_b2n_m3
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0

    adr x0, s_b2n_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_b2n
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    adr x5, d_s_b2n_act
    adr x6, d_s_b2n_can
    adr x7, d_s_b2n_evs
    bl push_finding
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
    bl is_rule_hidden
    cbnz x0, .crm_ret
    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x28, kyogre.ST_ARCH]
    mov x22, 0
.crm_lp:
    cmp x22, x20
    b.ge .crm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .crm_nx
    ldr x1, [x23, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .crm_nx
    ldr x24, [x23, kyogre.SN_ARG1]
    cbz x24, .crm_nx
    ldr x0, [x24]               // AI_MNEM == XI_MNEM == 0
    adr x1, m_mov
    bl sys.streq
    cbz x0, .crm_nx
    cmp x21, kyogre.ARCH_AARCH64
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
    ldr x0, [x23, kyogre.SN_FILE]
    ldr x1, [x23, kyogre.SN_LINE]
    adr x2, d_r_rmov
    bl is_suppressed_at
    cbnz x0, .crm_nx

    bl sb_begin
    str x0, [sp, -16]!
    adr x0, s_rm_m1
    bl sb_cstr
    cmp x21, kyogre.ARCH_AARCH64
    b.ne .crm_xnm
    mov x0, x25
    mov x1, x26
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    mov x0, x25
    mov x1, x26
    bl sb_a64_reg
    b .crm_m_tail
.crm_xnm:
    mov x0, x25
    mov x1, x26
    bl x64_reg_name
    str x0, [sp, -16]!
    bl sb_cstr
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_cstr
.crm_m_tail:
    adr x0, d_s_rm_m2
    bl sb_cstr
    ldr x0, [x23, kyogre.SN_SIZE_B]
    bl sb_u64
    adr x0, s_b2n_m3
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0

    adr x0, s_b2n_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_rmov
    ldr x2, [x23, kyogre.SN_FILE]
    ldr x3, [x23, kyogre.SN_LINE]
    adr x5, d_s_rm_act
    adr x6, d_s_rm_can
    adr x7, d_s_rm_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .cma_ret
    ldr x1, [x19, AC_CFG_CONV]
    cbz x1, .cma_ret
    adr x0, d_r_madd
    bl is_rule_hidden
    cbnz x0, .cma_ret
    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.cma_lp:
    cmp x22, x20
    b.ge .cma_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // as
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cma_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .cma_nx
    ldr x24, [x23, kyogre.SN_ARG1]
    cbz x24, .cma_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, m_add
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
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cma_pop_nx
    bl core.stmt_ptr
    mov x25, x0                 // ms
    ldr x1, [x25, kyogre.SN_SUGAR]
    cbnz x1, .cma_pop_nx
    ldr x26, [x25, kyogre.SN_ARG1]
    cbz x26, .cma_pop_nx
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, m_mul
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
    mov x10, CF_SIZE
    madd x11, x22, x10, x21
    ldr x12, [x11, CF_LIVE_R]
    lsr x12, x12, 32            // reg_live_out
    mov x13, 1
    lsl x13, x13, x9
    tst x12, x13
    b.ne .cma_pop_nx
.cma_sup:
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, d_r_madd
    bl is_suppressed_at
    cbnz x0, .cma_pop_nx

    bl sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_ma_m1
    bl sb_cstr
    ldp x0, x1, [sp, 16]        // dst.cls, dst.num
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp, 16]
    add x2, x26, a64_enc.AI_OPS
    ldr x1, [x2, a64_enc.AO_SIZE + a64_enc.AO_B]
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp, 16]
    add x2, x26, a64_enc.AI_OPS
    ldr x1, [x2, 2 * a64_enc.AO_SIZE + a64_enc.AO_B]
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp, 16]
    mov x1, x27
    bl sb_a64_reg
    adr x0, d_s_ma_m2
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    add sp, sp, 32

    adr x0, s_zb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_madd
    ldr x2, [x25, kyogre.SN_FILE]
    ldr x3, [x25, kyogre.SN_LINE]
    adr x5, d_s_ma_act
    adr x6, d_s_ma_can
    adr x7, d_s_ma_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.ne .cxp_ret
    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    ldr x22, [x19, AC_CFG_CONV]
    mov x23, 0
.cxp_lp:
    cmp x23, x20
    b.ge .cxp_ret
    mov x0, x23
    bl core.stmt_ptr
    mov x24, x0                 // st
    ldr x1, [x24, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cxp_nx
    ldr x1, [x24, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .cxp_nx
    ldr x1, [x24, kyogre.SN_SUGAR]
    cbnz x1, .cxp_nx
    ldr x25, [x24, kyogre.SN_ARG1]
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
    adr x1, m_mov
    bl sys.streq
    cbnz x0, .cxp_mov
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, m_cmp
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
    bl eval_pure_u32
    ldp x4, x5, [sp], 16
    cbz x1, .cxp_nx
    mov x27, x0                 // val (0..0xffffffff)

    // 1. zero-idiom if val == 0 and flags dead
    cbnz x27, .cxp_try_simm
    cbz x22, .cxp_try_simm
    mov x6, CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, CF_LIVE_F]
    lsr x8, x8, 32
    tst x8, XF_ALL
    b.ne .cxp_try_simm
    stp x4, x5, [sp, -16]!
    adr x0, d_r_zidiom
    bl is_rule_hidden
    cbnz x0, .cxp_zi_skip
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_zidiom
    bl is_suppressed_at
    cbnz x0, .cxp_zi_skip
    ldp x4, x5, [sp], 16
    // xor r32, r32 is 2B (r0..r7) or 3B (r8..r15)
    cmp x5, 8
    mov x6, 2
    mov x7, 3
    csel x6, x6, x7, lt
    ldr x8, [x24, kyogre.SN_SIZE_B]
    cmp x6, x8
    b.ge .cxp_try_simm
    sub x9, x8, x6              // saved
    stp x5, x9, [sp, -16]!
    bl sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_zi_m1
    bl sb_cstr
    ldr x0, [sp, 16]
    bl x64_reg32_name
    str x0, [sp, -16]!
    bl sb_cstr
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_cstr
    adr x0, d_s_zi_m2
    bl sb_cstr
    ldr x0, [sp, 24]
    bl sb_u64
    adr x0, d_s_bh
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_zi_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_zidiom
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    adr x5, d_s_zi_act
    adr x6, d_s_zi_can
    adr x7, d_s_zi_evs
    bl push_finding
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
    ldr x8, [x24, kyogre.SN_SIZE_B]
    cmp x6, x8
    b.ge .cxp_nx
    sub x9, x8, x6
    stp x5, x9, [sp, -16]!
    adr x0, d_r_simm
    bl is_rule_hidden
    cbnz x0, .cxp_si_pop
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_simm
    bl is_suppressed_at
    cbnz x0, .cxp_si_pop
    bl sb_begin
    str x0, [sp, -16]!
    adr x0, s_rm_m1
    bl sb_cstr
    ldr x0, [sp, 16]
    bl x64_reg32_name
    bl sb_cstr
    adr x0, s_cma
    bl sb_cstr
    mov x0, x27
    bl sb_u64
    adr x0, d_s_si_m2
    bl sb_cstr
    ldr x0, [sp, 24]
    bl sb_u64
    adr x0, d_s_bh
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_si_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_simm
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    adr x5, d_s_si_act
    adr x6, d_s_si_can
    adr x7, d_s_si_evs
    bl push_finding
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
    bl eval_pure_i64
    ldp x4, x5, [sp], 16
    cbz x1, .cxp_nx
    cbnz x0, .cxp_nx            // must be 0
    mov x6, CF_SIZE
    madd x7, x23, x6, x21
    ldr x8, [x7, CF_LIVE_F]
    lsr x8, x8, 32
    tst x8, XF_AF
    b.ne .cxp_nx
    stp x4, x5, [sp, -16]!
    adr x0, d_r_tiz
    bl is_rule_hidden
    cbnz x0, .cxp_si_pop
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_tiz
    bl is_suppressed_at
    cbnz x0, .cxp_si_pop
    bl sb_begin
    str x0, [sp, -16]!
    adr x0, d_s_ti_m1
    bl sb_cstr
    ldp x0, x1, [sp, 16]
    bl x64_reg_name
    str x0, [sp, -16]!
    bl sb_cstr
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_cstr
    adr x0, d_s_ti_m2
    bl sb_cstr
    ldr x0, [sp], 16
    bl sb_end
    mov x4, x0
    add sp, sp, 16
    adr x0, d_s_ti_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_tiz
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    adr x5, d_s_ti_act
    adr x6, d_s_ti_can
    adr x7, d_s_ti_evs
    bl push_finding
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
    ldr x20, [x28, kyogre.ST_STMT_LEN]
.ni_lp:
    cmp x19, x20
    b.ge .ni_none
    mov x0, x19
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.eq .ni_hit
    cbz x1, .ni_nx
    cmp x1, kyogre.STMT_ANCHOR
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.ne .crz_ret
    ldr x1, [x19, AC_CFG_CONV]
    cbz x1, .crz_ret
    adr x0, d_r_rzt
    bl is_rule_hidden
    cbnz x0, .crz_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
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

    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .crz_nx
    ldr x1, [x24, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .crz_nx
    ldr x1, [x23, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .crz_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cmp x1, 2
    b.ne .crz_nx
    ldr x1, [x24, kyogre.SN_SUGAR]
    cmp x1, 2
    b.ne .crz_nx

    // bs must have in_branches == 0 and be a backward conditional branch (jnz/jne)
    add x2, x22, 1
    mov x3, CF_SIZE
    madd x4, x2, x3, x21
    ldr x5, [x4, CF_INBR]
    cbnz x5, .crz_nx
    ldr x5, [x4, CF_META]
    tst x5, CFM_COND
    b.eq .crz_nx
    ldr x5, [x4, CF_SUCC1]
    cmp x5, 0
    b.lt .crz_nx
    cmp x5, x22
    b.ge .crz_nx

    // Check CF|OF|AF dead after bs
    ldr x5, [x4, CF_LIVE_F]
    lsr x5, x5, 32
    mov x6, XF_CF | XF_OF | XF_AF
    tst x5, x6
    b.ne .crz_nx

    // ts must be `test r64, r64` (same GP64 reg)
    ldr x25, [x23, kyogre.SN_ARG1]
    cbz x25, .crz_nx
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, xm_test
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
    ldr x7, [x24, kyogre.SN_ARG1]
    cbz x7, .crz_nx
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, d_xm_jnz
    bl sys.streq
    cbnz x0, .crz_chk_prev
    ldr x7, [x24, kyogre.SN_ARG1]
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, d_xm_jne
    bl sys.streq
    cbz x0, .crz_nx

.crz_chk_prev:
    mov x0, x19
    mov x1, x22
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .crz_nx
    bl core.stmt_ptr
    mov x25, x0                 // ps
    ldr x1, [x25, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .crz_nx
    ldr x27, [x25, kyogre.SN_ARG1]
    cbz x27, .crz_nx
    ldr x0, [x27, x86_enc.XI_MNEM]
    adr x1, m_sub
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

    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_rzt
    bl is_suppressed_at
    cbnz x0, .crz_nx

    // Alias name if available in bs->SN_ARG3[reg], else x64 reg64 name
    mov x0, x26
    bl x64_reg64_name
    mov x27, x0
    ldr x8, [x24, kyogre.SN_ARG3]
    cbz x8, .crz_mk
    ldr x9, [x8, x26, lsl 3]
    cbz x9, .crz_mk
    mov x27, x9
.crz_mk:
    ldr x25, [x23, kyogre.SN_SIZE_B]    // saved bytes (size of `test r, r`)
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_rzt_m1
    bl sb_cstr
    mov x0, x27
    bl sb_cstr
    adr x0, d_s_rzt_m2
    bl sb_cstr
    mov x0, x25
    bl sb_u64
    adr x0, d_s_rzt_m3
    bl sb_cstr
    bl sb_end

    adr x0, d_s_rzt_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_rzt
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_rzt_act
    adr x6, d_s_rzt_can
    adr x7, d_s_rzt_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .cfs_ret
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .cfs_ret
    adr x0, d_r_flgs
    bl is_rule_hidden
    cbnz x0, .cfs_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.cfs_lp:
    cmp x22, x20
    b.ge .cfs_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // bs
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cfs_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cmp x1, 2
    b.ne .cfs_nx
    ldr x24, [x23, kyogre.SN_ARG1]
    cbz x24, .cfs_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, d_m_bne
    bl sys.streq
    cbz x0, .cfs_nx
    // Must be backward conditional branch (from repeat ... until flags.z)
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_SUCC1]
    cmp x4, 0
    b.lt .cfs_nx
    cmp x4, x22
    b.ge .cfs_nx

    mov x0, x19
    mov x1, x22
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cfs_nx
    bl core.stmt_ptr
    mov x25, x0                 // ps
    ldr x26, [x25, kyogre.SN_ARG1]
    cbz x26, .cfs_nx
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, m_sub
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

    ldr x0, [x23, kyogre.SN_FILE]
    ldr x1, [x23, kyogre.SN_LINE]
    adr x2, d_r_flgs
    bl is_suppressed_at
    cbnz x0, .cfs_nx

    // Resolve authored alias name from bs->SN_ARG3[rnum], else `x<rnum>`
    mov x25, 0
    ldr x8, [x23, kyogre.SN_ARG3]
    cbz x8, .cfs_mk
    ldr x25, [x8, x27, lsl 3]
.cfs_mk:
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_fs_m1
    bl sb_cstr
    cbz x25, .cfs_reg_fb
    mov x0, x25
    bl sb_cstr
    b .cfs_m2
.cfs_reg_fb:
    mov w0, 'x'
    bl sb_ch
    mov x0, x27
    bl sb_u64
.cfs_m2:
    adr x0, d_s_fs_m2
    bl sb_cstr
    bl sb_end

    adr x0, d_s_fs_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_flgs
    ldr x2, [x23, kyogre.SN_FILE]
    ldr x3, [x23, kyogre.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_fs_act
    adr x6, d_s_fs_can
    adr x7, d_s_fs_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.ne .caa_ret
    ldr x1, [x19, AC_CFG_CONV]
    cbz x1, .caa_ret
    adr x0, d_r_aa
    bl is_rule_hidden
    cbnz x0, .caa_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.caa_lp:
    cmp x22, x20
    b.ge .caa_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st2
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .caa_nx
    ldr x1, [x23, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .caa_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .caa_nx
    // All RFLAGS must be dead after st2
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_LIVE_F]
    lsr x4, x4, 32
    tst x4, XF_ALL
    b.ne .caa_nx

    ldr x24, [x23, kyogre.SN_ARG1]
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
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .caa_nx
    bl core.stmt_ptr
    mov x26, x0                 // st1
    ldr x1, [x26, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .caa_nx
    ldr x1, [x26, kyogre.SN_SUGAR]
    cbnz x1, .caa_nx
    ldr x7, [x26, kyogre.SN_ARG1]
    cbz x7, .caa_nx
    ldr x0, [x7, x86_enc.XI_MNEM]
    adr x1, m_mov
    bl sys.streq
    cbz x0, .caa_nx
    ldr x7, [x26, kyogre.SN_ARG1]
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
    adr x1, m_add
    bl sys.streq
    cbnz x0, .caa_is_add
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, m_sub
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
    bl eval_pure_i64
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
    bl eval_pure_i64
    cbz x1, .caa_nx
    b .caa_imm_chk
.caa_is_sub:
    cmp x9, x86_enc.XOP_IMM
    b.ne .caa_nx
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl eval_pure_i64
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
    ldr x6, [x26, kyogre.SN_SIZE_B]
    ldr x7, [x23, kyogre.SN_SIZE_B]
    add x6, x6, x7
    cmp x3, x6
    b.ge .caa_nx
    sub x8, x6, x3              // saved
    str x8, [sp, 104]
    ldr x0, [x26, kyogre.SN_FILE]
    ldr x1, [x26, kyogre.SN_LINE]
    adr x2, d_r_aa
    bl is_suppressed_at
    cbnz x0, .caa_nx
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_aa_m1
    bl sb_cstr
    mov x0, x25
    bl x64_reg64_name
    bl sb_cstr
    adr x0, d_s_aa_lb
    bl sb_cstr
    mov x0, x27
    bl x64_reg64_name
    bl sb_cstr
    ldr x9, [sp, 96]
    cmp x9, 0
    b.lt .caa_neg
    adr x0, d_s_aa_pl
    bl sb_cstr
    mov x0, x9
    bl sb_u64
    b .caa_im_end
.caa_neg:
    adr x0, d_s_aa_mn
    bl sb_cstr
    neg x0, x9
    bl sb_u64
.caa_im_end:
    adr x0, d_s_aa_m2
    bl sb_cstr
    ldr x0, [sp, 104]
    bl sb_u64
    adr x0, d_s_rzt_m3
    bl sb_cstr
    bl sb_end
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
    ldr x6, [x26, kyogre.SN_SIZE_B]
    ldr x7, [x23, kyogre.SN_SIZE_B]
    add x6, x6, x7
    cmp x3, x6
    b.ge .caa_nx
    sub x8, x6, x3
    str x8, [sp, 104]
    str x9, [sp, 96]
    ldr x0, [x26, kyogre.SN_FILE]
    ldr x1, [x26, kyogre.SN_LINE]
    adr x2, d_r_aa
    bl is_suppressed_at
    cbnz x0, .caa_nx
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_aa_m1
    bl sb_cstr
    mov x0, x25
    bl x64_reg64_name
    bl sb_cstr
    adr x0, d_s_aa_lb
    bl sb_cstr
    mov x0, x27
    bl x64_reg64_name
    bl sb_cstr
    adr x0, d_s_aa_pl
    bl sb_cstr
    ldr x0, [sp, 96]
    bl x64_reg64_name
    bl sb_cstr
    adr x0, d_s_aa_m2
    bl sb_cstr
    ldr x0, [sp, 104]
    bl sb_u64
    adr x0, d_s_rzt_m3
    bl sb_cstr
    bl sb_end

.caa_push:
    adr x0, d_s_aa_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_aa
    ldr x2, [x26, kyogre.SN_FILE]
    ldr x3, [x26, kyogre.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_aa_act
    adr x6, d_s_aa_can
    adr x7, d_s_aa_evs
    bl push_finding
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
    ldr x1, [x19, AC_CFG_CONV]
    cbz x1, .ccm_ret
    adr x0, d_r_cmat
    bl is_rule_hidden
    cbnz x0, .ccm_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .ccm_x86

    // ---- AArch64: movz + movk... that fits single 4-byte `mov` ----
    mov x22, 0
.ccm_a_lp:
    cmp x22, x20
    b.ge .ccm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st0
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .ccm_a_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .ccm_a_nx
    ldr x24, [x23, kyogre.SN_ARG1]
    cbz x24, .ccm_a_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, d_m_movz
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
    bl eval_pure_u32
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
    bl eval_pure_u32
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
    bl find_single_entry_prev_insn
    cmp x0, x26
    b.ne .ccm_a_kdone
    ldr x0, [sp, 104]
    bl core.stmt_ptr
    str x0, [sp, 112]           // stn
    ldr x1, [x0, kyogre.SN_SUGAR]
    cbnz x1, .ccm_a_kdone
    ldr x2, [x0, kyogre.SN_ARG1]
    cbz x2, .ccm_a_kdone
    str x2, [sp, 120]           // insn
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, d_m_movk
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
    bl eval_pure_u32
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
    bl eval_pure_u32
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
    ldr x0, [x23, kyogre.SN_FILE]
    ldr x1, [x23, kyogre.SN_LINE]
    adr x2, d_r_cmat
    bl is_suppressed_at
    cbnz x0, .ccm_a_adv

    sub x27, x27, 1             // insns_saved
    bl sb_begin
    str x0, [sp, 104]
    adr x0, s_rm_m1             // "`mov "
    bl sb_cstr
    ldp x0, x1, [sp, 88]
    bl sb_a64_reg
    adr x0, d_s_cm_hx
    bl sb_cstr
    mov x0, x25
    bl sb_u64
    adr x0, d_s_cm_a2
    bl sb_cstr
    mov x0, x27
    bl sb_u64
    adr x0, d_s_cm_a3
    bl sb_cstr
    lsl x0, x27, 2
    bl sb_u64
    adr x0, d_s_rzt_m3
    bl sb_cstr
    bl sb_end

    adr x0, d_s_cm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cmat
    ldr x2, [x23, kyogre.SN_FILE]
    ldr x3, [x23, kyogre.SN_LINE]
    ldr x4, [sp, 104 + 16]
    adr x5, d_s_cm_aact
    adr x6, d_s_cm_acan
    adr x7, d_s_cm_aevs
    bl push_finding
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
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .ccm_x_nx
    ldr x1, [x23, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .ccm_x_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .ccm_x_nx
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_LIVE_F]
    lsr x4, x4, 32
    tst x4, XF_ALL
    b.ne .ccm_x_nx
    ldr x24, [x23, kyogre.SN_ARG1]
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
    adr x1, m_add
    bl sys.streq
    mov x25, 0
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, m_sub
    bl sys.streq
    mov x25, 1
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, d_xm_or
    bl sys.streq
    mov x25, 2
    cbnz x0, .ccm_x_prev
    ldr x0, [x24, x86_enc.XI_MNEM]
    adr x1, d_xm_xor
    bl sys.streq
    mov x25, 3
    cbz x0, .ccm_x_nx
.ccm_x_prev:
    mov x0, x19
    mov x1, x22
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .ccm_x_nx
    bl core.stmt_ptr
    mov x26, x0                 // st1
    ldr x1, [x26, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .ccm_x_nx
    ldr x1, [x26, kyogre.SN_SUGAR]
    cbnz x1, .ccm_x_nx
    ldr x27, [x26, kyogre.SN_ARG1]
    cbz x27, .ccm_x_nx
    ldr x0, [x27, x86_enc.XI_MNEM]
    adr x1, m_mov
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
    bl eval_pure_i64
    cbz x1, .ccm_x_nx
    str x0, [sp, 104]           // k1
    add x6, x24, x86_enc.XI_OPS
    mov x0, x23
    ldr x1, [x6, x86_enc.XO_SIZE + x86_enc.XO_BASE_CLS]
    bl eval_pure_i64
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
    ldr x5, [x26, kyogre.SN_SIZE_B]
    ldr x6, [x23, kyogre.SN_SIZE_B]
    add x5, x5, x6
    cmp x3, x5
    b.ge .ccm_x_nx
    sub x9, x5, x3
    str x9, [sp, 112]
    ldr x0, [x26, kyogre.SN_FILE]
    ldr x1, [x26, kyogre.SN_LINE]
    adr x2, d_r_cmat
    bl is_suppressed_at
    cbnz x0, .ccm_x_nx
    bl sb_begin
    str x0, [sp, 104]
    adr x0, d_s_cm_x1
    bl sb_cstr
    ldr x0, [sp, 96]
    ldr x11, [sp, 120]
    cbnz x11, .ccm_x_r64n
    bl x64_reg32_name
    b .ccm_x_rn
.ccm_x_r64n:
    bl x64_reg64_name
.ccm_x_rn:
    bl sb_cstr
    adr x0, d_s_cm_x2
    bl sb_cstr
    ldr x0, [sp, 112]
    bl sb_u64
    adr x0, d_s_rzt_m3
    bl sb_cstr
    bl sb_end

    adr x0, d_s_cm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_cmat
    ldr x2, [x26, kyogre.SN_FILE]
    ldr x3, [x26, kyogre.SN_LINE]
    ldr x4, [sp, 104 + 16]
    adr x5, d_s_cm_xact
    adr x6, d_s_cm_xcan
    adr x7, d_s_cm_xevs
    bl push_finding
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
    bl is_rule_hidden
    cbnz x0, .cdm_ret
    ldr x20, [x28, kyogre.ST_MARMS]
    cbz x20, .cdm_ret
    ldr x21, [x28, kyogre.ST_MARM_LEN]
    mov x22, 0
.cdm_lp:
    cmp x22, x21
    b.ge .cdm_ret
    lsl x1, x22, 6
    add x23, x20, x1            // MatchArmMeta*
    ldr x0, [x23, kyogre.MAM_FILE]
    ldr x1, [x23, kyogre.MAM_LINE]
    adr x2, d_r_dmd
    bl is_suppressed_at
    cbnz x0, .cdm_nx

    // Check [body_start, body_end) has NO labels/data and EXACTLY 1 direct jump
    ldr x24, [x23, kyogre.MAM_BODY_START]
    ldr x25, [x23, kyogre.MAM_BODY_END]
    mov x26, 0                  // insn_count
    mov x27, 0                  // body_idx
.cdm_blp:
    cmp x24, x25
    b.ge .cdm_bdone
    mov x0, x24
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.eq .cdm_binsn
    cmp x1, kyogre.STMT_ANCHOR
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
    ldr x25, [x24, kyogre.SN_ARG1]
    cbz x25, .cdm_nx
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.eq .cdm_a64
    // x86: jmp <imm>
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, xm_jmp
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
    adr x1, m_b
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
    ldr x1, [x26, kyogre.EX_KIND]
    cmp x1, kyogre.EXPR_SYM
    b.eq .cdm_eval
    cmp x1, kyogre.EXPR_LOCAL
    b.eq .cdm_eval
    cmp x1, kyogre.EXPR_QUAL
    b.ne .cdm_nx
.cdm_eval:
    // Resolve target label to concrete address (reject unresolved/extern)
    mov x0, x24
    mov x1, x26
    bl resolve_expr_to_label_sym
    cmp x0, 0
    b.lt .cdm_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_ADDR_DEF]
    cbz x1, .cdm_nx
    ldr x25, [x0, kyogre.SM_ADDR]       // target_addr

    // Compute orig_bytes across [cmp_start, span_end]
    ldr x6, [x23, kyogre.MAM_CMP_START]
    ldr x7, [x23, kyogre.MAM_HAS_EXIT]
    ldr x8, [x23, kyogre.MAM_EXIT_IDX]
    ldr x9, [x23, kyogre.MAM_BODY_END]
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
    ldr x1, [x0, kyogre.SN_SIZE_B]
    ldr x11, [sp, 16]
    ldp x8, x10, [sp], 32
    add x10, x10, x1
    add x11, x11, 1
    b .cdm_orig_lp
.cdm_orig_done:
    str x10, [sp, 96]                   // orig_bytes

    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .cdm_chk_x86

    // AArch64: verify every conditional branch in [cmp_start, body_start) reaches target_addr within +-1 MiB
    ldr x11, [x23, kyogre.MAM_CMP_START]
    ldr x12, [x23, kyogre.MAM_BODY_START]
.cdm_a_lp:
    cmp x11, x12
    b.ge .cdm_a_sz
    stp x11, x12, [sp, -16]!
    mov x0, x11
    bl core.stmt_ptr
    mov x27, x0
    ldr x1, [x27, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cdm_a_nx
    ldr x2, [x27, kyogre.SN_ARG1]
    cbz x2, .cdm_a_nx
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, m_cbz
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, kyogre.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, m_cbnz
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, kyogre.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, d_m_beq
    bl sys.streq
    cbnz x0, .cdm_a_rng
    ldr x2, [x27, kyogre.SN_ARG1]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, d_m_bne
    bl sys.streq
    cbz x0, .cdm_a_nx
.cdm_a_rng:
    ldr x3, [x28, kyogre.ST_ORG]
    ldr x4, [x27, kyogre.SN_OFFSET]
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
    ldr x1, [x23, kyogre.MAM_HAS_EXIT]
    add x1, x1, 1
    lsl x1, x1, 2                       // insns_saved * 4
    ldr x10, [sp, 96]
    cmp x10, x1
    b.le .cdm_nx
    b .cdm_emit

.cdm_chk_x86:
    // x86-64: measure cand_bytes across [cmp_start, body_start) (2B rel8 vs 6B rel32 per jz/jnz)
    ldr x0, [x23, kyogre.MAM_CMP_START]
    bl core.stmt_ptr
    ldr x3, [x28, kyogre.ST_ORG]
    ldr x4, [x0, kyogre.SN_OFFSET]
    add x3, x3, x4                      // base_addr
    str x3, [sp, 104]
    mov x13, 0                          // cand_bytes
    ldr x11, [x23, kyogre.MAM_CMP_START]
    ldr x12, [x23, kyogre.MAM_BODY_START]
.cdm_x_lp:
    cmp x11, x12
    b.ge .cdm_x_done
    stp x11, x12, [sp, -32]!
    str x13, [sp, 16]
    mov x0, x11
    bl core.stmt_ptr
    mov x27, x0
    ldr x1, [x27, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cdm_x_nins
    ldr x2, [x27, kyogre.SN_ARG1]
    cbz x2, .cdm_x_addsz
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jnz
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, kyogre.SN_ARG1]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jz
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, kyogre.SN_ARG1]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, d_xm_jne
    bl sys.streq
    cbnz x0, .cdm_x_jcc
    ldr x2, [x27, kyogre.SN_ARG1]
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
    ldr x1, [x27, kyogre.SN_SIZE_B]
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
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_dm_m1
    bl sb_cstr
    mov x0, x26
    bl sb_target_expr
    adr x0, d_s_dm_m2
    bl sb_cstr
    ldr x1, [x23, kyogre.MAM_HAS_EXIT]
    add x0, x1, 1
    bl sb_u64
    adr x0, d_s_dm_m3
    bl sb_cstr
    bl sb_end

    adr x0, d_s_dm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_dmd
    ldr x2, [x23, kyogre.MAM_FILE]
    ldr x3, [x23, kyogre.MAM_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_dm_act
    adr x6, d_s_dm_can
    adr x7, d_s_dm_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .cpm_ret
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .cpm_ret
    adr x0, d_r_pmem
    bl is_rule_hidden
    cbnz x0, .cpm_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    mov x22, 0
.cpm_lp:
    cmp x22, x20
    b.ge .cpm_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // s2
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cpm_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .cpm_nx
    ldr x24, [x23, kyogre.SN_ARG1]
    cbz x24, .cpm_nx
    ldr x1, [x24, a64_enc.AI_NOPS]
    cmp x1, 2
    b.ne .cpm_nx
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, m_ldr
    bl sys.streq
    mov x25, 1                  // is_ldr = 1
    cbnz x0, .cpm_op2
    ldr x0, [x24, a64_enc.AI_MNEM]
    adr x1, m_str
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
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cpm_nx
    bl core.stmt_ptr
    mov x26, x0                 // s1
    ldr x1, [x26, kyogre.SN_SUGAR]
    cbnz x1, .cpm_nx
    ldr x27, [x26, kyogre.SN_ARG1]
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
    bl eval_pure_i64
    cbz x1, .cpm_nx
.cpm_o1ok:
    str x0, [sp, 120]           // off1
    add x7, x24, a64_enc.AI_OPS
    mov x0, 0
    ldr x1, [x7, a64_enc.AO_SIZE + a64_enc.AO_E]
    cbz x1, .cpm_o2ok
    mov x0, x23
    bl eval_pure_i64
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

    ldr x0, [x26, kyogre.SN_FILE]
    ldr x1, [x26, kyogre.SN_LINE]
    adr x2, d_r_pmem
    bl is_suppressed_at
    cbnz x0, .cpm_nx

    bl sb_begin
    str x0, [sp, 128]
    adr x0, d_s_pm_m1
    bl sb_cstr
    adr x0, m_ldp
    adr x1, m_stp
    cbnz x25, .cpm_mn
    mov x0, x1
.cpm_mn:
    bl sb_cstr
    mov w0, ' '
    bl sb_ch
    ldp x0, x1, [sp, 88]
    bl sb_a64_reg
    adr x0, s_cma
    bl sb_cstr
    ldr x0, [sp, 88]
    ldr x1, [sp, 104]
    bl sb_a64_reg
    adr x0, d_s_pm_m2
    bl sb_cstr
    bl sb_end

    adr x0, d_s_pm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_pmem
    ldr x2, [x26, kyogre.SN_FILE]
    ldr x3, [x26, kyogre.SN_LINE]
    ldr x4, [sp, 128 + 16]
    adr x5, d_s_pm_act
    adr x6, d_s_pm_can
    adr x7, d_s_pm_evs
    bl push_finding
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
    adr x1, m_ldr
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, m_str
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, m_ldrb
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, m_strb
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, m_ldrh
    bl sys.streq
    cbnz x0, .bm_yes
    mov x0, x19
    adr x1, m_strh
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
    adr x1, m_add
    bl sys.streq
    mov x21, 0                  // is_sub = 0
    cbnz x0, .ebb_ops
    ldr x0, [x20, a64_enc.AI_MNEM]
    adr x1, m_sub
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
    bl eval_pure_i64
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.ne .cim_ret
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .cim_ret
    adr x0, d_r_imem
    bl is_rule_hidden
    cbnz x0, .cim_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    mov x22, 0
.cim_lp:
    cmp x22, x20
    b.ge .cim_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // s2
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cim_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .cim_nx
    mov x0, x19
    mov x1, x22
    bl find_single_entry_prev_insn
    cmp x0, 0
    b.lt .cim_nx
    bl core.stmt_ptr
    mov x24, x0                 // s1
    ldr x1, [x24, kyogre.SN_SUGAR]
    cbnz x1, .cim_nx
    ldr x25, [x24, kyogre.SN_ARG1]  // ins1
    ldr x26, [x23, kyogre.SN_ARG1]  // ins2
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
    bl eval_pure_i64
    cbz x1, .cim_nx
    cbnz x0, .cim_nx            // offset must be 0

.cim_emit:
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, d_r_imem
    bl is_suppressed_at
    cbnz x0, .cim_nx

    bl sb_begin
    str x0, [sp, 120]
    adr x0, d_s_im_m1
    bl sb_cstr
    ldr x6, [sp, 112]
    ldr x0, [x6, a64_enc.AI_MNEM]
    bl sb_cstr
    adr x0, d_s_im_m2
    bl sb_cstr
    bl sb_end

    adr x0, d_s_pm_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_imem
    ldr x2, [x24, kyogre.SN_FILE]
    ldr x3, [x24, kyogre.SN_LINE]
    ldr x4, [sp, 120 + 16]
    adr x5, d_s_im_act
    adr x6, d_s_im_can
    adr x7, d_s_im_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .ctc_ret
    adr x0, d_r_tcall
    bl is_rule_hidden
    cbnz x0, .ctc_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 1
.ctc_lp:
    cmp x22, x20
    b.ge .ctc_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // rs (ret)
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .ctc_nx
    ldr x1, [x23, kyogre.SN_SUGAR]
    cbnz x1, .ctc_nx
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_RET
    b.eq .ctc_nx
    ldr x4, [x3, CF_INBR]
    cbnz x4, .ctc_nx

    // Walk backward across anchors/private labels to find immediately preceding insn
    mov x24, x22
.ctc_bk:
    cbz x24, .ctc_nx
    sub x24, x24, 1
    mov x0, x24
    bl core.stmt_ptr
    mov x25, x0
    ldr x1, [x25, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_ANCHOR
    b.eq .ctc_bk
    cmp x1, kyogre.STMT_INSN
    b.eq .ctc_gotp
    cbnz x1, .ctc_nx            // not STMT_LABEL
    ldr x0, [x25, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .ctc_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_PRIVATE_LABEL
    b.ne .ctc_nx
    mov x2, CF_SIZE
    madd x3, x24, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .ctc_nx
    b .ctc_bk

.ctc_gotp:
    ldr x1, [x25, kyogre.SN_SUGAR]
    cbnz x1, .ctc_nx
    mov x2, CF_SIZE
    madd x3, x24, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_CALL
    b.eq .ctc_nx
    ldr x26, [x3, CF_BRTGT]
    cbz x26, .ctc_nx

    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, d_r_tcall
    bl is_suppressed_at
    cbnz x0, .ctc_nx

    bl sb_begin
    str x0, [sp, 88]
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.eq .ctc_xmsg
    adr x0, d_s_tc_a1
    bl sb_cstr
    mov x0, x26
    bl sb_target_expr
    adr x0, d_s_tc_a2
    bl sb_cstr
    mov x0, x26
    bl sb_target_expr
    adr x0, d_s_tc_a3
    bl sb_cstr
    b .ctc_mdone
.ctc_xmsg:
    adr x0, d_s_tc_x1
    bl sb_cstr
    mov x0, x26
    bl sb_target_expr
    adr x0, d_s_tc_x2
    bl sb_cstr
    mov x0, x26
    bl sb_target_expr
    adr x0, d_s_tc_x3
    bl sb_cstr
.ctc_mdone:
    bl sb_end

    adr x0, d_s_tc_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_tcall
    ldr x2, [x25, kyogre.SN_FILE]
    ldr x3, [x25, kyogre.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_tc_act
    adr x6, d_s_tc_can
    adr x7, d_s_tc_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .clf_ret
    adr x0, d_r_lfr
    bl is_rule_hidden
    cbnz x0, .clf_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.clf_lp:
    cmp x22, x20
    b.ge .clf_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cbnz x1, .clf_nx            // must be STMT_LABEL (0)
    ldr x0, [x0, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_LABEL
    b.ne .clf_nx
    ldr x23, [x0, kyogre.SM_NAME]   // fn_name

    add x0, x22, 1
    bl next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x24, x0                 // first idx
    bl core.stmt_ptr
    mov x25, x0                 // f0
    ldr x1, [x25, kyogre.SN_BITS]
    cmp x1, 64
    b.ne .clf_nx
    ldr x1, [x25, kyogre.SN_SUGAR]
    cbnz x1, .clf_nx
    ldr x26, [x25, kyogre.SN_ARG1]
    cbz x26, .clf_nx

    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.eq .clf_x86

    // ---- AArch64: stp x29, x30, [sp, #-N]! ... ldp x29, x30, [sp], #N; ret ----
    ldr x0, [x26, a64_enc.AI_MNEM]
    adr x1, m_stp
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
    bl eval_pure_i64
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
    bl next_insn_idx
    cmp x0, 0
    b.lt .clf_a_scan
    str x0, [sp, 104]
    mov x1, x0
    mov x0, x19
    bl find_single_entry_prev_insn
    cmp x0, x24
    b.ne .clf_a_scan
    ldr x0, [sp, 104]
    bl core.stmt_ptr
    ldr x2, [x0, kyogre.SN_ARG1]
    cbz x2, .clf_a_scan
    str x2, [sp, 112]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, m_mov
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
    ldr x1, [x26, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_ANCHOR
    b.eq .clf_a_snx
    cbnz x1, .clf_a_isn
    ldr x0, [x26, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cbz x1, .clf_nx
    b .clf_a_snx
.clf_a_isn:
    cmp x1, kyogre.STMT_INSN
    b.ne .clf_nx
    ldr x2, [x26, kyogre.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, a64_enc.AI_MNEM]
    adr x1, m_ldp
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
    bl eval_pure_i64
    cbz x1, .clf_nx
    ldr x3, [sp, 88]
    cmp x0, x3
    b.ne .clf_nx
    add x0, x27, 1
    bl next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x3, CF_SIZE
    madd x4, x0, x3, x21
    ldr x5, [x4, CF_META]
    tst x5, CFM_RET
    b.eq .clf_nx
    mov x1, x0
    mov x0, x19
    bl find_single_entry_prev_insn
    cmp x0, x27
    b.ne .clf_nx
    b .clf_emit_a
.clf_a_body:
    mov x3, CF_SIZE
    madd x4, x27, x3, x21
    ldr x5, [x4, CF_META]
    mov x6, CFM_ESCAPES | CFM_CALL | CFM_RET
    tst x5, x6
    b.ne .clf_nx
    ldr x5, [x4, CF_RREGS]
    ldr x6, [x4, CF_WREGS]
    orr x5, x5, x6
    movi x7, (1 << 29) | (1 << 30) | (1 << 31)
    tst x5, x7
    b.ne .clf_nx
.clf_a_snx:
    add x27, x27, 1
    b .clf_a_lp

.clf_emit_a:
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, d_r_lfr
    bl is_suppressed_at
    cbnz x0, .clf_nx
    bl sb_begin
    str x0, [sp, 120]
    adr x0, d_s_lf_m1
    bl sb_cstr
    mov x0, x23
    bl sb_cstr
    adr x0, d_s_lf_a2
    bl sb_cstr
    ldr x0, [sp, 96]
    bl sb_u64
    adr x0, d_s_lf_a3
    bl sb_cstr
    bl sb_end
    b .clf_push

    // ---- x86-64: push rbp; mov rbp, rsp ... pop rbp; ret ----
.clf_x86:
    ldr x0, [x26, x86_enc.XI_MNEM]
    adr x1, xm_push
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
    bl next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x27, x0                 // second idx
    mov x1, x0
    mov x0, x19
    bl find_single_entry_prev_insn
    cmp x0, x24
    b.ne .clf_nx
    mov x0, x27
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_SUGAR]
    cbnz x1, .clf_nx
    ldr x2, [x0, kyogre.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, m_mov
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
    ldr x1, [x26, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_ANCHOR
    b.eq .clf_x_snx
    cbnz x1, .clf_x_isn
    ldr x0, [x26, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .clf_nx
    bl core.sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cbz x1, .clf_nx
    b .clf_x_snx
.clf_x_isn:
    cmp x1, kyogre.STMT_INSN
    b.ne .clf_nx
    ldr x2, [x26, kyogre.SN_ARG1]
    cbz x2, .clf_nx
    str x2, [sp, 112]
    ldr x0, [x2, x86_enc.XI_MNEM]
    adr x1, xm_pop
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
    bl next_insn_idx
    cmp x0, 0
    b.lt .clf_nx
    mov x3, CF_SIZE
    madd x4, x0, x3, x21
    ldr x5, [x4, CF_META]
    tst x5, CFM_RET
    b.eq .clf_nx
    mov x1, x0
    mov x0, x19
    bl find_single_entry_prev_insn
    cmp x0, x27
    b.ne .clf_nx
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, d_r_lfr
    bl is_suppressed_at
    cbnz x0, .clf_nx
    bl sb_begin
    str x0, [sp, 120]
    adr x0, d_s_lf_m1
    bl sb_cstr
    mov x0, x23
    bl sb_cstr
    adr x0, d_s_lf_x2
    bl sb_cstr
    bl sb_end
    b .clf_push
.clf_x_body:
    mov x3, CF_SIZE
    madd x4, x27, x3, x21
    ldr x5, [x4, CF_META]
    mov x6, CFM_ESCAPES | CFM_CALL | CFM_RET
    tst x5, x6
    b.ne .clf_nx
    ldr x5, [x4, CF_RREGS]
    ldr x6, [x4, CF_WREGS]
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
    ldr x2, [x25, kyogre.SN_FILE]
    ldr x3, [x25, kyogre.SN_LINE]
    ldr x4, [sp, 120 + 16]
    adr x5, d_s_lf_act
    adr x6, d_s_lf_can
    adr x7, d_s_lf_evs
    bl push_finding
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
    ldr x19, [x0, AC_CFG]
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
    ldr x5, [x0, kyogre.SN_KIND]
    cbz x5, .slr_nx             // STMT_LABEL
    cmp x5, kyogre.STMT_ANCHOR
    b.eq .slr_nx
    cmp x5, kyogre.STMT_INSN
    b.ne .slr_no
    add x24, x24, 1
    cmp x24, x22
    b.gt .slr_no
    mov x6, CF_SIZE
    madd x7, x20, x6, x19
    ldr x8, [x7, CF_META]
    mov x9, CFM_ESCAPES | CFM_CALL | CFM_RET
    tst x8, x9
    b.ne .slr_no
    cmp x20, x21
    b.hs .slr_nx
    cbnz x23, .slr_nx
    mov x9, CFM_UNCOND | CFM_COND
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
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .clb_ret
    adr x0, d_r_lbe
    bl is_rule_hidden
    cbnz x0, .clb_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.clb_lp:
    cmp x22, x20
    b.ge .clb_ret
    mov x0, x22
    bl core.stmt_ptr
    mov x23, x0                 // st
    ldr x1, [x23, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .clb_nx
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_UNCOND
    b.eq .clb_nx
    ldr x24, [x3, CF_SUCC0]     // head
    cmp x24, 0
    b.lt .clb_nx
    cmp x24, x22
    b.ge .clb_nx

    mov x0, x24
    bl next_insn_idx
    cmp x0, 0
    b.lt .clb_nx
    cmp x0, x22
    b.ge .clb_nx
    mov x25, x0                 // h0
    mov x2, CF_SIZE
    madd x3, x25, x2, x21
    ldr x4, [x3, CF_META]
    mov x26, x25                // br
    tst x4, CFM_COND
    b.ne .clb_chk_exit
    add x0, x25, 1
    bl next_insn_idx
    cmp x0, 0
    b.lt .clb_nx
    cmp x0, x22
    b.ge .clb_nx
    mov x26, x0
    mov x2, CF_SIZE
    madd x3, x26, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_COND
    b.eq .clb_nx
.clb_chk_exit:
    mov x2, CF_SIZE
    madd x3, x26, x2, x21
    ldr x4, [x3, CF_SUCC1]      // exit_tgt
    cmp x4, x22
    b.le .clb_nx

    ldr x0, [x23, kyogre.SN_FILE]
    ldr x1, [x23, kyogre.SN_LINE]
    adr x2, d_r_lbe
    bl is_suppressed_at
    cbnz x0, .clb_nx

    mov x0, x25
    bl core.stmt_ptr
    ldr x27, [x0, kyogre.SN_LINE] // hdr_line
    bl sb_begin
    str x0, [sp, 88]
    adr x0, d_s_lb_m1
    bl sb_cstr
    mov x0, x27
    bl sb_u64
    adr x0, d_s_lb_m2
    bl sb_cstr
    bl sb_end

    adr x0, d_s_lb_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_lbe
    ldr x2, [x23, kyogre.SN_FILE]
    ldr x3, [x23, kyogre.SN_LINE]
    ldr x4, [sp, 88 + 16]
    adr x5, d_s_lb_act
    adr x6, d_s_lb_can
    adr x7, d_s_lb_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .cac_ret
    adr x0, d_r_acc
    bl is_rule_hidden
    cbnz x0, .cac_ret

    mov x0, 32 * 8 * 3
    bl sys.alloc
    str x0, [sp, 88]
    add x1, x0, 32 * 8
    str x1, [sp, 96]
    add x1, x1, 32 * 8
    str x1, [sp, 104]

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.cac_lp:
    cmp x22, x20
    b.ge .cac_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cac_nx
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_META]
    mov x23, -1                 // head
    tst x4, CFM_COND
    b.eq .cac_try_u
    ldr x5, [x3, CF_SUCC1]
    cmp x5, 0
    b.lt .cac_try_u
    cmp x5, x22
    b.ge .cac_try_u
    mov x23, x5
    b .cac_got_h
.cac_try_u:
    tst x4, CFM_UNCOND
    b.eq .cac_nx
    ldr x5, [x3, CF_SUCC0]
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
    ldr x1, [x25, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cac_knx
    ldr x26, [x25, kyogre.SN_ARG1]
    cbz x26, .cac_knx

    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.eq .cac_x86_k

    // AArch64: add/eor/orr/and xR, xR, xSrc (3 ops)
    ldr x27, [x26, a64_enc.AI_MNEM]
    mov x0, x27
    adr x1, m_add
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, d_m_eor
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, d_m_orr
    bl sys.streq
    cbnz x0, .cac_a_okm
    mov x0, x27
    adr x1, m_and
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
    adr x1, m_add
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, d_xm_xor
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, d_xm_or
    bl sys.streq
    cbnz x0, .cac_x_okm
    mov x0, x27
    adr x1, m_and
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
    mov x2, CF_SIZE
    madd x3, x24, x2, x21
    ldr x10, [x3, CF_WREGS]
    ldr x11, [sp, 112]
    orr x11, x11, x10
    // Also mark x86 ops[0] reg dest for non-cmp/test/push ops (e.g. xor/sub/inc/dec)
    ldr x1, [x28, kyogre.ST_ARCH]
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
    adr x1, m_cmp
    bl sys.streq
    cbnz x0, .cac_k_clob_xrst
    mov x0, x27
    adr x1, xm_test
    bl sys.streq
    cbnz x0, .cac_k_clob_xrst
    mov x0, x27
    adr x1, xm_push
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
    adr x1, d_m_movk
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
    ldr x1, [x28, kyogre.ST_ARCH]
    mov x24, 31
    mov x2, 16
    cmp x1, kyogre.ARCH_X86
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
    ldr x0, [x27, kyogre.SN_FILE]
    ldr x1, [x27, kyogre.SN_LINE]
    adr x2, d_r_acc
    bl is_suppressed_at
    cbnz x0, .cac_rnx

    bl sb_begin
    str x0, [sp, 128]
    adr x0, d_s_ac_m1
    bl sb_cstr
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
    b.eq .cac_rxn
    mov w0, 'x'
    bl sb_ch
    mov x0, x25
    bl sb_u64
    b .cac_rm2
.cac_rxn:
    mov x0, x25
    bl x64_reg64_name
    bl sb_cstr
.cac_rm2:
    adr x0, d_s_ac_m2
    bl sb_cstr
    mov x0, x26
    bl sb_u64
    adr x0, d_s_ac_m3
    bl sb_cstr
    ldr x8, [sp, 96]
    ldr x0, [x8, x25, lsl 3]
    bl sb_cstr
    adr x0, d_s_ac_m4
    bl sb_cstr
    bl sb_end

    adr x0, d_s_ac_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_acc
    ldr x2, [x27, kyogre.SN_FILE]
    ldr x3, [x27, kyogre.SN_LINE]
    ldr x4, [sp, 128 + 16]
    adr x5, d_s_ac_act
    adr x6, d_s_ac_can
    adr x7, d_s_ac_evs
    bl push_finding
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
    ldr x1, [x28, kyogre.ST_ADV_FLAGS]
    tst x1, kyogre.ADVF_INTENT
    b.eq .cvc_ret
    adr x0, d_r_vec
    bl is_rule_hidden
    cbnz x0, .cvc_ret

    ldr x20, [x28, kyogre.ST_STMT_LEN]
    ldr x21, [x19, AC_CFG]
    mov x22, 0
.cvc_lp:
    cmp x22, x20
    b.ge .cvc_ret
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cvc_nx
    mov x2, CF_SIZE
    madd x3, x22, x2, x21
    ldr x4, [x3, CF_META]
    tst x4, CFM_COND
    b.eq .cvc_nx
    ldr x23, [x3, CF_SUCC1]     // head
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
    ldr x1, [x0, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cvc_p1n
    ldr x25, [x0, kyogre.SN_ARG1]
    cbz x25, .cvc_p1n
    ldr x1, [x28, kyogre.ST_ARCH]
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
    ldr x1, [x26, kyogre.SN_KIND]
    cmp x1, kyogre.STMT_INSN
    b.ne .cvc_p2n
    ldr x25, [x26, kyogre.SN_ARG1]
    cbz x25, .cvc_p2n
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_X86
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
    bl eval_pure_u32
    cbz x1, .cvc_p2n
    str x0, [sp, 120]
    mov x10, 1
    lsl x10, x10, x27
    ldr x11, [sp, 112]
    tst x10, x11
    b.eq .cvc_p2a_cnt
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, m_add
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
    adr x1, m_sub
    bl sys.streq
    cbnz x0, .cvc_set_cnt
    ldr x0, [x25, a64_enc.AI_MNEM]
    adr x1, m_subs
    bl sys.streq
    cbz x0, .cvc_p2n
.cvc_set_cnt:
    mov x10, 1
    str x10, [sp, 104]
    b .cvc_p2n
.cvc_p2x:
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, d_xm_dec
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
    bl eval_pure_u32
    cbz x1, .cvc_p2n
    str x0, [sp, 120]
    mov x10, 1
    lsl x10, x10, x27
    ldr x11, [sp, 112]
    tst x10, x11
    b.eq .cvc_p2x_cnt
    ldr x0, [x25, x86_enc.XI_MNEM]
    adr x1, m_add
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
    adr x1, m_sub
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
    bl next_insn_idx
    cmp x0, 0
    b.lt .cvc_nx
    bl core.stmt_ptr
    mov x27, x0                 // hs
    ldr x0, [x27, kyogre.SN_FILE]
    ldr x1, [x27, kyogre.SN_LINE]
    adr x2, d_r_vec
    bl is_suppressed_at
    cbnz x0, .cvc_nx

    adr x0, d_s_vc_cs
    str x0, [sp, -16]!
    mov x0, x19
    adr x1, d_r_vec
    ldr x2, [x27, kyogre.SN_FILE]
    ldr x3, [x27, kyogre.SN_LINE]
    adr x4, d_s_vc_msg
    adr x5, d_s_vc_act
    adr x6, d_s_vc_can
    adr x7, d_s_vc_evs
    bl push_finding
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
align 4
cmp_cstr_lex:
    cbz x0, .ccl_a0
    cbz x1, .ccl_pos
.ccl_lp:
    ldrb w2, [x0], 1
    ldrb w3, [x1], 1
    subs w4, w2, w3
    b.ne .ccl_diff
    cbnz w2, .ccl_lp
    mov x0, 0
    ret
.ccl_diff:
    sxtw x0, w4
    ret
.ccl_a0:
    cbz x1, .ccl_z
    mov x0, -1
    ret
.ccl_z:
    mov x0, 0
    ret
.ccl_pos:
    mov x0, 1
    ret

// sort_findings(x0=AdviseCtx*) — deterministic insertion sort by (file, line, rule_id)
align 4
sort_findings:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    // [sp, 80..143] = tmp AdviseFinding (64B)
    ldr x19, [x0, AC_FINDINGS]
    ldr x20, [x0, AC_FIND_LEN]
    cmp x20, 2
    b.lt .sf_ret
    mov x21, 1                  // i = 1
.sf_outer:
    cmp x21, x20
    b.ge .sf_ret
    // Copy findings[i] into tmp
    lsl x2, x21, 6              // * 64 (FD_SIZE)
    add x22, x19, x2
    add x23, sp, 80
    mov x3, 0
.sf_cp1:
    cmp x3, 8
    b.ge .sf_cp1d
    ldr x4, [x22, x3, lsl 3]
    str x4, [x23, x3, lsl 3]
    add x3, x3, 1
    b .sf_cp1
.sf_cp1d:
    mov x24, x21                // j = i
.sf_inner:
    cbz x24, .sf_ins
    sub x25, x24, 1
    lsl x2, x25, 6
    add x26, x19, x2            // &findings[j-1]
    // Compare findings[j-1] vs tmp: file, then line, then rule_id
    ldr x0, [x26, FD_FILE]
    ldr x1, [x23, FD_FILE]
    bl cmp_cstr_lex
    cmp x0, 0
    b.lt .sf_ins
    b.gt .sf_shift
    ldr x0, [x26, FD_LINE]
    ldr x1, [x23, FD_LINE]
    cmp x0, x1
    b.lt .sf_ins
    b.gt .sf_shift
    ldr x0, [x26, FD_RULE]
    ldr x1, [x23, FD_RULE]
    bl cmp_cstr_lex
    cmp x0, 0
    b.le .sf_ins
.sf_shift:
    lsl x2, x24, 6
    add x5, x19, x2
    mov x3, 0
.sf_cp2:
    cmp x3, 8
    b.ge .sf_cp2d
    ldr x4, [x26, x3, lsl 3]
    str x4, [x5, x3, lsl 3]
    add x3, x3, 1
    b .sf_cp2
.sf_cp2d:
    mov x24, x25
    b .sf_inner
.sf_ins:
    lsl x2, x24, 6
    add x5, x19, x2
    mov x3, 0
.sf_cp3:
    cmp x3, 8
    b.ge .sf_cp3d
    ldr x4, [x23, x3, lsl 3]
    str x4, [x5, x3, lsl 3]
    add x3, x3, 1
    b .sf_cp3
.sf_cp3d:
    add x21, x21, 1
    b .sf_outer
.sf_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

// ============================================================================
// Top-Level Entry: run_advise()
// ============================================================================

align 4
run_advise:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    // Allocate AdviseCtx on arena and Finding[1024]
    mov x0, AC_SIZE
    bl sys.alloc
    mov x19, x0                 // AdviseCtx*
    ldr x1, [x28, kyogre.ST_OUT_LEN]
    str x1, [x19, AC_ORIG_BIN]
    str xzr, [x28, kyogre.ST_OUT_LEN] // reuse ST_OUT_BUF for report text

    mov x0, 1024 * FD_SIZE
    bl sys.alloc
    str x0, [x19, AC_FINDINGS]

    // 1. Build CFG & liveness
    mov x0, x19
    bl build_cfg

    // 2. Machine-checkable contracts (writes contract table to ST_OUT_BUF if --contracts)
    mov x0, x19
    bl check_contracts

    // 3. Explicit CPU feature verification (direct + transitive)
    mov x0, x19
    bl check_region_features

    // 4. Proven rules
    mov x0, x19
    bl check_repeat_zero_test
    mov x0, x19
    bl check_zero_branch
    mov x0, x19
    bl check_branch_to_next
    mov x0, x19
    bl check_redundant_move
    mov x0, x19
    bl check_multiply_add
    mov x0, x19
    bl check_address_arithmetic
    mov x0, x19
    bl check_constant_materialization
    mov x0, x19
    bl check_direct_match_dispatch
    mov x0, x19
    bl check_x86_proven_rules

    // 4b. Conditional / intent rules (--intent only)
    mov x0, x19
    bl check_flag_source
    mov x0, x19
    bl check_paired_memory
    mov x0, x19
    bl check_indexed_memory
    mov x0, x19
    bl check_tail_call
    mov x0, x19
    bl check_leaf_frame
    mov x0, x19
    bl check_loop_backedge
    mov x0, x19
    bl check_accumulator_chain
    mov x0, x19
    bl check_vectorization

    // 4c. Deterministic ordering by (file, line, rule_id)
    mov x0, x19
    bl sort_findings

    // 5. Format findings into ST_OUT_BUF
    ldr x20, [x19, AC_FINDINGS]
    ldr x21, [x19, AC_FIND_LEN]
    ldr x22, [x28, kyogre.ST_ADV_FLAGS]
    mov x23, 0
.ra_flp:
    cmp x23, x21
    b.ge .ra_ret
    cbz x23, .ra_no_bl
    mov w0, 10
    bl sys.out_push_byte
.ra_no_bl:
    mov x1, FD_SIZE
    madd x24, x23, x1, x20
    ldr x25, [x24, FD_FILE]
    adr x2, d_s_in_def
    cbnz x25, .ra_hf
    mov x25, x2
.ra_hf:
    mov x0, x25
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x24, FD_LINE]
    bl sys.out_dec
    adr x0, d_s_c1_lb
    bl sys.out_cstr
    ldr x0, [x24, FD_RULE]
    bl sys.out_cstr
    adr x0, d_s_rb_nl
    bl sys.out_cstr
    ldr x0, [x24, FD_MSG]
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte

    tst x22, kyogre.ADVF_EXPLAIN
    b.eq .ra_fnx
    adr x0, d_s_ex_span
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x24, FD_LINE]
    bl sys.out_dec
    adr x0, d_s_ex_c1nl
    bl sys.out_cstr
    adr x0, d_s_ex_act
    bl sys.out_cstr
    ldr x0, [x24, FD_ACT]
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte
    adr x0, d_s_ex_can
    bl sys.out_cstr
    ldr x0, [x24, FD_CAN]
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte
    adr x0, d_s_ex_evs
    bl sys.out_cstr
    ldr x0, [x24, FD_EVS]
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte
    adr x0, d_s_ex_cs
    bl sys.out_cstr
    ldr x0, [x24, FD_CS]
    bl sys.out_cstr
    mov w0, 10
    bl sys.out_push_byte

.ra_fnx:
    add x23, x23, 1
    b .ra_flp

.ra_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

d_s_in_def:  byte "<input>", 0
d_s_c1_lb:   byte ":1 [", 0
d_s_rb_nl:   byte "]\n", 0
d_s_ex_span: byte "  span: ", 0
d_s_ex_c1nl: byte ":1\n", 0
d_s_ex_act:  byte "  actual: ", 0
d_s_ex_can:  byte "  candidate: ", 0
d_s_ex_evs:  byte "  evidence: ", 0
d_s_ex_cs:   byte "  cost scope: ", 0
