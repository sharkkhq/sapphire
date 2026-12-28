// Sapphire Advisor Backend (written in AArch64 assembly)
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
CS_REG_SYM = 608     // 32 slots * 8B: 0=unknown, 1=null(0), >=2=(sym_idx+2)
CS_SIZE    = 864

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
AC_CT_HDR     = 48  // 1 if "# Sapphire Contract Verification\n" already emitted
AC_CT_PROVEN  = 56
AC_CT_VIOL    = 64
AC_CT_UNPROV  = 72
AC_SIZE       = 80

// ============================================================================
// Arena String Builder Helpers (build null-terminated strings directly in arena)
// ============================================================================

align 4
// sb_begin() -> x0 = start_ptr
sb_begin:
    ldr x0, [x28, sapphire.ST_ARENA_CUR]
    ret

// sb_ch(w0=byte)
sb_ch:
    ldr x1, [x28, sapphire.ST_ARENA_CUR]
    ldr x2, [x28, sapphire.ST_ARENA_END]
    cmp x1, x2
    b.ge .sbc_ret
    strb w0, [x1], 1
    str x1, [x28, sapphire.ST_ARENA_CUR]
.sbc_ret:
    ret

// sb_cstr(x0=str)
sb_cstr:
    cbz x0, .sbs_ret
    ldr x1, [x28, sapphire.ST_ARENA_CUR]
    ldr x2, [x28, sapphire.ST_ARENA_END]
.sbs_lp:
    ldrb w3, [x0], 1
    cbz w3, .sbs_done
    cmp x1, x2
    b.ge .sbs_done
    strb w3, [x1], 1
    b .sbs_lp
.sbs_done:
    str x1, [x28, sapphire.ST_ARENA_CUR]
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
    ldr x1, [x28, sapphire.ST_ARENA_CUR]
    ldr x2, [x28, sapphire.ST_ARENA_END]
    cmp x1, x2
    b.ge .sbe_al
    strb wzr, [x1], 1
.sbe_al:
    add x1, x1, 7
    and x1, x1, -8
    str x1, [x28, sapphire.ST_ARENA_CUR]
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
    ldr x20, [x28, sapphire.ST_ADV_HIDES]
    ldr x21, [x28, sapphire.ST_ADV_HIDE_LEN]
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
    ldr x22, [x28, sapphire.ST_ADV_IGNORES]
    ldr x23, [x28, sapphire.ST_ADV_IGNORE_LEN]
    cbz x22, .isa_no
    mov x24, 0
.isa_lp:
    cmp x24, x23
    b.ge .isa_no
    mov x3, sapphire.AI_IGN_SIZE
    madd x4, x24, x3, x22
    ldr x5, [x4, sapphire.AI_IGN_LINE]
    cmp x5, x20
    b.ne .isa_nx
    ldr x0, [x4, sapphire.AI_IGN_FILE]
    mov x1, x19
    str x4, [sp, -16]!
    bl sys.streq
    ldr x4, [sp], 16
    cbz x0, .isa_nx
    ldr x0, [x4, sapphire.AI_IGN_TEXT]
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
    ldr x23, [x28, sapphire.ST_ARCH]
    mov x24, 0                  // r = 0
    cmp x23, sapphire.ARCH_AARCH64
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
    cmp x23, sapphire.ARCH_AARCH64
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
    cmp x23, sapphire.ARCH_AARCH64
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
    cmp x23, sapphire.ARCH_AARCH64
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
    ldr x1, [x19, sapphire.EX_KIND]
    cmp x1, sapphire.EXPR_SYM
    b.eq .ste_sym
    cmp x1, sapphire.EXPR_LOCAL
    b.eq .ste_sym
    cmp x1, sapphire.EXPR_QUAL
    b.eq .ste_qual
    cmp x1, sapphire.EXPR_PRIV_SYM
    b.eq .ste_priv
.ste_def:
    adr x0, d_s_tgt
    bl sb_cstr
    b .ste_ret
.ste_sym:
    ldr x0, [x19, sapphire.EX_B]
    bl sb_cstr
    b .ste_ret
.ste_qual:
    ldr x0, [x19, sapphire.EX_A]
    bl sb_cstr
    mov w0, '.'
    bl sb_ch
    ldr x0, [x19, sapphire.EX_B]
    bl sb_cstr
    b .ste_ret
.ste_priv:
    adr x0, d_s_dotL
    bl sb_cstr
    ldr x0, [x19, sapphire.EX_LO]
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
    ldr x21, [x20, sapphire.EX_KIND]
    cmp x21, sapphire.EXPR_PRIV_SYM
    b.eq .rel_priv
    cmp x21, sapphire.EXPR_SYM
    b.eq .rel_sym
    cmp x21, sapphire.EXPR_LOCAL
    b.eq .rel_loc
    cmp x21, sapphire.EXPR_QUAL
    b.eq .rel_qual
    b .rel_none

.rel_priv:
    ldr x0, [x20, sapphire.EX_LO]
    cmp x0, 0
    b.lt .rel_none
    ldr x1, [x28, sapphire.ST_SYM_LEN]
    cmp x0, x1
    b.ge .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_PRIVATE_LABEL
    b.ne .rel_none
    mov x0, x22
    b .rel_ret

.rel_sym:
    ldr x0, [x19, sapphire.SN_MOD]
    ldr x1, [x20, sapphire.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .rel_none
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cbnz x1, .rel_none          // SYM_LABEL == 0
    mov x0, x22
    b .rel_ret

.rel_loc:
    ldr x0, [x19, sapphire.SN_SCOPE]
    ldr x1, [x20, sapphire.EX_B]
    bl core.find_local_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_LOCAL_LABEL
    b.ne .rel_none
    mov x0, x22
    b .rel_ret

.rel_qual:
    ldr x0, [x20, sapphire.EX_A]
    bl core.find_mod_by_name
    cmp x0, 0
    b.lt .rel_none
    ldr x1, [x20, sapphire.EX_B]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .rel_none
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .rel_none
    mov x22, x0
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_KIND]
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
    ldr x2, [x19, sapphire.SN_MOD]
    str x2, [x28, sapphire.ST_CUR_MOD]
    ldr x2, [x19, sapphire.SN_SCOPE]
    str x2, [x28, sapphire.ST_CUR_SCOPE]
    ldr x2, [x19, sapphire.SN_OFFSET]
    ldr x3, [x28, sapphire.ST_ORG]
    add x2, x2, x3
    str x2, [x28, sapphire.ST_CUR_DOLLAR]
    ldrsw x2, [x19, sapphire.SN_FRAME_ID]
    str x2, [x28, sapphire.ST_EVAL_FRAME]
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    str xzr, [x28, sapphire.ST_HAD_UNRES]
    mov x21, 0
    ldr x22, [x28, sapphire.ST_ERR_COUNT]
    mov x0, x20
    bl expr.eval
    // Restore err_count (advisor queries must not poison global err_count)
    str x22, [x28, sapphire.ST_ERR_COUNT]
    // Check unresolved or address/label_dep
    tst x2, sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .epi_fail
    ldr x3, [x28, sapphire.ST_HAD_UNRES]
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
    ldr x2, [x19, sapphire.SN_MOD]
    str x2, [x28, sapphire.ST_CUR_MOD]
    ldr x2, [x19, sapphire.SN_SCOPE]
    str x2, [x28, sapphire.ST_CUR_SCOPE]
    ldr x2, [x19, sapphire.SN_OFFSET]
    ldr x3, [x28, sapphire.ST_ORG]
    add x2, x2, x3
    str x2, [x28, sapphire.ST_CUR_DOLLAR]
    ldrsw x2, [x19, sapphire.SN_FRAME_ID]
    str x2, [x28, sapphire.ST_EVAL_FRAME]
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    str xzr, [x28, sapphire.ST_HAD_UNRES]
    ldr x3, [x28, sapphire.ST_ERR_COUNT]
    str x3, [sp, -16]!
    mov x0, x20
    bl expr.eval
    ldr x3, [sp], 16
    str x3, [x28, sapphire.ST_ERR_COUNT]
    tst x2, sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .epu_fail
    ldr x3, [x28, sapphire.ST_HAD_UNRES]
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
    ldr x20, [x28, sapphire.ST_STMT_LEN]
    // Allocate sym_to_stmt[sym_len + 1]
    ldr x21, [x28, sapphire.ST_SYM_LEN]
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
    ldr x1, [x0, sapphire.SN_KIND]
    cbnz x1, .bc_s2s_nx         // STMT_LABEL == 0
    ldr x2, [x0, sapphire.SN_ARG1]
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

    ldr x25, [x28, sapphire.ST_ARCH]
    // x26 = all_flags, x27 = all_regs
    cmp x25, sapphire.ARCH_AARCH64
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
    ldr x1, [x10, sapphire.SN_KIND]
    cbz x1, .bc_fall            // STMT_LABEL
    cmp x1, sapphire.STMT_ANCHOR
    b.eq .bc_fall
    cmp x1, sapphire.STMT_INSN
    b.ne .bc_non_insn

    stp x9, x10, [sp, -16]!
    ldr x0, [x10, sapphire.SN_ARG1]
    mov x1, x9
    cmp x25, sapphire.ARCH_AARCH64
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
    ldr x2, [x0, sapphire.SN_KIND]
    cbz x2, .bc_lv_passthru     // STMT_LABEL
    cmp x2, sapphire.STMT_ANCHOR
    b.eq .bc_lv_passthru
    cmp x2, sapphire.STMT_INSN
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
    ldr x1, [x22, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_ANCHOR
    b.ne .fsp_lbl
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .fsp_no
    b .fsp_lp
.fsp_lbl:
    cbnz x1, .fsp_insn          // STMT_LABEL == 0
    ldr x0, [x22, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .fsp_no
    bl core.sym_ptr
    ldr x2, [x0, sapphire.SM_KIND]
    cmp x2, sapphire.SYM_PRIVATE_LABEL
    b.ne .fsp_no
    mov x2, CF_SIZE
    madd x3, x20, x2, x21
    ldr x4, [x3, CF_INBR]
    cbnz x4, .fsp_no
    b .fsp_lp
.fsp_insn:
    cmp x1, sapphire.STMT_INSN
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
    mov x0, sapphire.CPU_FEAT_FMA3 | sapphire.CPU_FEAT_AVX
    b .xrf_ret
.xrf_ret_avx2:
    mov x0, sapphire.CPU_FEAT_AVX2
    b .xrf_ret
.xrf_ret_avx:
    mov x0, sapphire.CPU_FEAT_AVX
    b .xrf_ret
.xrf_ret_shani:
    mov x0, sapphire.CPU_FEAT_SHANI
    b .xrf_ret
.xrf_ret_s41:
    mov x0, sapphire.CPU_FEAT_SSE41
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
    qword d_f_pmulld, d_f_pcmpeqq, d_f_pcmpgtq, advise_contracts.xm_ptest, d_f_packusdw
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
    tst x0, sapphire.CPU_FEAT_AVX2
    b.eq .ecf_avx
    orr x0, x0, sapphire.CPU_FEAT_AVX | sapphire.CPU_FEAT_SSE41 | sapphire.CPU_FEAT_SSE2
.ecf_avx:
    tst x0, sapphire.CPU_FEAT_AVX
    b.eq .ecf_s41
    orr x0, x0, sapphire.CPU_FEAT_SSE41 | sapphire.CPU_FEAT_SSE2
.ecf_s41:
    tst x0, sapphire.CPU_FEAT_SSE41
    b.eq .ecf_ret
    orr x0, x0, sapphire.CPU_FEAT_SSE2
.ecf_ret:
    ret

// first_missing_feat_name(x0=missing_mask) -> x0=cstr
first_missing_feat_name:
    tst x0, sapphire.CPU_FEAT_SHANI
    b.eq .fmf_f3
    adr x0, core_decl.kf_shani
    ret
.fmf_f3:
    tst x0, sapphire.CPU_FEAT_FMA3
    b.eq .fmf_a2
    adr x0, core_decl.kf_fma3
    ret
.fmf_a2:
    tst x0, sapphire.CPU_FEAT_AVX2
    b.eq .fmf_a
    adr x0, core_decl.kf_avx2
    ret
.fmf_a:
    tst x0, sapphire.CPU_FEAT_AVX
    b.eq .fmf_s4
    adr x0, core_decl.kf_avx
    ret
.fmf_s4:
    tst x0, sapphire.CPU_FEAT_SSE41
    b.eq .fmf_s2
    adr x0, core_decl.kf_sse41
    ret
.fmf_s2:
    tst x0, sapphire.CPU_FEAT_SSE2
    b.eq .fmf_as
    adr x0, core_decl.kf_sse2
    ret
.fmf_as:
    tst x0, sapphire.CPU_FEAT_ASIMD
    b.eq .fmf_unk
    adr x0, core_decl.kf_asimd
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
    ldr x1, [x19, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .sdt_no
    ldr x20, [x19, sapphire.SN_ARG1]
    cbz x20, .sdt_no
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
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
    ldr x20, [x28, sapphire.ST_REG_LEN]
    cbz x20, .crf_ret
    ldr x21, [x28, sapphire.ST_STMT_LEN]
    ldr x22, [x28, sapphire.ST_ARCH]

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
    ldr x1, [x0, sapphire.RG_REQS]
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
    ldr x1, [x0, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .crf_ix_nx
    ldr x25, [x0, sapphire.SN_SRC_REG]
    cmp x25, 0
    b.lt .crf_ix_nx
    cmp x25, x20
    b.ge .crf_ix_nx
    ldr x0, [x0, sapphire.SN_ARG1]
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
    ldr x25, [x0, sapphire.SN_SRC_REG]
    cmp x25, 0
    b.lt .crf_cl_nx
    cmp x25, x20
    b.ge .crf_cl_nx
    bl stmt_direct_target_sym
    cmp x0, 0
    b.lt .crf_cl_nx
    bl core.sym_ptr
    ldr x1, [x0, sapphire.SM_REG_IDX]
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
    ldr x1, [x25, sapphire.SN_KIND]
    cmp x1, sapphire.STMT_INSN
    b.ne .crf_snx
    ldr x26, [x25, sapphire.SN_SRC_REG]
    cmp x26, 0
    b.lt .crf_snx
    cmp x26, x20
    b.ge .crf_snx
    mov x0, x26
    bl core.reg_ptr
    mov x27, x0                 // RegRec*
    ldr x1, [x27, sapphire.RG_ATTRS]
    tst x1, sapphire.REG_ATTR_HAS_REQUIRES
    b.eq .crf_snx
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, d_r_cpuf
    bl is_suppressed_at
    cbnz x0, .crf_snx

    ldr x0, [x27, sapphire.RG_REQS]
    bl expand_cpu_features
    str x0, [sp, 88]            // avail

    // 1. Direct x86 instruction check
    cbnz x22, .crf_trans        // ARCH_X86 == 0
    ldr x0, [x25, sapphire.SN_ARG1]
    cbz x0, .crf_trans
    bl x86_insn_req_features
    ldr x1, [sp, 88]
    bic x0, x0, x1
    cbz x0, .crf_trans
    bl first_missing_feat_name
    mov x9, x0                  // miss_name
    ldr x10, [x25, sapphire.SN_ARG1]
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
    ldr x0, [x27, sapphire.RG_NAME]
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
    ldr x2, [x25, sapphire.SN_FILE]
    ldr x3, [x25, sapphire.SN_LINE]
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
    ldr x10, [x9, sapphire.SM_REG_IDX]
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
    ldr x13, [x9, sapphire.SM_NAME]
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
    ldr x0, [x12, sapphire.RG_NAME]
    bl sb_cstr
    adr x0, d_s_cf_t3
    bl sb_cstr
    ldr x0, [sp, 32]            // miss_name
    bl sb_cstr
    adr x0, d_s_cf_d3
    bl sb_cstr
    ldr x0, [x27, sapphire.RG_NAME]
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
    ldr x2, [x25, sapphire.SN_FILE]
    ldr x3, [x25, sapphire.SN_LINE]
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
    ldr x1, [x28, sapphire.ST_OUT_LEN]
    str x1, [x19, AC_ORIG_BIN]
    str xzr, [x28, sapphire.ST_OUT_LEN] // reuse ST_OUT_BUF for report text

    mov x0, 1024 * FD_SIZE
    bl sys.alloc
    str x0, [x19, AC_FINDINGS]

    // 1. Build CFG & liveness
    mov x0, x19
    bl build_cfg

    // 2. Machine-checkable contracts (writes contract table to ST_OUT_BUF if --contracts)
    mov x0, x19
    bl advise_contracts.check_contracts

    // 3. Explicit CPU feature verification (direct + transitive)
    mov x0, x19
    bl check_region_features

    // 4. Proven rules
    mov x0, x19
    bl advise_rules.check_repeat_zero_test
    mov x0, x19
    bl advise_rules.check_zero_branch
    mov x0, x19
    bl advise_rules.check_branch_to_next
    mov x0, x19
    bl advise_rules.check_redundant_move
    mov x0, x19
    bl advise_rules.check_multiply_add
    mov x0, x19
    bl advise_rules.check_address_arithmetic
    mov x0, x19
    bl advise_rules.check_constant_materialization
    mov x0, x19
    bl advise_rules.check_direct_match_dispatch
    mov x0, x19
    bl advise_rules.check_x86_proven_rules

    // 4b. Conditional / intent rules (--intent only)
    mov x0, x19
    bl advise_rules.check_flag_source
    mov x0, x19
    bl advise_intent.check_paired_memory
    mov x0, x19
    bl advise_intent.check_indexed_memory
    mov x0, x19
    bl advise_intent.check_tail_call
    mov x0, x19
    bl advise_intent.check_leaf_frame
    mov x0, x19
    bl advise_intent.check_loop_backedge
    mov x0, x19
    bl advise_intent.check_accumulator_chain
    mov x0, x19
    bl advise_intent.check_vectorization

    // 4c. Deterministic ordering by (file, line, rule_id)
    mov x0, x19
    bl sort_findings

    // 5. Format findings into ST_OUT_BUF
    ldr x20, [x19, AC_FINDINGS]
    ldr x21, [x19, AC_FIND_LEN]
    ldr x22, [x28, sapphire.ST_ADV_FLAGS]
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

    tst x22, sapphire.ADVF_EXPLAIN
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
    mov x0, 0
    ldr x22, [x28, sapphire.ST_ADV_FLAGS]
    tst x22, sapphire.ADVF_STRICT
    b.eq .ra_done
    adr x0, d_s_sum_pre
    bl sys.out_cstr
    ldr x0, [x19, AC_CT_PROVEN]
    bl sys.out_dec
    adr x0, d_s_sum_prov
    bl sys.out_cstr
    ldr x0, [x19, AC_CT_VIOL]
    bl sys.out_dec
    adr x0, d_s_sum_viol
    bl sys.out_cstr
    ldr x0, [x19, AC_CT_UNPROV]
    bl sys.out_dec
    adr x0, d_s_sum_unpr
    bl sys.out_cstr
    ldr x0, [x19, AC_FIND_LEN]
    bl sys.out_dec
    adr x0, d_s_sum_find
    bl sys.out_cstr
    ldr x1, [x19, AC_CT_VIOL]
    ldr x2, [x19, AC_CT_UNPROV]
    ldr x3, [x19, AC_FIND_LEN]
    orr x1, x1, x2
    orr x1, x1, x3
    cmp x1, 0
    cset x0, ne
.ra_done:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

d_s_in_def:   byte "<input>", 0
d_s_c1_lb:    byte ":1 [", 0
d_s_rb_nl:    byte "]\n", 0
d_s_ex_span:  byte "  span: ", 0
d_s_ex_c1nl:  byte ":1\n", 0
d_s_ex_act:   byte "  actual: ", 0
d_s_ex_can:   byte "  candidate: ", 0
d_s_ex_evs:   byte "  evidence: ", 0
d_s_ex_cs:    byte "  cost scope: ", 0
d_s_sum_pre:  byte "# advise summary: ", 0
d_s_sum_prov: byte " proven, ", 0
d_s_sum_viol: byte " violated, ", 0
d_s_sum_unpr: byte " unproven, ", 0
d_s_sum_find: byte " findings\n", 0
