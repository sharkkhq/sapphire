// x86 / x86-64 (16-, 32-, 64-bit) Assembler Backend (written in AArch64 assembly)

// Register classes
XR_NONE = 0
XR_GP8  = 1
XR_GP8H = 2
XR_GP16 = 3
XR_GP32 = 4
XR_GP64 = 5
XR_SEG  = 6
XR_CR   = 7
XR_DR   = 8
XR_XMM  = 9
XR_RIP  = 10
XR_YMM  = 11
XR_ZMM  = 12
XR_K    = 13
XR_MM   = 14
XR_ST   = 15

// Operand kinds
XOP_NONE    = 0
XOP_REG     = 1
XOP_MEM     = 2
XOP_IMM     = 3
XOP_FAR_PTR = 4

// Addr modes & branch hints
XAM_AUTO = 0
XAM_ABS  = 1
XAM_REL  = 2

XBR_AUTO  = 0
XBR_SHORT = 1
XBR_NEAR  = 2
XBR_FAR   = 3

// X86Op layout (96 bytes)
XO_KIND     = 0
XO_LINE     = 8
XO_SZHINT   = 16
XO_BRHINT   = 24
XO_RCLS     = 32                // or seg_override (-1 or 0..5)
XO_RNUM     = 40                // or addr_mode (XAM_*)
XO_BASE_CLS = 48                // or imm Expr* or far_seg Expr*
XO_BASE_NUM = 56                // or far_off Expr*
XO_IDX_CLS  = 64
XO_IDX_NUM  = 72
XO_SCALE    = 80
XO_DISP     = 88
XO_SIZE     = 96

// X86Insn layout (448 bytes: header 64 + 4 * 96)
XI_MNEM     = 0
XI_FILE     = 8
XI_LINE     = 16
XI_LOCK     = 24
XI_REP      = 32
XI_ASZ      = 40
XI_OSZ      = 48
XI_NOPS     = 56
XI_OPS      = 64
XI_SIZE     = 448

// EncMem layout (80 bytes)
EM_VALID    = 0
EM_ASZ      = 8
EM_SEG      = 16
EM_RIPREL   = 24
EM_SIBFLAG  = 32
EM_PACK     = 40                // mod(0..1) | rm(8..10) | sib(16..23) | rex_b(24) | rex_x(25) | dbytes(28..31)
EM_DISPU32  = 48
EM_RIPTGT   = 56
EM_ABS_ONLY = 64
EM_RAW_LO   = 72
EM_SIZE     = 80

// EmitSpec layout (128 bytes)
ES_MBITS    = 0
ES_ADDR     = 8
ES_UNRES    = 16
ES_PFX      = 24                // bit0=lock, bits1..2=rep, bit3=66, bit4=67, bits8..15=mand_pfx, bits16..23=seg+1
ES_REX      = 32                // bit0=B, bit1=X, bit2=R, bit3=W, bit4=force, bit5=forbid
ES_OPLEN    = 40
ES_OP0      = 48                // op0 | (op1<<8) | (op2<<16)
ES_MODRM    = 56                // bit0=has, bits8..9=mod, bits16..18=reg, bits24..26=rm, bit32=has_sib, bits40..47=sib
ES_DBYTES   = 64
ES_DISPU32  = 72
ES_RIPREL   = 80
ES_RIPTGT   = 88
ES_IBYTES   = 96
ES_IVAL     = 104
ES_I2BYTES  = 112
ES_I2VAL    = 120
ES_SIZE     = 128

// X86Cand layout (32 bytes):
//   [0]=valid(u8), [1]=len(u8), [2]=has_reloc(u8), [3]=reloc_off(u8),
//   [4]=reloc_type(u8), [5]=reloc_pcrel_adj(i8), [6..7]=pad,
//   [8..15]=reloc_sym(u64), [16..31]=bytes[16]
XC_VALID = 0
XC_LEN   = 1
XC_RL_H  = 2
XC_RL_O  = 3
XC_RL_T  = 4
XC_RL_A  = 5
XC_RL_S  = 8
XC_BYTES = 16
XC_SIZE  = 32

// Scratch relocation slots inside ST_TMP_BUF (+3072..3103):
//   +3072 = base_addend (i64)
//   +3080 = em_rel  (bit0=has, bit1=pcrel, bits8..15=rtype, bits16..31=sym_idx)
//   +3088 = es_drel (same)
//   +3096 = es_irel (same)
XR_ADD_OFF  = 3072
XR_EM_OFF   = 3080
XR_DREL_OFF = 3088
XR_IREL_OFF = 3096

align 4
// ---- Register Table & Lookup ----
// parse_reg(x0=name) -> x0=cls (0 if not reg), x1=num
parse_reg:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, reg_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.strcaseeq
                if res ~= 0 then
                    ldr x2, [x20, 8]
                    lsr x0, x2, 8               // cls
                    and x1, x2, 255             // num
                    goto .ret
                end
                tbl = tbl + 16
                entry = mem64[tbl]
            until entry == 0
        end
        mov x0, 0
        mov x1, 0
    .ret:
    end
    cbnz x0, .done
    // Dynamic check for zmm0..zmm31, k0..k7, mm0..mm7, st0..st7
    ldrb w2, [x19]
    orr w2, w2, 0x20
    cmp w2, 'k'
    b.eq .pr_k
    cmp w2, 'm'
    b.eq .pr_mm
    cmp w2, 's'
    b.eq .pr_st
    cmp w2, 'z'
    b.ne .done
    ldrb w2, [x19, 1]
    orr w2, w2, 0x20
    cmp w2, 'm'
    b.ne .done
    ldrb w2, [x19, 2]
    orr w2, w2, 0x20
    cmp w2, 'm'
    b.ne .done
    ldrb w2, [x19, 3]
    sub w3, w2, '0'
    cmp w3, 9
    b.hi .done
    ldrb w4, [x19, 4]
    cbz w4, .pr_z_ok
    cbz w3, .done               // reject zmm01
    sub w5, w4, '0'
    cmp w5, 9
    b.hi .done
    ldrb w6, [x19, 5]
    cbnz w6, .done
    mov w6, 10
    madd w3, w3, w6, w5
    cmp w3, 31
    b.hi .done
.pr_z_ok:
    mov x0, XR_ZMM
    mov x1, x3
    b .done
.pr_k:
    ldrb w2, [x19, 1]
    sub w3, w2, '0'
    cmp w3, 7
    b.hi .done
    ldrb w4, [x19, 2]
    cbnz w4, .done
    mov x0, XR_K
    mov x1, x3
    b .done
.pr_mm:
    ldrb w2, [x19, 1]
    orr w2, w2, 0x20
    cmp w2, 'm'
    b.ne .done
    ldrb w2, [x19, 2]
    sub w3, w2, '0'
    cmp w3, 7
    b.hi .done
    ldrb w4, [x19, 3]
    cbnz w4, .done
    mov x0, XR_MM
    mov x1, x3
    b .done
.pr_st:
    ldrb w2, [x19, 1]
    orr w2, w2, 0x20
    cmp w2, 't'
    b.ne .done
    ldrb w2, [x19, 2]
    sub w3, w2, '0'
    cmp w3, 7
    b.hi .done
    ldrb w4, [x19, 3]
    cbnz w4, .done
    mov x0, XR_ST
    mov x1, x3
.done:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

is_reg:
    stp x29, x30, [sp, -16]!
    bl parse_reg
    cmp x0, 0
    cset x0, ne
    ldp x29, x30, [sp], 16
    ret

// Register strings
rg_al: byte "al",0
rg_cl: byte "cl",0
rg_dl: byte "dl",0
rg_bl: byte "bl",0
rg_spl: byte "spl",0
rg_bpl: byte "bpl",0
rg_sil: byte "sil",0
rg_dil: byte "dil",0
rg_r8b: byte "r8b",0
rg_r9b: byte "r9b",0
rg_r10b: byte "r10b",0
rg_r11b: byte "r11b",0
rg_r12b: byte "r12b",0
rg_r13b: byte "r13b",0
rg_r14b: byte "r14b",0
rg_r15b: byte "r15b",0
rg_ah: byte "ah",0
rg_ch: byte "ch",0
rg_dh: byte "dh",0
rg_bh: byte "bh",0
rg_ax: byte "ax",0
rg_cx: byte "cx",0
rg_dx: byte "dx",0
rg_bx: byte "bx",0
rg_sp: byte "sp",0
rg_bp: byte "bp",0
rg_si: byte "si",0
rg_di: byte "di",0
rg_r8w: byte "r8w",0
rg_r9w: byte "r9w",0
rg_r10w: byte "r10w",0
rg_r11w: byte "r11w",0
rg_r12w: byte "r12w",0
rg_r13w: byte "r13w",0
rg_r14w: byte "r14w",0
rg_r15w: byte "r15w",0
rg_eax: byte "eax",0
rg_ecx: byte "ecx",0
rg_edx: byte "edx",0
rg_ebx: byte "ebx",0
rg_esp: byte "esp",0
rg_ebp: byte "ebp",0
rg_esi: byte "esi",0
rg_edi: byte "edi",0
rg_r8d: byte "r8d",0
rg_r9d: byte "r9d",0
rg_r10d: byte "r10d",0
rg_r11d: byte "r11d",0
rg_r12d: byte "r12d",0
rg_r13d: byte "r13d",0
rg_r14d: byte "r14d",0
rg_r15d: byte "r15d",0
rg_rax: byte "rax",0
rg_rcx: byte "rcx",0
rg_rdx: byte "rdx",0
rg_rbx: byte "rbx",0
rg_rsp: byte "rsp",0
rg_rbp: byte "rbp",0
rg_rsi: byte "rsi",0
rg_rdi: byte "rdi",0
rg_r8: byte "r8",0
rg_r9: byte "r9",0
rg_r10: byte "r10",0
rg_r11: byte "r11",0
rg_r12: byte "r12",0
rg_r13: byte "r13",0
rg_r14: byte "r14",0
rg_r15: byte "r15",0
rg_es: byte "es",0
rg_cs: byte "cs",0
rg_ss: byte "ss",0
rg_ds: byte "ds",0
rg_fs: byte "fs",0
rg_gs: byte "gs",0
rg_cr0: byte "cr0",0
rg_cr2: byte "cr2",0
rg_cr3: byte "cr3",0
rg_cr4: byte "cr4",0
rg_cr8: byte "cr8",0
rg_dr0: byte "dr0",0
rg_dr1: byte "dr1",0
rg_dr2: byte "dr2",0
rg_dr3: byte "dr3",0
rg_dr6: byte "dr6",0
rg_dr7: byte "dr7",0
rg_rip: byte "rip",0
rg_eip: byte "eip",0
rg_xmm0:  byte "xmm0",0
rg_xmm1:  byte "xmm1",0
rg_xmm2:  byte "xmm2",0
rg_xmm3:  byte "xmm3",0
rg_xmm4:  byte "xmm4",0
rg_xmm5:  byte "xmm5",0
rg_xmm6:  byte "xmm6",0
rg_xmm7:  byte "xmm7",0
rg_xmm8:  byte "xmm8",0
rg_xmm9:  byte "xmm9",0
rg_xmm10: byte "xmm10",0
rg_xmm11: byte "xmm11",0
rg_xmm12: byte "xmm12",0
rg_xmm13: byte "xmm13",0
rg_xmm14: byte "xmm14",0
rg_xmm15: byte "xmm15",0
rg_ymm0:  byte "ymm0",0
rg_ymm1:  byte "ymm1",0
rg_ymm2:  byte "ymm2",0
rg_ymm3:  byte "ymm3",0
rg_ymm4:  byte "ymm4",0
rg_ymm5:  byte "ymm5",0
rg_ymm6:  byte "ymm6",0
rg_ymm7:  byte "ymm7",0
rg_ymm8:  byte "ymm8",0
rg_ymm9:  byte "ymm9",0
rg_ymm10: byte "ymm10",0
rg_ymm11: byte "ymm11",0
rg_ymm12: byte "ymm12",0
rg_ymm13: byte "ymm13",0
rg_ymm14: byte "ymm14",0
rg_ymm15: byte "ymm15",0
align 8
reg_tbl:
    qword rg_al,   (XR_GP8<<8)|0,  rg_cl,   (XR_GP8<<8)|1,  rg_dl,   (XR_GP8<<8)|2,  rg_bl,   (XR_GP8<<8)|3
    qword rg_spl,  (XR_GP8<<8)|4,  rg_bpl,  (XR_GP8<<8)|5,  rg_sil,  (XR_GP8<<8)|6,  rg_dil,  (XR_GP8<<8)|7
    qword rg_r8b,  (XR_GP8<<8)|8,  rg_r9b,  (XR_GP8<<8)|9,  rg_r10b, (XR_GP8<<8)|10, rg_r11b, (XR_GP8<<8)|11
    qword rg_r12b, (XR_GP8<<8)|12, rg_r13b, (XR_GP8<<8)|13, rg_r14b, (XR_GP8<<8)|14, rg_r15b, (XR_GP8<<8)|15
    qword rg_ah,   (XR_GP8H<<8)|4, rg_ch,   (XR_GP8H<<8)|5, rg_dh,   (XR_GP8H<<8)|6, rg_bh,   (XR_GP8H<<8)|7
    qword rg_ax,   (XR_GP16<<8)|0, rg_cx,   (XR_GP16<<8)|1, rg_dx,   (XR_GP16<<8)|2, rg_bx,   (XR_GP16<<8)|3
    qword rg_sp,   (XR_GP16<<8)|4, rg_bp,   (XR_GP16<<8)|5, rg_si,   (XR_GP16<<8)|6, rg_di,   (XR_GP16<<8)|7
    qword rg_r8w,  (XR_GP16<<8)|8, rg_r9w,  (XR_GP16<<8)|9, rg_r10w, (XR_GP16<<8)|10,rg_r11w, (XR_GP16<<8)|11
    qword rg_r12w, (XR_GP16<<8)|12,rg_r13w, (XR_GP16<<8)|13,rg_r14w, (XR_GP16<<8)|14,rg_r15w, (XR_GP16<<8)|15
    qword rg_eax,  (XR_GP32<<8)|0, rg_ecx,  (XR_GP32<<8)|1, rg_edx,  (XR_GP32<<8)|2, rg_ebx,  (XR_GP32<<8)|3
    qword rg_esp,  (XR_GP32<<8)|4, rg_ebp,  (XR_GP32<<8)|5, rg_esi,  (XR_GP32<<8)|6, rg_edi,  (XR_GP32<<8)|7
    qword rg_r8d,  (XR_GP32<<8)|8, rg_r9d,  (XR_GP32<<8)|9, rg_r10d, (XR_GP32<<8)|10,rg_r11d, (XR_GP32<<8)|11
    qword rg_r12d, (XR_GP32<<8)|12,rg_r13d, (XR_GP32<<8)|13,rg_r14d, (XR_GP32<<8)|14,rg_r15d, (XR_GP32<<8)|15
    qword rg_rax,  (XR_GP64<<8)|0, rg_rcx,  (XR_GP64<<8)|1, rg_rdx,  (XR_GP64<<8)|2, rg_rbx,  (XR_GP64<<8)|3
    qword rg_rsp,  (XR_GP64<<8)|4, rg_rbp,  (XR_GP64<<8)|5, rg_rsi,  (XR_GP64<<8)|6, rg_rdi,  (XR_GP64<<8)|7
    qword rg_r8,   (XR_GP64<<8)|8, rg_r9,   (XR_GP64<<8)|9, rg_r10,  (XR_GP64<<8)|10,rg_r11,  (XR_GP64<<8)|11
    qword rg_r12,  (XR_GP64<<8)|12,rg_r13,  (XR_GP64<<8)|13,rg_r14,  (XR_GP64<<8)|14,rg_r15,  (XR_GP64<<8)|15
    qword rg_es,   (XR_SEG<<8)|0,  rg_cs,   (XR_SEG<<8)|1,  rg_ss,   (XR_SEG<<8)|2,  rg_ds,   (XR_SEG<<8)|3
    qword rg_fs,   (XR_SEG<<8)|4,  rg_gs,   (XR_SEG<<8)|5
    qword rg_cr0,  (XR_CR<<8)|0,   rg_cr2,  (XR_CR<<8)|2,   rg_cr3,  (XR_CR<<8)|3,   rg_cr4,  (XR_CR<<8)|4, rg_cr8, (XR_CR<<8)|8
    qword rg_dr0,  (XR_DR<<8)|0,   rg_dr1,  (XR_DR<<8)|1,   rg_dr2,  (XR_DR<<8)|2,   rg_dr3,  (XR_DR<<8)|3, rg_dr6, (XR_DR<<8)|6, rg_dr7, (XR_DR<<8)|7
    qword rg_rip,  (XR_RIP<<8)|0,  rg_eip,  (XR_RIP<<8)|1
    qword rg_xmm0, (XR_XMM<<8)|0,  rg_xmm1, (XR_XMM<<8)|1,  rg_xmm2, (XR_XMM<<8)|2,  rg_xmm3, (XR_XMM<<8)|3
    qword rg_xmm4, (XR_XMM<<8)|4,  rg_xmm5, (XR_XMM<<8)|5,  rg_xmm6, (XR_XMM<<8)|6,  rg_xmm7, (XR_XMM<<8)|7
    qword rg_xmm8, (XR_XMM<<8)|8,  rg_xmm9, (XR_XMM<<8)|9,  rg_xmm10,(XR_XMM<<8)|10, rg_xmm11,(XR_XMM<<8)|11
    qword rg_xmm12,(XR_XMM<<8)|12, rg_xmm13,(XR_XMM<<8)|13, rg_xmm14,(XR_XMM<<8)|14, rg_xmm15,(XR_XMM<<8)|15
    qword rg_ymm0, (XR_YMM<<8)|0,  rg_ymm1, (XR_YMM<<8)|1,  rg_ymm2, (XR_YMM<<8)|2,  rg_ymm3, (XR_YMM<<8)|3
    qword rg_ymm4, (XR_YMM<<8)|4,  rg_ymm5, (XR_YMM<<8)|5,  rg_ymm6, (XR_YMM<<8)|6,  rg_ymm7, (XR_YMM<<8)|7
    qword rg_ymm8, (XR_YMM<<8)|8,  rg_ymm9, (XR_YMM<<8)|9,  rg_ymm10,(XR_YMM<<8)|10, rg_ymm11,(XR_YMM<<8)|11
    qword rg_ymm12,(XR_YMM<<8)|12, rg_ymm13,(XR_YMM<<8)|13, rg_ymm14,(XR_YMM<<8)|14, rg_ymm15,(XR_YMM<<8)|15
    qword 0, 0

align 4
reg_size:
    // x0=cls -> x0=GP register bytes (1,2,4,8), or 0 for non-GP registers
    cmp x0, XR_GP8
    b.eq .r1
    cmp x0, XR_GP8H
    b.eq .r1
    cmp x0, XR_GP16
    b.eq .r2
    cmp x0, XR_GP32
    b.eq .r4
    cmp x0, XR_GP64
    b.eq .r8
    mov x0, 0
    ret
.r1: mov x0, 1
    ret
.r2: mov x0, 2
    ret
.r4: mov x0, 4
    ret
.r8: mov x0, 8
    ret

// Helper: is_gp_sz(x0=sz) -> x0 (1 if sz in {1,2,4,8}, else 0)
is_gp_sz:
    cmp x0, 1
    b.eq .igsz_ok
    cmp x0, 2
    b.eq .igsz_ok
    cmp x0, 4
    b.eq .igsz_ok
    cmp x0, 8
    b.eq .igsz_ok
    mov x0, 0
    ret
.igsz_ok:
    mov x0, 1
    ret

// Helper: check_mem_sz(x0=op*, x1=expected_sz) -> x0 (1 if SZHINT==0 or SZHINT==expected_sz, else 0)
check_mem_sz:
    ldr x2, [x0, XO_SZHINT]
    cbz x2, .cms_ok
    cmp x2, x1
    cset x0, eq
    ret
.cms_ok:
    mov x0, 1
    ret

is_gp:
    cmp x0, XR_GP8
    b.lt .no
    cmp x0, XR_GP64
    cset x0, le
    ret
.no: mov x0, 0
    ret

parse_cc:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, .cc_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.streq
                if res ~= 0 then
                    ldr x0, [x20, 8]
                    goto .ret
                end
                tbl = tbl + 16
                entry = mem64[tbl]
            until entry == 0
        end
        mov x0, -1
    .ret:
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.cc_o: byte "o",0
.cc_no: byte "no",0
.cc_b: byte "b",0
.cc_nae: byte "nae",0
.cc_c: byte "c",0
.cc_ae: byte "ae",0
.cc_nb: byte "nb",0
.cc_nc: byte "nc",0
.cc_e: byte "e",0
.cc_z: byte "z",0
.cc_ne: byte "ne",0
.cc_nz: byte "nz",0
.cc_be: byte "be",0
.cc_na: byte "na",0
.cc_a: byte "a",0
.cc_nbe: byte "nbe",0
.cc_s: byte "s",0
.cc_ns: byte "ns",0
.cc_p: byte "p",0
.cc_pe: byte "pe",0
.cc_np: byte "np",0
.cc_po: byte "po",0
.cc_l: byte "l",0
.cc_nge: byte "nge",0
.cc_ge: byte "ge",0
.cc_nl: byte "nl",0
.cc_le: byte "le",0
.cc_ng: byte "ng",0
.cc_g: byte "g",0
.cc_nle: byte "nle",0
align 8
.cc_tbl:
    qword .cc_o,0, .cc_no,1, .cc_b,2, .cc_nae,2, .cc_c,2, .cc_ae,3, .cc_nb,3, .cc_nc,3
    qword .cc_e,4, .cc_z,4, .cc_ne,5, .cc_nz,5, .cc_be,6, .cc_na,6, .cc_a,7, .cc_nbe,7
    qword .cc_s,8, .cc_ns,9, .cc_p,10, .cc_pe,10, .cc_np,11, .cc_po,11
    qword .cc_l,12, .cc_nge,12, .cc_ge,13, .cc_nl,13, .cc_le,14, .cc_ng,14, .cc_g,15, .cc_nle,15, 0, 0

align 4
// ---- Memory Operand Parser ----
// parse_x86_mem(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=X86Op*) -> x0=ok
parse_x86_mem:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // op*

    mov x5, XOP_MEM
    str x5, [x23, XO_KIND]
    mov x5, -1
    str x5, [x23, XO_RCLS]      // seg_override = -1
    str xzr, [x23, XO_RNUM]     // addr_mode = XAM_AUTO
    mov x5, 1
    str x5, [x23, XO_SCALE]

    // Consume '['
    ldr x24, [x21]
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x25, [x0, sapphire.TK_LINE]
    str x25, [x23, XO_LINE]
    add x24, x24, 1
    str x24, [x21]

    // Optional seg override [es:...]
    add x6, x24, 1
    cmp x6, x20
    b.ge .chk_amode
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .chk_amode
    ldr x26, [x0, sapphire.TK_TEXT]
    mov x0, x19
    add x1, x24, 1
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_COLON
    b.ne .chk_amode
    mov x0, x26
    bl parse_reg
    cmp x0, XR_SEG
    b.ne .chk_amode
    str x1, [x23, XO_RCLS]      // seg_override
    add x24, x24, 2
    str x24, [x21]

.chk_amode:
    cmp x24, x20
    b.ge .err_mem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .terms_start
    ldr x26, [x0, sapphire.TK_TEXT]
    mov x0, x26
    adr x1, .s_abs
    bl sys.strcaseeq
    cbnz x0, .set_abs
    mov x0, x26
    adr x1, .s_rel
    bl sys.strcaseeq
    cbz x0, .terms_start
    mov x5, XAM_REL
    str x5, [x23, XO_RNUM]
    add x24, x24, 1
    str x24, [x21]
    b .terms_start
.set_abs:
    mov x5, XAM_ABS
    str x5, [x23, XO_RNUM]
    add x24, x24, 1
    str x24, [x21]

.terms_start:
    mov x26, 1                  // first = 1
.tloop:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .err_mem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_RBRACKET
    b.eq .rbr
    cmp x7, sapphire.TOK_NEWLINE
    b.eq .err_mem
    cmp x7, sapphire.TOK_EOF
    b.eq .err_mem

    mov x27, 0                  // neg = 0
    cbnz x26, .first_sign
    cmp x7, sapphire.TOK_PLUS
    b.eq .eat_sign
    cmp x7, sapphire.TOK_MINUS
    b.ne .err_mem
    mov x27, 1
.eat_sign:
    add x24, x24, 1
    str x24, [x21]
    b .got_sign
.first_sign:
    mov x26, 0
    cmp x7, sapphire.TOK_PLUS
    b.eq .eat_sign
    cmp x7, sapphire.TOK_MINUS
    b.ne .got_sign
    mov x27, 1
    b .eat_sign

.got_sign:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .err_mem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .disp_term
    // Check not qualified mod.name
    add x8, x24, 1
    cmp x8, x20
    b.ge .chk_treg
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    ldr x0, [sp], 16
    cmp x9, sapphire.TOK_DOT
    b.eq .disp_term
.chk_treg:
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_reg
    cbz x0, .disp_term
    // Register term: x0=cls, x1=num
    cbnz x27, .err_mem          // cannot subtract register
    mov x9, x0                  // rcls
    mov x10, x1                 // rnum
    mov x11, 0                  // scale (0=none)
    add x24, x24, 1
    str x24, [x21]
    // Optional '* scale'
    cmp x24, x20
    b.ge .place_reg
    stp x9, x10, [sp, -16]!
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    ldp x9, x10, [sp], 16
    cmp x7, sapphire.TOK_STAR
    b.ne .place_reg
    add x24, x24, 1
    cmp x24, x20
    b.ge .err_mem
    stp x9, x10, [sp, -16]!
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    ldr x11, [x0, sapphire.TK_LO]
    ldp x9, x10, [sp], 16
    cmp x7, sapphire.TOK_INT
    b.ne .err_mem
    cmp x11, 1
    b.eq .sc_ok
    cmp x11, 2
    b.eq .sc_ok
    cmp x11, 4
    b.eq .sc_ok
    cmp x11, 8
    b.ne .err_mem
.sc_ok:
    add x24, x24, 1
    str x24, [x21]
.place_reg:
    cbnz x11, .as_idx
    ldr x12, [x23, XO_BASE_CLS]
    cbnz x12, .as_idx1
    str x9,  [x23, XO_BASE_CLS]
    str x10, [x23, XO_BASE_NUM]
    b .tloop
.as_idx1:
    mov x11, 1
.as_idx:
    ldr x12, [x23, XO_IDX_CLS]
    cbnz x12, .err_mem
    str x9,  [x23, XO_IDX_CLS]
    str x10, [x23, XO_IDX_NUM]
    str x11, [x23, XO_SCALE]
    b .tloop

.disp_term:
    // Find end of displacement sub-expression (stop at top-level +,-,] if a reg appears ahead)
    ldr x8, [x21]               // end = pos
    mov x9, 0                   // paren depth
.scan_end:
    cmp x8, x20
    b.ge .do_parse_disp
    mov x0, x19
    mov x1, x8
    stp x8, x9, [sp, -16]!
    bl lexer.tok_ptr
    ldp x8, x9, [sp], 16
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_RBRACKET
    b.eq .do_parse_disp
    cmp x7, sapphire.TOK_NEWLINE
    b.eq .do_parse_disp
    cmp x7, sapphire.TOK_EOF
    b.eq .do_parse_disp
    cmp x7, sapphire.TOK_LPAREN
    b.ne .sc_rp
    add x9, x9, 1
    b .sc_nx
.sc_rp:
    cmp x7, sapphire.TOK_RPAREN
    b.ne .sc_pm
    cbz x9, .sc_nx
    sub x9, x9, 1
    b .sc_nx
.sc_pm:
    cbnz x9, .sc_nx
    cmp x7, sapphire.TOK_PLUS
    b.eq .do_parse_disp
    cmp x7, sapphire.TOK_MINUS
    b.eq .do_parse_disp
.sc_nx:
    add x8, x8, 1
    b .scan_end

.do_parse_disp:
    mov x0, x19
    mov x1, x8                  // end as ntoks
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    mov x9, x0                  // term Expr*
    ldr x10, [x23, XO_DISP]
    cbz x10, .disp_first
    // Combine disp +/- term
    stp x9, x10, [sp, -16]!
    mov x0, sapphire.EXPR_BINARY
    mov x1, x25
    mov x2, x22
    bl expr.make_node
    ldp x9, x10, [sp], 16
    mov x11, sapphire.TOK_PLUS
    mov x12, sapphire.TOK_MINUS
    cmp x27, 0
    csel x11, x12, x11, ne
    str x11, [x0, sapphire.EX_OP]
    str x10, [x0, sapphire.EX_A]
    str x9,  [x0, sapphire.EX_B]
    str x0,  [x23, XO_DISP]
    b .tloop
.disp_first:
    cbz x27, .disp_store
    str x9, [sp, -16]!
    mov x0, sapphire.EXPR_UNARY
    mov x1, x25
    mov x2, x22
    bl expr.make_node
    ldr x9, [sp], 16
    mov x11, sapphire.TOK_MINUS
    str x11, [x0, sapphire.EX_OP]
    str x9,  [x0, sapphire.EX_A]
    mov x9, x0
.disp_store:
    str x9, [x23, XO_DISP]
    b .tloop

.rbr:
    add x24, x24, 1
    str x24, [x21]
    mov x0, 1
    b .ret

.err_mem:
    mov x0, x22
    mov x1, x25
    adr x2, .m_badmem
    bl sys.diag_err
.fail:
    mov x0, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.s_abs:    byte "abs", 0
.s_rel:    byte "rel", 0
.m_badmem: byte "malformed x86 memory operand", 0

align 4
// ---- Instruction Parser ----
// parse_insn(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=bits) -> x0=X86Insn*
parse_insn:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file

    mov x0, XI_SIZE
    bl sys.alloc
    mov x23, x0                 // insn*
    str x22, [x23, XI_FILE]

    ldr x24, [x21]
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_LINE]
    str x5, [x23, XI_LINE]

    // Consume prefixes
.pfx_loop:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .err_mnem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .err_mnem
    ldr x25, [x0, sapphire.TK_TEXT]

    mov x0, x25
    adr x1, .p_lock
    bl sys.strcaseeq
    cbnz x0, .sp_lock
    mov x0, x25
    adr x1, .p_rep
    bl sys.strcaseeq
    cbnz x0, .sp_rep1
    mov x0, x25
    adr x1, .p_repe
    bl sys.strcaseeq
    cbnz x0, .sp_rep1
    mov x0, x25
    adr x1, .p_repz
    bl sys.strcaseeq
    cbnz x0, .sp_rep1
    mov x0, x25
    adr x1, .p_repne
    bl sys.strcaseeq
    cbnz x0, .sp_rep2
    mov x0, x25
    adr x1, .p_repnz
    bl sys.strcaseeq
    cbnz x0, .sp_rep2
    mov x0, x25
    adr x1, .p_a16
    bl sys.strcaseeq
    cbnz x0, .sp_a16
    mov x0, x25
    adr x1, .p_a32
    bl sys.strcaseeq
    cbnz x0, .sp_a32
    mov x0, x25
    adr x1, .p_a64
    bl sys.strcaseeq
    cbnz x0, .sp_a64
    mov x0, x25
    adr x1, .p_o16
    bl sys.strcaseeq
    cbnz x0, .sp_o16
    mov x0, x25
    adr x1, .p_o32
    bl sys.strcaseeq
    cbnz x0, .sp_o32
    mov x0, x25
    adr x1, .p_o64
    bl sys.strcaseeq
    cbnz x0, .sp_o64
    b .got_mnem

.sp_lock: mov x5, 1
    str x5, [x23, XI_LOCK]
    b .pfx_nx
.sp_rep1: mov x5, 1
    str x5, [x23, XI_REP]
    b .pfx_nx
.sp_rep2: mov x5, 2
    str x5, [x23, XI_REP]
    b .pfx_nx
.sp_a16:  mov x5, 16
    str x5, [x23, XI_ASZ]
    b .pfx_nx
.sp_a32:  mov x5, 32
    str x5, [x23, XI_ASZ]
    b .pfx_nx
.sp_a64:  mov x5, 64
    str x5, [x23, XI_ASZ]
    b .pfx_nx
.sp_o16:  mov x5, 16
    str x5, [x23, XI_OSZ]
    b .pfx_nx
.sp_o32:  mov x5, 32
    str x5, [x23, XI_OSZ]
    b .pfx_nx
.sp_o64:  mov x5, 64
    str x5, [x23, XI_OSZ]
.pfx_nx:
    add x24, x24, 1
    str x24, [x21]
    b .pfx_loop

.got_mnem:
    mov x0, x25
    bl sys.strdup_lower
    str x0, [x23, XI_MNEM]
    add x24, x24, 1
    str x24, [x21]

    // Parse comma-separated operands (up to 4)
    mov x27, 0
.op_loop:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .ops_eof_chk
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_NEWLINE
    b.eq .ops_eof_chk
    cmp x5, sapphire.TOK_EOF
    b.ne .ops_have_tok
.ops_eof_chk:
    cbnz x27, .err_mnem         // trailing comma without following operand!
    b .ops_done
.ops_have_tok:
    cmp x27, 4
    b.ge .err_mnem

    mov x6, XO_SIZE
    mul x6, x27, x6
    add x6, x6, XI_OPS
    add x26, x23, x6            // &insn->ops[idx]
    ldr x7, [x0, sapphire.TK_LINE]
    str x7, [x26, XO_LINE]

    // Optional short/near/far
    cmp x5, sapphire.TOK_IDENT
    b.ne .chk_mem
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x0, x25
    adr x1, .p_short
    bl sys.strcaseeq
    cbnz x0, .h_short
    mov x0, x25
    adr x1, .p_near
    bl sys.strcaseeq
    cbnz x0, .h_near
    mov x0, x25
    adr x1, .p_far
    bl sys.strcaseeq
    cbnz x0, .h_far
    b .chk_sz
.h_short: mov x5, XBR_SHORT
    str x5, [x26, XO_BRHINT]
    add x24, x24, 1
    str x24, [x21]
    b .chk_sz_reload
.h_near:  mov x5, XBR_NEAR
    str x5, [x26, XO_BRHINT]
    add x24, x24, 1
    str x24, [x21]
    b .chk_sz_reload
.h_far:   mov x5, XBR_FAR
    str x5, [x26, XO_BRHINT]
    add x24, x24, 1
    str x24, [x21]
.chk_sz_reload:
    cmp x24, x20
    b.ge .err_mnem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .chk_mem
    ldr x25, [x0, sapphire.TK_TEXT]
.chk_sz:
    mov x0, x25
    adr x1, .p_byte
    bl sys.strcaseeq
    cbnz x0, .sz1
    mov x0, x25
    adr x1, .p_word
    bl sys.strcaseeq
    cbnz x0, .sz2
    mov x0, x25
    adr x1, .p_dword
    bl sys.strcaseeq
    cbnz x0, .sz4
    mov x0, x25
    adr x1, .p_fword
    bl sys.strcaseeq
    cbnz x0, .sz6
    mov x0, x25
    adr x1, .p_qword
    bl sys.strcaseeq
    cbnz x0, .sz8
    mov x0, x25
    adr x1, .p_tword
    bl sys.strcaseeq
    cbnz x0, .sz10
    mov x0, x25
    adr x1, .p_oword
    bl sys.strcaseeq
    cbnz x0, .sz16
    mov x0, x25
    adr x1, .p_xmmword
    bl sys.strcaseeq
    cbnz x0, .sz16
    mov x0, x25
    adr x1, .p_yword
    bl sys.strcaseeq
    cbnz x0, .sz32
    mov x0, x25
    adr x1, .p_ymmword
    bl sys.strcaseeq
    cbnz x0, .sz32
    mov x0, x25
    adr x1, .p_zword
    bl sys.strcaseeq
    cbnz x0, .sz64
    mov x0, x25
    adr x1, .p_zmmword
    bl sys.strcaseeq
    cbnz x0, .sz64
    b .chk_mem
.sz1: mov x5, 1
    b .sz_set
.sz2: mov x5, 2
    b .sz_set
.sz4: mov x5, 4
    b .sz_set
.sz6: mov x5, 6
    b .sz_set
.sz8: mov x5, 8
    b .sz_set
.sz10: mov x5, 10
    b .sz_set
.sz16: mov x5, 16
    b .sz_set
.sz32: mov x5, 32
    b .sz_set
.sz64: mov x5, 64
.sz_set:
    str x5, [x26, XO_SZHINT]
    add x24, x24, 1
    str x24, [x21]

.chk_mem:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .err_mnem
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_LBRACKET
    b.ne .chk_reg
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x26
    bl parse_x86_mem
    cbz x0, .fail
    b .op_nx

.chk_reg:
    cmp x5, sapphire.TOK_IDENT
    b.ne .do_imm
    add x6, x24, 1
    cmp x6, x20
    b.ge .try_reg
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    ldr x0, [sp], 16
    cmp x7, sapphire.TOK_DOT
    b.eq .do_imm
.try_reg:
    // Check x87 st(0..7) or bare st
    ldr x5, [x0, sapphire.TK_TEXT]
    ldrb w6, [x5]
    orr w6, w6, 0x20
    cmp w6, 's'
    b.ne .try_reg_std
    ldrb w6, [x5, 1]
    orr w6, w6, 0x20
    cmp w6, 't'
    b.ne .try_reg_std
    ldrb w6, [x5, 2]
    cbnz w6, .try_reg_std
    // Matched "st"; check for "(N)"
    add x6, x24, 3
    cmp x6, x20
    b.ge .st_bare
    str x0, [sp, -16]!
    mov x0, x19
    add x1, x24, 1
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_LPAREN
    b.ne .st_pop_bare
    mov x0, x19
    add x1, x24, 2
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_INT
    b.ne .st_pop_bare
    ldr x8, [x0, sapphire.TK_LO]
    cmp x8, 7
    b.hi .st_pop_bare
    str x8, [sp, 8]
    mov x0, x19
    add x1, x24, 3
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_RPAREN
    b.ne .st_pop_bare
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x5, XOP_REG
    str x5, [x26, XO_KIND]
    mov x5, XR_ST
    str x5, [x26, XO_RCLS]
    str x1, [x26, XO_RNUM]
    add x24, x24, 4
    str x24, [x21]
    b .op_nx
.st_pop_bare:
    ldr x0, [sp], 16
.st_bare:
    mov x5, XOP_REG
    str x5, [x26, XO_KIND]
    mov x5, XR_ST
    str x5, [x26, XO_RCLS]
    str xzr, [x26, XO_RNUM]
    add x24, x24, 1
    str x24, [x21]
    b .op_nx
.try_reg_std:
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_reg
    cbz x0, .do_imm
    mov x5, XOP_REG
    str x5, [x26, XO_KIND]
    str x0, [x26, XO_RCLS]
    str x1, [x26, XO_RNUM]
    add x24, x24, 1
    str x24, [x21]
    b .op_nx

.do_imm:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    mov x25, x0
    ldr x24, [x21]
    cmp x24, x20
    b.ge .is_imm
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLON
    b.ne .is_imm
    // Far pointer seg:off
    add x24, x24, 1
    str x24, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    mov x5, XOP_FAR_PTR
    str x5,  [x26, XO_KIND]
    str x25, [x26, XO_BASE_CLS]
    str x0,  [x26, XO_BASE_NUM]
    b .op_nx
.is_imm:
    mov x5, XOP_IMM
    str x5,  [x26, XO_KIND]
    str x25, [x26, XO_BASE_CLS]

.op_nx:
    add x27, x27, 1
    ldr x24, [x21]
    cmp x24, x20
    b.ge .ops_done
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COMMA
    b.ne .ops_done
    add x24, x24, 1
    str x24, [x21]
    b .op_loop

.ops_done:
    str x27, [x23, XI_NOPS]
    mov x0, x23
    b .ret

.err_mnem:
    mov x0, x22
    ldr x1, [x23, XI_LINE]
    adr x2, .m_badins
    bl sys.diag_err
.fail:
    mov x0, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.p_lock:  byte "lock",0
.p_rep:   byte "rep",0
.p_repe:  byte "repe",0
.p_repz:  byte "repz",0
.p_repne: byte "repne",0
.p_repnz: byte "repnz",0
.p_a16:   byte "a16",0
.p_a32:   byte "a32",0
.p_a64:   byte "a64",0
.p_o16:   byte "o16",0
.p_o32:   byte "o32",0
.p_o64:   byte "o64",0
.p_short: byte "short",0
.p_near:  byte "near",0
.p_far:   byte "far",0
.p_byte:  byte "byte",0
.p_word:  byte "word",0
.p_dword:   byte "dword",0
.p_fword:   byte "fword",0
.p_qword:   byte "qword",0
.p_tword:   byte "tword",0
.p_oword:   byte "oword",0
.p_xmmword: byte "xmmword",0
.p_yword:   byte "yword",0
.p_ymmword: byte "ymmword",0
.p_zword:   byte "zword",0
.p_zmmword: byte "zmmword",0
.m_badins:  byte "malformed x86 instruction", 0

align 4
// ---- Candidate Builder & Tie-Breaker ----

// cand_consider(x0=best*, x1=cand*)
cand_consider:
    ldrb w2, [x1, XC_VALID]
    cbz w2, .ret
    ldrb w3, [x0, XC_VALID]
    cbz w3, .copy
    ldrb w4, [x1, XC_LEN]
    ldrb w5, [x0, XC_LEN]
    cmp w4, w5
    b.lo .copy
    b.hi .ret
    // Tie: lexicographic compare
    mov x6, 0
.cmp_l:
    cmp x6, x4
    b.ge .ret
    add x7, x1, XC_BYTES
    add x8, x0, XC_BYTES
    ldrb w9, [x7, x6]
    ldrb w10, [x8, x6]
    cmp w9, w10
    b.lo .copy
    b.hi .ret
    add x6, x6, 1
    b .cmp_l
.copy:
    ldr x6, [x1, 0]
    str x6, [x0, 0]
    ldr x6, [x1, 8]
    str x6, [x0, 8]
    ldr x6, [x1, 16]
    str x6, [x0, 16]
    ldr x6, [x1, 24]
    str x6, [x0, 24]
.ret:
    ret

// build_cand(x0=EmitSpec*, x1=X86Cand*) -> x0=ok(1/0)
build_cand:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0                 // es
    mov x20, x1                 // out
    str xzr, [x20, 0]
    str xzr, [x20, 8]
    str xzr, [x20, 16]
    str xzr, [x20, 24]
    add x21, x20, XC_BYTES
    mov x9, 0                   // len = 0

    ldr x4, [x19, ES_REX]
    ldr x6, [x19, ES_PFX]
    tbnz x4, 9, .emit_evex
    tbz x4, 8, .not_vex

    // ---- VEX Prefix Emission (ES_REX bit8=use_vex, 12..16=map, 18..19=pp, 20=L, 21=W, 24..27=vvvv) ----
    ldr x7, [x19, ES_MBITS]
    cmp x7, 64
    b.eq .vex_m_ok
    tst x4, 7                   // R/X/B require 64-bit
    b.ne .fail
    lsr x8, x4, 24
    and x8, x8, 15
    cmp x8, 8
    b.ge .fail
.vex_m_ok:
    // Segment override before VEX
    lsr x7, x6, 16
    and x7, x7, 255
    cbz x7, .vex_67
    sub x7, x7, 1
    adr x8, .seg_bytes
    ldrb w8, [x8, x7]
    strb w8, [x21, x9]
    add x9, x9, 1
.vex_67:
    tbz x6, 4, .vex_emit
    mov w8, 0x67
    strb w8, [x21, x9]
    add x9, x9, 1
.vex_emit:
    and x10, x4, 1              // B
    lsr x11, x4, 1
    and x11, x11, 1             // X
    lsr x12, x4, 2
    and x12, x12, 1             // R
    lsr x13, x4, 12
    and x13, x13, 31            // map
    lsr x14, x4, 18
    and x14, x14, 3             // pp
    lsr x15, x4, 20
    and x15, x15, 1             // L
    lsr x7, x4, 21
    and x7, x7, 1               // W
    lsr x8, x4, 24
    and x8, x8, 15              // vvvv
    eor x12, x12, 1             // ~R
    eor x8, x8, 15              // ~vvvv
    // 2-byte VEX (C5) when map==1 && W==0 && X==0 && B==0
    cmp x13, 1
    b.ne .vex_c4
    orr x5, x7, x11
    orr x5, x5, x10
    cbnz x5, .vex_c4
    mov w5, 0xc5
    strb w5, [x21, x9]
    add x9, x9, 1
    lsl x5, x12, 7
    orr x5, x5, x8, lsl 3
    orr x5, x5, x15, lsl 2
    orr x5, x5, x14
    strb w5, [x21, x9]
    add x9, x9, 1
    b .emit_op
.vex_c4:
    eor x11, x11, 1             // ~X
    eor x10, x10, 1             // ~B
    mov w5, 0xc4
    strb w5, [x21, x9]
    add x9, x9, 1
    lsl x5, x12, 7
    orr x5, x5, x11, lsl 6
    orr x5, x5, x10, lsl 5
    orr x5, x5, x13
    strb w5, [x21, x9]
    add x9, x9, 1
    lsl x5, x7, 7
    orr x5, x5, x8, lsl 3
    orr x5, x5, x15, lsl 2
    orr x5, x5, x14
    strb w5, [x21, x9]
    add x9, x9, 1
    b .emit_op

.emit_evex:
    // ---- EVEX Prefix Emission (ES_REX bit9=use_evex, 0=B, 1=X, 2=R, 6=R', 12..14=mm, 18..19=pp, 20..21=LL, 22=W, 24..27=vvvv, 28=V', 29..31=aaa) ----
    ldr x7, [x19, ES_MBITS]
    cmp x7, 64
    b.ne .fail
    // Segment override before EVEX
    lsr x7, x6, 16
    and x7, x7, 255
    cbz x7, .evex_67
    sub x7, x7, 1
    adr x8, .seg_bytes
    ldrb w8, [x8, x7]
    strb w8, [x21, x9]
    add x9, x9, 1
.evex_67:
    tbz x6, 4, .evex_b0
    mov w8, 0x67
    strb w8, [x21, x9]
    add x9, x9, 1
.evex_b0:
    mov w5, 0x62
    strb w5, [x21, x9]
    add x9, x9, 1
    // P0: (~R<<7) | (~X<<6) | (~B<<5) | (~R'<<4) | mm
    and x10, x4, 1              // B
    lsr x11, x4, 1
    and x11, x11, 1             // X
    lsr x12, x4, 2
    and x12, x12, 1             // R
    lsr x13, x4, 6
    and x13, x13, 1             // R'
    lsr x14, x4, 12
    and x14, x14, 3             // mm
    eor x10, x10, 1
    eor x11, x11, 1
    eor x12, x12, 1
    eor x13, x13, 1
    lsl x5, x12, 7
    orr x5, x5, x11, lsl 6
    orr x5, x5, x10, lsl 5
    orr x5, x5, x13, lsl 4
    orr x5, x5, x14
    strb w5, [x21, x9]
    add x9, x9, 1
    // P1: (W<<7) | ((~vvvv&15)<<3) | 4 | pp
    lsr x10, x4, 22
    and x10, x10, 1             // W
    lsr x11, x4, 24
    and x11, x11, 15            // vvvv
    eor x11, x11, 15
    lsr x12, x4, 18
    and x12, x12, 3             // pp
    lsl x5, x10, 7
    orr x5, x5, x11, lsl 3
    orr x5, x5, 4
    orr x5, x5, x12
    strb w5, [x21, x9]
    add x9, x9, 1
    // P2: (LL<<5) | (~V'<<3) | aaa
    lsr x10, x4, 20
    and x10, x10, 3             // LL
    lsr x11, x4, 28
    and x11, x11, 1             // V'
    eor x11, x11, 1
    lsr x12, x4, 29
    and x12, x12, 7             // aaa
    lsl x5, x10, 5
    orr x5, x5, x11, lsl 3
    orr x5, x5, x12
    strb w5, [x21, x9]
    add x9, x9, 1
    b .emit_op

.not_vex:
    and x5, x4, 0x1f            // need_rex = W|R|X|B|force
    cbz x5, .rex_ok
    ldr x7, [x19, ES_MBITS]
    cmp x7, 64
    b.ne .fail
    tst x4, 0x20                // forbid_rex (ah/ch/dh/bh)
    b.ne .fail
.rex_ok:
    lsr x7, x6, 1
    and x7, x7, 3
    cmp x7, 1
    b.ne .chk_r2
    mov w8, 0xf3
    strb w8, [x21, x9]
    add x9, x9, 1
    b .chk_seg
.chk_r2:
    cmp x7, 2
    b.ne .chk_seg
    mov w8, 0xf2
    strb w8, [x21, x9]
    add x9, x9, 1
.chk_seg:
    lsr x7, x6, 16
    and x7, x7, 255
    cbz x7, .chk_67
    sub x7, x7, 1
    adr x8, .seg_bytes
    ldrb w8, [x8, x7]
    strb w8, [x21, x9]
    add x9, x9, 1
.chk_67:
    tbz x6, 4, .chk_66
    mov w8, 0x67
    strb w8, [x21, x9]
    add x9, x9, 1
.chk_66:
    tbz x6, 3, .chk_lock
    mov w8, 0x66
    strb w8, [x21, x9]
    add x9, x9, 1
.chk_lock:
    tbz x6, 0, .chk_mpfx
    mov w7, 0xf0
    strb w7, [x21, x9]
    add x9, x9, 1
.chk_mpfx:
    lsr x7, x6, 8
    and x7, x7, 255
    cbz x7, .chk_rex
    strb w7, [x21, x9]
    add x9, x9, 1
.chk_rex:
    cbz x5, .emit_op
    and x7, x4, 15
    orr x7, x7, 0x40
    strb w7, [x21, x9]
    add x9, x9, 1
.emit_op:
    ldr x6, [x19, ES_OPLEN]
    ldr x7, [x19, ES_OP0]
    mov x8, 0
.opl:
    cmp x8, x6
    b.ge .chk_modrm
    strb w7, [x21, x9]
    add x9, x9, 1
    lsr x7, x7, 8
    add x8, x8, 1
    b .opl
.chk_modrm:
    ldr x6, [x19, ES_MODRM]
    tbz x6, 0, .emit_imm
    lsr x7, x6, 8
    and x7, x7, 3
    lsr x8, x6, 16
    and x8, x8, 7
    lsr x10, x6, 24
    and x10, x10, 7
    lsl x7, x7, 6
    orr x7, x7, x8, lsl 3
    orr x7, x7, x10
    strb w7, [x21, x9]
    add x9, x9, 1
    tbz x6, 32, .emit_disp
    lsr x7, x6, 40
    and x7, x7, 255
    strb w7, [x21, x9]
    add x9, x9, 1
.emit_disp:
    ldr x6, [x19, ES_DBYTES]
    cbz x6, .emit_imm
    ldr x7, [x19, ES_DISPU32]
    // Check disp relocation
    ldr x13, [x28, sapphire.ST_TMP_BUF]
    ldr x14, [x13, XR_DREL_OFF]
    tbz x14, 0, .disp_no_rel
    mov x7, 0
    mov w15, 1
    strb w15, [x20, XC_RL_H]
    strb w9,  [x20, XC_RL_O]
    lsr x15, x14, 8
    strb w15, [x20, XC_RL_T]
    lsr x15, x14, 16
    str x15, [x20, XC_RL_S]
    mov w15, 0
    tbz x14, 1, .disp_rl_adj
    ldr x10, [x19, ES_IBYTES]
    ldr x11, [x19, ES_I2BYTES]
    add x10, x10, x11
    add x10, x10, x6
    neg x15, x10
.disp_rl_adj:
    strb w15, [x20, XC_RL_A]
    b .push_disp
.disp_no_rel:
    ldr x8, [x19, ES_RIPREL]
    cbz x8, .push_disp
    ldr x8, [x19, ES_UNRES]
    cbnz x8, .rip_z
    // total_len = x9 + 4 + ibytes + i2bytes
    ldr x10, [x19, ES_IBYTES]
    ldr x11, [x19, ES_I2BYTES]
    add x10, x10, x11
    add x10, x10, x9
    add x10, x10, 4
    ldr x11, [x19, ES_ADDR]
    add x11, x11, x10
    ldr x12, [x19, ES_RIPTGT]
    sub x7, x12, x11
    b .push_disp
.rip_z:
    mov x7, 0
.push_disp:
    mov x8, 0
.dl:
    cmp x8, x6
    b.ge .emit_imm
    strb w7, [x21, x9]
    add x9, x9, 1
    lsr x7, x7, 8
    add x8, x8, 1
    b .dl
.emit_imm:
    ldr x6, [x19, ES_IBYTES]
    ldr x7, [x19, ES_IVAL]
    // Check imm relocation
    ldr x13, [x28, sapphire.ST_TMP_BUF]
    ldr x14, [x13, XR_IREL_OFF]
    tbz x14, 0, .imm_no_rel
    mov x7, 0
    mov w15, 1
    strb w15, [x20, XC_RL_H]
    strb w9,  [x20, XC_RL_O]
    lsr x15, x14, 8
    strb w15, [x20, XC_RL_T]
    lsr x15, x14, 16
    str x15, [x20, XC_RL_S]
    mov w15, 0
    tbz x14, 1, .imm_rl_adj
    ldr x11, [x19, ES_I2BYTES]
    add x10, x6, x11
    neg x15, x10
.imm_rl_adj:
    strb w15, [x20, XC_RL_A]
.imm_no_rel:
    mov x8, 0
.il:
    cmp x8, x6
    b.ge .emit_imm2
    strb w7, [x21, x9]
    add x9, x9, 1
    lsr x7, x7, 8
    add x8, x8, 1
    b .il
.emit_imm2:
    ldr x6, [x19, ES_I2BYTES]
    ldr x7, [x19, ES_I2VAL]
    mov x8, 0
.i2l:
    cmp x8, x6
    b.ge .ok
    strb w7, [x21, x9]
    add x9, x9, 1
    lsr x7, x7, 8
    add x8, x8, 1
    b .i2l
.ok:
    mov w4, 1
    strb w4, [x20, XC_VALID]
    strb w9, [x20, XC_LEN]
    mov x0, 1
    b .ret
.fail:
    mov x0, 0
.ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.seg_bytes: byte 0x26, 0x2e, 0x36, 0x3e, 0x64, 0x65

align 4
// Public helper: es_init(x0=es, x1=insn, x2=mode_bits)
es_init:
    mov x3, 0
.ei_z:
    cmp x3, ES_SIZE
    b.ge .ei_f
    str xzr, [x0, x3]
    add x3, x3, 8
    b .ei_z
.ei_f:
    str x2, [x0, ES_MBITS]
    ldr x3, [x28, sapphire.ST_CUR_DOLLAR]
    str x3, [x0, ES_ADDR]
    ldr x3, [x28, sapphire.ST_ALLOW_UNRES]
    str x3, [x0, ES_UNRES]
    ldr x3, [x1, XI_LOCK]
    ldr x4, [x1, XI_REP]
    orr x3, x3, x4, lsl 1
    str x3, [x0, ES_PFX]
    ldr x3, [x28, sapphire.ST_TMP_BUF]
    str xzr, [x3, XR_DREL_OFF]
    str xzr, [x3, XR_IREL_OFF]
    ret

// Helper: es_apply_osize(x0=es, x1=sz_bytes, x2=default64)
es_apply_osize:
    ldr x3, [x0, ES_MBITS]
    cmp x1, 2
    b.eq .os2
    cmp x1, 4
    b.eq .os4
    cmp x1, 8
    b.ne .ret
    cbnz x2, .ret
    ldr x4, [x0, ES_REX]
    orr x4, x4, 8               // REX.W
    str x4, [x0, ES_REX]
    ret
.os2:
    cmp x3, 16
    b.eq .ret
    ldr x4, [x0, ES_PFX]
    orr x4, x4, 8               // 66
    str x4, [x0, ES_PFX]
    ret
.os4:
    cmp x3, 16
    b.ne .ret
    ldr x4, [x0, ES_PFX]
    orr x4, x4, 8
    str x4, [x0, ES_PFX]
.ret:
    ret

// es_apply_rm_reg(x0=es, x1=rcls, x2=rnum)
es_apply_rm_reg:
    ldr x3, [x0, ES_MODRM]
    orr x3, x3, 1               // has_modrm
    orr x3, x3, 3 << 8          // mod = 3
    and x4, x2, 7
    orr x3, x3, x4, lsl 24      // rm
    str x3, [x0, ES_MODRM]
    ldr x5, [x0, ES_REX]
    cmp x2, 8
    b.lt .nb
    orr x5, x5, 1               // REX.B
.nb:
    cmp x1, XR_GP8
    b.ne .nh
    cmp x2, 4
    b.lt .nh
    orr x5, x5, 0x10            // force REX for spl..r15b
.nh:
    cmp x1, XR_GP64
    b.ne .nh2
    ldr x3, [x0, ES_MBITS]
    cmp x3, 64
    b.eq .nh2
    orr x5, x5, 0x10            // XR_GP64 illegal outside 64-bit mode (rejected by build_cand)
.nh2:
    cmp x1, XR_GP8H
    b.ne .st
    orr x5, x5, 0x20            // forbid REX
.st:
    str x5, [x0, ES_REX]
    ret

// es_apply_reg_fld(x0=es, x1=rcls, x2=rnum)
es_apply_reg_fld:
    ldr x3, [x0, ES_MODRM]
    and x4, x2, 7
    orr x3, x3, x4, lsl 16
    str x3, [x0, ES_MODRM]
    ldr x5, [x0, ES_REX]
    cmp x2, 8
    b.lt .nr
    orr x5, x5, 4               // REX.R
.nr:
    cmp x1, XR_GP8
    b.ne .nh_rf
    cmp x2, 4
    b.lt .nh_rf
    orr x5, x5, 0x10
.nh_rf:
    cmp x1, XR_GP64
    b.ne .nh_rf2
    ldr x3, [x0, ES_MBITS]
    cmp x3, 64
    b.eq .nh_rf2
    orr x5, x5, 0x10
.nh_rf2:
    cmp x1, XR_GP8H
    b.ne .st_rf
    orr x5, x5, 0x20
.st_rf:
    str x5, [x0, ES_REX]
    ret

// es_apply_rm_mem(x0=es, x1=EncMem*)
es_apply_rm_mem:
    ldr x2, [x1, EM_PACK]
    and x3, x2, 3               // mod
    lsr x4, x2, 8
    and x4, x4, 7  // rm
    lsr x5, x2, 16
    and x5, x5, 255 // sib
    lsr x6, x2, 28
    and x6, x6, 15  // disp_bytes
    ldr x7, [x0, ES_MODRM]
    orr x7, x7, 1
    orr x7, x7, x3, lsl 8
    orr x7, x7, x4, lsl 24
    ldr x8, [x1, EM_SIBFLAG]
    cbz x8, .nosib
    orr x7, x7, 1 << 32
    orr x7, x7, x5, lsl 40
.nosib:
    str x7, [x0, ES_MODRM]
    str x6, [x0, ES_DBYTES]
    ldr x7, [x1, EM_DISPU32]
    str x7, [x0, ES_DISPU32]
    ldr x7, [x1, EM_RIPREL]
    str x7, [x0, ES_RIPREL]
    ldr x7, [x1, EM_RIPTGT]
    str x7, [x0, ES_RIPTGT]
    // REX.B / REX.X
    ldr x7, [x0, ES_REX]
    tbz x2, 24, .nb
    orr x7, x7, 1
.nb:
    tbz x2, 25, .nx
    orr x7, x7, 2
.nx:
    str x7, [x0, ES_REX]
    // seg override & 67 prefix
    ldr x7, [x0, ES_PFX]
    ldr x8, [x1, EM_SEG]
    cmp x8, 0
    b.lt .noseg
    add x8, x8, 1
    orr x7, x7, x8, lsl 16
.noseg:
    ldr x8, [x1, EM_ASZ]
    ldr x9, [x0, ES_MBITS]
    cmp x8, x9
    b.eq .no67
    orr x7, x7, 0x10            // 67
.no67:
    str x7, [x0, ES_PFX]
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x7, XR_EM_OFF]
    str x8, [x7, XR_DREL_OFF]
    ret

// ---- Memory Resolver ----
// resolve_mem(x0=insn, x1=op, x2=mode_bits, x3=EncMem*) -> x0=ok(1/0)
resolve_mem:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // insn
    mov x20, x1                 // op
    mov x21, x2                 // mode_bits
    mov x22, x3                 // out EncMem*

    // Zero out EncMem
    mov x4, 0
.zl:
    cmp x4, EM_SIZE
    b.ge .zdone
    str xzr, [x22, x4]
    add x4, x4, 8
    b .zl
.zdone:
    ldr x4, [x20, XO_RCLS]      // seg_override
    str x4, [x22, EM_SEG]

    // Determine address size
    ldr x23, [x19, XI_ASZ]
    cbnz x23, .got_asz0
    mov x23, x21
.got_asz0:
    ldr x24, [x20, XO_BASE_CLS]
    ldr x25, [x20, XO_IDX_CLS]
    // Validate base register class (0, GP16, GP32, GP64, or RIP)
    mov x5, 0
    cbz x24, .chk_idx_cls
    cmp x24, XR_GP16
    b.ne .rb32
    mov x5, 16
    b .chk_idx_cls
.rb32: cmp x24, XR_GP32
    b.ne .rb64
    mov x5, 32
    b .chk_idx_cls
.rb64: cmp x24, XR_GP64
    b.ne .rbr
    mov x5, 64
    b .chk_idx_cls
.rbr:  cmp x24, XR_RIP
    b.ne .fail                  // non-addressing base register class
    mov x5, 64
.chk_idx_cls:
    // Validate index register class (0, GP16, GP32, or GP64; must match base if both present)
    cbz x25, .rbi_done
    mov x6, 0
    cmp x25, XR_GP16
    b.ne .ri32
    mov x6, 16
    b .ri_chk_m
.ri32: cmp x25, XR_GP32
    b.ne .ri64
    mov x6, 32
    b .ri_chk_m
.ri64: cmp x25, XR_GP64
    b.ne .fail                  // non-GP index register (e.g. XMM/YMM in non-VSIB mem, RIP)
    mov x6, 64
.ri_chk_m:
    cbz x5, .ri_use
    cmp x5, x6
    b.ne .fail                  // mixed base/index widths (e.g. [rax + ecx])
    b .rbi_done
.ri_use:
    mov x5, x6
.rbi_done:
    cbz x5, .got_asz
    mov x23, x5
.got_asz:
    // Validate address size against CPU mode
    cmp x23, 64
    b.ne .ga_n64
    cmp x21, 64
    b.ne .fail                  // 64-bit addressing illegal in 16/32-bit mode
    b .ga_ok
.ga_n64:
    cmp x23, 16
    b.ne .ga_ok
    cmp x21, 64
    b.eq .fail                  // 16-bit addressing illegal in 64-bit mode
    cbz x25, .ga_ok
    ldr x4, [x20, XO_SCALE]
    cmp x4, 1
    b.ne .fail                  // scaled index illegal in 16-bit addressing
.ga_ok:
    str x23, [x22, EM_ASZ]

    // Evaluate disp if present
    ldr x4, [x28, sapphire.ST_TMP_BUF]
    str xzr, [x4, XR_EM_OFF]
    mov x26, 0                  // disp_lo
    mov x27, 0                  // disp_flags (EVF_*)
    mov x9, 0                   // disp_hi
    ldr x0, [x20, XO_DISP]
    cbz x0, .disp_done
    bl expr.eval
    cbz x3, .fail
    mov x26, x0
    mov x9, x1
    mov x27, x2
    str x26, [x22, EM_RAW_LO]
    // Check explicit relocation operator: gotpcrel(sym) or tpoff(sym)
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .disp_done
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.ne .fail
    cmp x21, 64
    b.ne .fail
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    cmp x6, 0
    b.lt .fail
    cmp x4, sapphire.RELOC_OP_GOTPCREL
    b.eq .mem_gotpcrel
    cmp x4, sapphire.RELOC_OP_TPOFF
    b.ne .fail
    // tpoff(sym): not RIP-rel; record R_X86_64_TPOFF32, zero disp, force disp32
    ldr x5, [x20, XO_RNUM]
    cmp x5, XAM_REL
    b.eq .fail
    cmp x24, XR_RIP
    b.eq .fail
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x8, 1 | (elf64_obj.R_X86_64_TPOFF32 << 8)
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_EM_OFF]
    mov x26, 0
    mov x9, 0
    and x27, x27, ~sapphire.EVF_ADDR
    orr x27, x27, sapphire.EVF_LABEL_DEP
    b .disp_done
.mem_gotpcrel:
    orr x5, x24, x25
    cbnz x5, .fail
    ldr x5, [x20, XO_RNUM]
    cmp x5, XAM_ABS
    b.eq .fail
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x8, 3 | (elf64_obj.R_X86_64_GOTPCREL << 8) // has=1 | pcrel=2
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_EM_OFF]
    b .is_rip_raw
.disp_done:
    // Reject RIP as index register
    cmp x25, XR_RIP
    b.eq .fail
    // Handle explicit [rip + disp] in 64-bit mode
    cmp x24, XR_RIP
    b.ne .chk_xam_rel
    cmp x21, 64
    b.ne .fail
    cbnz x25, .fail
    tst x27, sapphire.EVF_ADDR
    b.ne .is_rip
    // Constant RIP-relative displacement: mod=0, rm=5, disp32 (no subtraction of next_ip)
    mov x0, x26
    mov x1, x9
    mov x2, x27
    mov x3, 4
    mov x4, 2
    bl imm_fits_sz
    cbz x0, .fail
    movz x5, 0x0500
    movk x5, 0x4000, lsl 16     // mod=0, rm=5, dbytes=4
    str x5, [x22, EM_PACK]
    and x26, x26, 0xffffffff
    str x26, [x22, EM_DISPU32]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret
.chk_xam_rel:
    // Check explicit [rel ...]
    ldr x4, [x20, XO_RNUM]      // addr_mode
    cmp x4, XAM_REL
    b.eq .is_rip
    // In 64-bit mode with AUTO and disp is VAL_ADDR:
    cmp x21, 64
    b.ne .not_rip64
    cbnz x4, .not_rip64         // XAM_AUTO == 0
    tst x27, sapphire.EVF_ADDR
    b.eq .not_rip64
    orr x5, x24, x25
    cbz x5, .is_rip
    // Error: [item + rbx] in 64-bit mode!
    ldr x0, [x19, XI_FILE]
    ldr x1, [x20, XO_LINE]
    adr x2, .m_rip_idx
    bl sys.diag_err
    b .fail

.is_rip:
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    mov x1, 1
    bl core.symbol_needs_reloc
    cbz x0, .is_rip_raw
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x8, 3 | (elf64_obj.R_X86_64_PC32 << 8)
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_EM_OFF]
.is_rip_raw:
    mov x5, 1
    str x5, [x22, EM_RIPREL]
    str x26, [x22, EM_RIPTGT]
    movz x5, 0x0500
    movk x5, 0x4000, lsl 16     // mod=0, rm=5, dbytes=4
    str x5, [x22, EM_PACK]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret

.not_rip64:
    // Validate displacement range against addressing width (16-bit: i16/u16, 32-bit: i32/u32, 64-bit: signed i32)
    ldr x4, [x20, XO_DISP]
    cbz x4, .disp_rng_ok
    mov x0, x26
    mov x1, x9
    mov x2, x27
    mov x3, 4
    mov x4, 0
    cmp x23, 16
    b.ne .drng_32_64
    mov x3, 2
    b .drng_chk
.drng_32_64:
    cmp x23, 64
    b.ne .drng_chk
    mov x4, 2                   // 64-bit addressing: ModRM/SIB disp32 is sign-extended [-2^31, 2^31-1]
.drng_chk:
    bl imm_fits_sz
    cbz x0, .fail
.disp_rng_ok:
    // 16-bit addressing
    cmp x23, 16
    b.ne .addr_32_64
    orr x5, x24, x25
    cbnz x5, .a16_reg
    // [disp16]
    mov x5, 1
    str x5, [x22, EM_ABS_ONLY]
    movz x5, 0x0600
    movk x5, 0x2000, lsl 16     // mod=0, rm=6, dbytes=2
    str x5, [x22, EM_PACK]
    and x26, x26, 0xffff
    str x26, [x22, EM_DISPU32]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret

.a16_reg:
    ldr x5, [x20, XO_BASE_NUM]
    ldr x6, [x20, XO_IDX_NUM]
    mov x7, -1                  // rm16
    cbnz x25, .a16_two
    cmp x5, 6
    b.ne .a16_s1
    mov x7, 4
    b .a16_disp
.a16_s1: cmp x5, 7
    b.ne .a16_s2
    mov x7, 5
    b .a16_disp
.a16_s2: cmp x5, 5
    b.ne .a16_s3
    mov x7, 6
    b .a16_disp
.a16_s3: cmp x5, 3
    b.ne .err_a16
    mov x7, 7
    b .a16_disp
.a16_two:
    cmp x5, 3
    b.ne .a16_t2
    cmp x6, 6
    b.eq .rm0
    cmp x6, 7
    b.eq .rm1
.a16_t2:
    cmp x5, 6
    b.ne .a16_t3
    cmp x6, 3
    b.eq .rm0
    cmp x6, 5
    b.eq .rm2
.a16_t3:
    cmp x5, 5
    b.ne .a16_t4
    cmp x6, 6
    b.eq .rm2
    cmp x6, 7
    b.eq .rm3
.a16_t4:
    cmp x5, 7
    b.ne .err_a16
    cmp x6, 3
    b.eq .rm1
    cmp x6, 5
    b.eq .rm3
    b .err_a16
.rm0: mov x7, 0
    b .a16_disp
.rm1: mov x7, 1
    b .a16_disp
.rm2: mov x7, 2
    b .a16_disp
.rm3: mov x7, 3
.a16_disp:
    tst x27, sapphire.EVF_LABEL_DEP
    b.ne .a16_d16
    ldr x8, [x20, XO_DISP]
    cbz x8, .a16_d0
    cbz x26, .a16_d0
    cmn x26, 128
    b.lt .a16_d16
    cmp x26, 127
    b.gt .a16_d16
    mov x8, 1                   // mod=1, dbytes=1
    mov x10, 1
    b .a16_pack
.a16_d0:
    cmp x7, 6                   // [bp] needs disp8=0
    b.ne .a16_m0
    mov x8, 1
    mov x10, 1
    mov x26, 0
    b .a16_pack
.a16_m0:
    mov x8, 0
    mov x10, 0
    b .a16_pack
.a16_d16:
    mov x8, 2
    mov x10, 2
.a16_pack:
    orr x5, x8, x7, lsl 8
    orr x5, x5, x10, lsl 28
    str x5, [x22, EM_PACK]
    str x26, [x22, EM_DISPU32]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret

.err_a16:
    ldr x0, [x19, XI_FILE]
    ldr x1, [x20, XO_LINE]
    adr x2, .m_a16
    bl sys.diag_err
    b .fail

.addr_32_64:
    // Disp-only absolute
    orr x5, x24, x25
    cbnz x5, .a32_reg
    mov x5, 1
    str x5, [x22, EM_ABS_ONLY]
    cmp x21, 64
    b.ne .a32_d32
    // 64-bit mode absolute disp32: mod=0, rm=4, sib=0x25, dbytes=4
    mov x5, 1
    str x5, [x22, EM_SIBFLAG]
    movz x5, 0x0400
    movk x5, 0x4025, lsl 16     // rm=4, sib=0x25, dbytes=4
    str x5, [x22, EM_PACK]
    str x26, [x22, EM_DISPU32]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret
.a32_d32:
    movz x5, 0x0500
    movk x5, 0x4000, lsl 16
    str x5, [x22, EM_PACK]
    str x26, [x22, EM_DISPU32]
    mov x5, 1
    str x5, [x22, EM_VALID]
    mov x0, 1
    b .ret

.a32_reg:
    ldr x5, [x20, XO_BASE_NUM]  // bnum
    ldr x6, [x20, XO_IDX_NUM]   // inum
    ldr x7, [x20, XO_SCALE]     // scale
    // scale_bits: 1->0, 2->1, 4->2, 8->3
    mov x8, 0
    cmp x7, 2
    b.ne .sc4
    mov x8, 1
    b .sc_done
.sc4: cmp x7, 4
    b.ne .sc8
    mov x8, 2
    b .sc_done
.sc8: cmp x7, 8
    b.ne .sc_done
    mov x8, 3
.sc_done:
    // If index==rsp (4), swap with base if scale==1
    cbz x25, .has_b
    cmp x6, 4
    b.ne .chk_b_empty
    cmp x7, 1
    b.ne .err_rsp_idx
    cbz x24, .idx_to_b
    cmp x5, 4
    b.eq .err_rsp_idx
    mov x10, x5
    mov x5, x6
    mov x6, x10
    b .has_b
.idx_to_b:
    mov x24, x25
    mov x5, x6
    mov x25, 0
    b .has_b

.chk_b_empty:
    cbnz x24, .has_b
    // Index only (scale > 1): SIB with base=5, mod=0, disp32
    mov x10, 1
    str x10, [x22, EM_SIBFLAG]
    and x11, x6, 7
    lsl x12, x8, 6
    orr x12, x12, x11, lsl 3
    add x12, x12, 5             // sib
    movz x13, 0x0400
    movk x13, 0x4000, lsl 16
    orr x13, x13, x12, lsl 16
    cmp x6, 8
    b.lt .nx1
    orr x13, x13, 1 << 25       // rex_x
.nx1:
    str x13, [x22, EM_PACK]
    str x26, [x22, EM_DISPU32]
    mov x10, 1
    str x10, [x22, EM_VALID]
    mov x0, 1
    b .ret

.has_b:
    mov x13, 0                  // pack
    cmp x5, 8
    b.lt .nb1
    orr x13, x13, 1 << 24       // rex_b
.nb1:
    and x14, x5, 7              // bnum & 7
    cbnz x25, .need_sib
    cmp x14, 4                  // rsp/r12 needs SIB
    b.eq .need_sib
    orr x13, x13, x14, lsl 8    // rm = bnum & 7
    b .do_disp32
.need_sib:
    mov x10, 1
    str x10, [x22, EM_SIBFLAG]
    orr x13, x13, 4 << 8        // rm = 4
    mov x11, 4                  // no index
    cbz x25, .mk_sib
    and x11, x6, 7
    cmp x6, 8
    b.lt .mk_sib
    orr x13, x13, 1 << 25       // rex_x
.mk_sib:
    lsl x12, x8, 6
    orr x12, x12, x11, lsl 3
    orr x12, x12, x14
    orr x13, x13, x12, lsl 16

.do_disp32:
    tst x27, sapphire.EVF_LABEL_DEP
    b.ne .use_d32
    ldr x10, [x20, XO_DISP]
    cbz x10, .use_d0
    // In 32-bit addressing, wrap disp mod 2^32 (sign-extend w26) so e.g. 0xffffffff -> disp8 -1
    cmp x23, 32
    b.ne .dd32_n32
    sxtw x26, w26
.dd32_n32:
    cbz x26, .use_d0
    cmn x26, 128
    b.lt .use_d32
    cmp x26, 127
    b.gt .use_d32
    orr x13, x13, 1             // mod = 1
    orr x13, x13, 1 << 28       // dbytes = 1
    b .fin_mem
.use_d0:
    cmp x14, 5                  // rbp/r13 requires disp8=0
    b.ne .fin_mem
    orr x13, x13, 1
    orr x13, x13, 1 << 28
    mov x26, 0
    b .fin_mem
.use_d32:
    orr x13, x13, 2             // mod = 2
    orr x13, x13, 4 << 28       // dbytes = 4
.fin_mem:
    str x13, [x22, EM_PACK]
    str x26, [x22, EM_DISPU32]
    mov x10, 1
    str x10, [x22, EM_VALID]
    mov x0, 1
    b .ret

.err_rsp_idx:
    ldr x0, [x19, XI_FILE]
    ldr x1, [x20, XO_LINE]
    adr x2, .m_rsp_idx
    bl sys.diag_err
.fail:
    mov x0, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.m_rip_idx: byte "cannot combine image address with base/index register in 64-bit mode (use 'lea' or '[abs ...]')", 0
.m_a16:     byte "illegal 16-bit addressing register combination", 0
.m_rsp_idx: byte "ESP/RSP cannot be used as a scaled index register", 0

align 4
// Helper: imm_fits_sz(x0=lo, x1=hi, x2=flags, x3=nbytes, x4=mode) -> x0 (1=fits, 0=overflow)
// mode: 0 = signed or unsigned, 1 = unsigned only, 2 = signed only
imm_fits_sz:
    tst x2, sapphire.EVF_UNRES
    b.ne .ifs_ok
    cmp x3, 8
    b.eq .ifs_ok
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    lsl x21, x3, 3
    mov x22, x4
    cmp x22, 1
    b.eq .ifs_u
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl sys.i128_fits_signed
    cbnz x0, .ifs_ret
    cmp x22, 2
    b.eq .ifs_ret
.ifs_u:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl sys.i128_fits_unsigned
.ifs_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.ifs_ok:
    mov x0, 1
    ret

// Helper: imm_fits_s8_for_sz(x0=lo, x1=flags, x2=op_sz) -> x0 (1=fits signed imm8 after op_sz wrap, else 0)
// Caller MUST have already validated imm_fits_sz for op_sz.
imm_fits_s8_for_sz:
    tst x1, sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
    b.ne .ifs8_no
    cmp x2, 2
    b.ne .ifs8_4
    sxth x0, w0
    b .ifs8_chk
.ifs8_4:
    cmp x2, 4
    b.ne .ifs8_chk
    sxtw x0, w0
.ifs8_chk:
    cmn x0, 128
    b.lt .ifs8_no
    cmp x0, 127
    b.gt .ifs8_no
    mov x0, 1
    ret
.ifs8_no:
    mov x0, 0
    ret

// ---- Main x86 Statement Encoder ----
// encode_stmt(x0=Stmt*, x1=emit_mode[0|1]) -> x0=size, x1=ok(1/0), x2=needs_widen(1/0)
encode_stmt:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x1, [sp, 80]       // [sp,88] = emit_mode
    // Reserve stack frame for: best(24) at +0, cand(24) at +24, es(128) at +48, mem(80) at +176, locals at +256 -> 288 bytes
    sub sp, sp, 304

    str x0, [sp, 272]           // stmt*
    // Setup eval env
    ldr x2, [x0, sapphire.SN_MOD]
    str x2, [x28, sapphire.ST_CUR_MOD]
    ldr x2, [x0, sapphire.SN_SCOPE]
    str x2, [x28, sapphire.ST_CUR_SCOPE]
    ldr x2, [x28, sapphire.ST_ORG]
    ldr x3, [x0, sapphire.SN_OFFSET]
    add x2, x2, x3
    str x2, [x28, sapphire.ST_CUR_DOLLAR]
    str x2, [sp, 280]           // insn_addr

    ldr x19, [x0, sapphire.SN_ARG1] // X86Insn*
    ldr x20, [x19, XI_MNEM]      // mnem
    ldr x21, [x0, sapphire.SN_BITS] // mode_bits
    ldr x22, [x19, XI_NOPS]      // nops
    ldr x2,  [x0, sapphire.SN_ARG2] // relaxed_wide
    str x2,  [sp, 288]

    add x23, x19, XI_OPS         // o0
    add x24, x23, XO_SIZE        // o1
    add x25, x24, XO_SIZE        // o2

    // Init best = invalid, lock_ok = 0
    str xzr, [sp, 0]
    str xzr, [sp, 296]

    // Helper: init_es initializes [sp, 48] with base fields
    // ==== 1. Zero-operand fixed instructions ====
    cbnz x22, .not_zero
    // into (0xCE) is valid only in 16/32-bit mode
    mov x0, x20
    adr x1, .k_into
    bl sys.streq
    cbz x0, .z_chk_swapgs
    cmp x21, 64
    b.eq .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xce
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish
.z_chk_swapgs:
    // swapgs (0F 01 F8), pushfq (9C), popfq (9D) are valid only in 64-bit mode
    mov x0, x20
    adr x1, .k_swapgs
    bl sys.streq
    cbnz x0, .z_need64
    mov x0, x20
    adr x1, .k_pushfq
    bl sys.streq
    cbnz x0, .z_need64
    mov x0, x20
    adr x1, .k_popfq
    bl sys.streq
    cbz x0, .z_chk_no64
.z_need64:
    cmp x21, 64
    b.ne .unsup
    b .z_chk_tbl
.z_chk_no64:
    // F3-prefixed zero-operand instructions (endbr64/32, wbnoinvd, setssbsy, saveprevssp, mcommit, UINTR)
    adr x26, .z_f3_tbl
.z_f3_l:
    ldr x1, [x26]
    cbz x1, .z_chk_no64_tbl
    mov x0, x20
    bl sys.streq
    cbnz x0, .z_f3_hit
    add x26, x26, 24
    b .z_f3_l
.z_f3_hit:
    // [x26+8] = op0|(op1<<8)|(op2<<16)|(oplen<<24), [x26+16] = flags (bit0 = 64-bit only)
    ldr x5, [x26, 16]
    tbz x5, 0, .z_f3_ok
    cmp x21, 64
    b.ne .unsup
.z_f3_ok:
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    mov x5, 0xf3
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
    ldr x4, [x26, 8]
    lsr x5, x4, 24
    and x5, x5, 7
    str x5, [sp, 64 + ES_OPLEN]
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish
.z_chk_no64_tbl:
    // Legacy 16/32-bit-only zero-op instructions (invalid in 64-bit mode)
    adr x26, .z_no64_tbl
.z_n64_l:
    ldr x1, [x26]
    cbz x1, .z_chk_tbl
    mov x0, x20
    bl sys.streq
    cbnz x0, .z_forbid64
    add x26, x26, 8
    b .z_n64_l
.z_forbid64:
    cmp x21, 64
    b.eq .unsup
.z_chk_tbl:
    adr x26, .z_tbl
.zloop:
    ldr x1, [x26]
    cbz x1, .try_simd
    mov x0, x20
    bl sys.streq
    cbnz x0, .zfound
    add x26, x26, 24
    b .zloop
.zfound:
    // [x26+8] = op0|(op1<<8)|(op2<<16)|(oplen<<24), [x26+16] = osize_req
    bl .init_es
    ldr x4, [x26, 8]
    lsr x5, x4, 24
    and x5, x5, 7
    str x5, [sp, 64 + ES_OPLEN]
    str x4, [sp, 64 + ES_OP0]
    ldr x1, [x26, 16]
    cbz x1, .z_build
    add x0, sp, 64
    mov x2, 0
    bl es_apply_osize
.z_build:
    add x0, sp, 64
    add x1, sp, 32
    bl build_cand
    mov x0, sp
    add x1, sp, 32
    bl cand_consider
    b .finish

.not_zero:
    // ==== 2. Direct & indirect JMP / CALL / Jcc / LOOP / INT / RET imm16 ====
    cmp x22, 1
    b.ne .not_1op_ctrl

    // int imm8
    mov x0, x20
    adr x1, .k_int
    bl sys.streq
    cbz x0, .chk_ret16
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x26, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xcd
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x26, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_ret16:
    mov x26, 0xc2
    mov x0, x20
    adr x1, .k_ret
    bl sys.streq
    cbnz x0, .do_ret16
    mov x0, x20
    adr x1, .k_retn
    bl sys.streq
    cbnz x0, .do_ret16
    mov x26, 0xca
    mov x0, x20
    adr x1, .k_retf
    bl sys.streq
    cbnz x0, .do_ret16
    b .chk_jmp_call
.do_ret16:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 2
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    str x26, [sp, 64 + ES_OP0]
    mov x4, 2
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_jmp_call:
    mov x26, 0                  // bit0=is_call, bit1=force_far
    mov x0, x20
    adr x1, .k_jmp
    bl sys.streq
    cbnz x0, .do_jc
    mov x0, x20
    adr x1, .k_ljmp
    bl sys.streq
    cbz x0, .chk_jc_call
    mov x26, 2
    b .do_jc
.chk_jc_call:
    mov x0, x20
    adr x1, .k_call
    bl sys.streq
    cbz x0, .chk_jc_lcall
    mov x26, 1
    b .do_jc
.chk_jc_lcall:
    mov x0, x20
    adr x1, .k_lcall
    bl sys.streq
    cbz x0, .chk_jcc
    mov x26, 3
.do_jc:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_FAR_PTR
    b.eq .jc_far
    cmp x4, XOP_IMM
    b.eq .jc_direct
    // Check if indirect far memory jmp/call (FF /5 or FF /3)
    ldr x5, [x23, XO_BRHINT]
    ldr x6, [x23, XO_SZHINT]
    mov x27, 0                  // is_far_ind
    tst x26, 2
    b.ne .jc_set_fi
    cmp x5, XBR_FAR
    b.eq .jc_set_fi
    cmp x6, 6
    b.eq .jc_set_fi
    cmp x6, 10
    b.ne .jc_ind_go
.jc_set_fi:
    mov x27, 1
.jc_ind_go:
    // Indirect jmp/call (FF /4 or FF /2, or far FF /5 or FF /3)
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .jc_ind_mem
    cbnz x27, .unsup            // far indirect cannot be register
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x9, x0                  // reg size
    cmp x21, 64
    b.ne .jcr_16_32
    cmp x9, 8
    b.ne .unsup                 // 64-bit indirect jmp/call reg requires r64
    b .jcr_emit
.jcr_16_32:
    cmp x9, 2
    b.eq .jcr_emit
    cmp x9, 4
    b.ne .unsup
.jcr_emit:
    str x9, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    ldr x9, [sp], 16
    cmp x21, 64
    b.eq .jcr_nos
    add x0, sp, 64
    mov x1, x9
    mov x2, 0
    bl es_apply_osize
.jcr_nos:
    mov x5, 1
    str x5, [sp, 64 + ES_OPLEN]
    mov x5, 0xff
    str x5, [sp, 64 + ES_OP0]
    mov x5, 4
    mov x6, 2
    tst x26, 1
    csel x5, x6, x5, ne
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.jc_ind_mem:
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x6, [x23, XO_SZHINT]
    cbnz x27, .jc_im_far_chk
    // Near indirect memory: validate size hint per CPU mode
    cbz x6, .jc_im_res
    cmp x21, 64
    b.ne .jc_im_n64
    cmp x6, 8
    b.ne .unsup
    b .jc_im_res
.jc_im_n64:
    cmp x6, 2
    b.eq .jc_im_res
    cmp x6, 4
    b.ne .unsup
    b .jc_im_res
.jc_im_far_chk:
    // Far indirect memory: none(0), dword(4)=m16:16, fword(6)=m16:32, qword(8)/tword(10)=m16:64 (64-bit only)
    cbz x6, .jc_im_res
    cmp x6, 4
    b.eq .jc_im_res
    cmp x6, 6
    b.eq .jc_im_res
    cmp x6, 8
    b.eq .jc_im_far_64
    cmp x6, 10
    b.ne .unsup
.jc_im_far_64:
    cmp x21, 64
    b.ne .unsup
.jc_im_res:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    cbnz x27, .jc_im_far_os
    // Near indirect mem: apply 66 prefix in 16/32-bit mode if SZHINT overrides default width
    cmp x21, 64
    b.eq .jc_im_op
    ldr x6, [x23, XO_SZHINT]
    cbz x6, .jc_im_op
    add x0, sp, 64
    mov x1, x6
    mov x2, 0
    bl es_apply_osize
    b .jc_im_op
.jc_im_far_os:
    // Far indirect memory operand size: dword=m16:16 (osize 2), fword=m16:32 (osize 4), tword=m16:64 (osize 8)
    ldr x6, [x23, XO_SZHINT]
    mov x1, 0
    cmp x6, 4
    b.eq .jfi_2
    cmp x6, 6
    b.eq .jfi_4
    cmp x6, 8
    b.eq .jfi_8
    cmp x6, 10
    b.eq .jfi_8
    ldr x6, [x19, XI_OSZ]
    lsr x1, x6, 3
    b .jfi_apply
.jfi_2: mov x1, 2
    b .jfi_apply
.jfi_4: mov x1, 4
    b .jfi_apply
.jfi_8: mov x1, 8
.jfi_apply:
    cbz x1, .jc_im_op
    add x0, sp, 64
    mov x2, 0
    bl es_apply_osize
.jc_im_op:
    mov x5, 1
    str x5, [sp, 64 + ES_OPLEN]
    mov x5, 0xff
    str x5, [sp, 64 + ES_OP0]
    mov x5, 4
    mov x6, 2
    tst x26, 1
    csel x5, x6, x5, ne
    add x5, x5, x27             // +1 -> /5 (far jmp) or /3 (far call)
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.jc_far:
    cmp x21, 64
    b.eq .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0                 // seg
    ldr x0, [x23, XO_BASE_NUM]
    bl expr.eval
    cbz x3, .fail
    mov x25, x0                 // off (callee-saved x25!)
    bl .init_es
    // Determine offset size (2 or 4): default mode_bits/8, overridden by szhint or o16/o32
    lsr x1, x21, 3
    ldr x4, [x23, XO_SZHINT]
    cmp x4, 2
    b.eq .jcf_2
    cmp x4, 4
    b.eq .jcf_4
    cmp x4, 6
    b.eq .jcf_4
    ldr x4, [x19, XI_OSZ]
    cmp x4, 16
    b.eq .jcf_2
    cmp x4, 32
    b.eq .jcf_4
    b .jcf_sz_ok
.jcf_2: mov x1, 2
    b .jcf_sz_ok
.jcf_4: mov x1, 4
.jcf_sz_ok:
    mov x24, x1                 // save off_bytes in x24 (callee-saved)
    add x0, sp, 64
    mov x2, 0
    bl es_apply_osize
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xea
    mov x5, 0x9a
    tst x26, 1
    csel x4, x5, x4, ne
    str x4, [sp, 64 + ES_OP0]
    str x24, [sp, 64 + ES_IBYTES]
    str x25, [sp, 64 + ES_IVAL]
    mov x4, 2
    str x4, [sp, 64 + ES_I2BYTES]
    str x27, [sp, 64 + ES_I2VAL]
    b .build_and_finish

.jc_direct:
    tst x26, 2
    b.ne .unsup                 // ljmp/lcall cannot be near direct
    and x26, x26, 1
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0                 // target
    mov x9, x2                  // flags (bit2=unres)
    // Check PLT reloc op or symbol needing relocation
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .jc_chk_srel
    cmp x4, sapphire.RELOC_OP_PLT
    b.ne .unsup
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.ne .unsup
    b .jc_need_rel
.jc_chk_srel:
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    mov x1, 1
    str x9, [sp, -16]!
    bl core.symbol_needs_reloc
    ldr x9, [sp], 16
    cbz x0, .jc_local
.jc_need_rel:
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_SHORT
    b.eq .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xe9
    mov x5, 0xe8
    cmp x26, 0
    csel x4, x5, x4, ne
    str x4, [sp, 64 + ES_OP0]
    mov x4, 4
    str x4, [sp, 64 + ES_IBYTES]
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x8, 3 | (elf64_obj.R_X86_64_PLT32 << 8)
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_IREL_OFF]
    b .build_and_finish
.jc_local:
    // Decide short vs near
    cbnz x26, .jc_near          // call is always near
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_SHORT
    b.eq .jc_short
    cmp x4, XBR_NEAR
    b.eq .jc_near
    ldr x5, [sp, 288]           // relaxed_wide
    cbnz x5, .jc_near
.jc_short:
    mov x10, 0                  // rel
    tst x9, sapphire.EVF_UNRES
    b.ne .jc_short_em
    ldr x11, [sp, 280]
    add x11, x11, 2
    sub x10, x27, x11
    cmn x10, 128
    b.lt .jc_ovf
    cmp x10, 127
    b.le .jc_short_em
.jc_ovf:
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_AUTO
    b.ne .err_br_rng
    ldr x5, [sp, 304 + 88]      // emit_mode
    cbnz x5, .err_br_rng
    // Signal needs_widen = 1!
    mov x0, 2
    mov x1, 1
    mov x2, 1
    b .ret_direct
.jc_short_em:
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xeb
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish
.jc_near:
    mov x11, 4
    mov x12, 2
    cmp x21, 16
    csel x11, x12, x11, eq      // rel_bytes = 2 or 4
    mov x10, 0
    tst x9, sapphire.EVF_UNRES
    b.ne .jc_near_em
    ldr x12, [sp, 280]
    add x12, x12, 1
    add x12, x12, x11
    sub x10, x27, x12
.jc_near_em:
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xe9
    mov x5, 0xe8
    cmp x26, 0
    csel x4, x5, x4, ne
    str x4, [sp, 64 + ES_OP0]
    str x11, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_jcc:
    ldrb w4, [x20]
    cmp w4, 'j'
    b.ne .chk_loop
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .not_1op_ctrl
    add x0, x20, 1
    bl parse_cc
    cmp x0, 0
    b.lt .chk_loop
    mov x26, x0                 // cc (0..15)
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0                 // target
    mov x9, x2                  // flags
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .jcc_chk_srel
    cmp x4, sapphire.RELOC_OP_PLT
    b.ne .unsup
    b .jcc_need_rel
.jcc_chk_srel:
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    mov x1, 1
    str x9, [sp, -16]!
    bl core.symbol_needs_reloc
    ldr x9, [sp], 16
    cbz x0, .jcc_local
.jcc_need_rel:
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_SHORT
    b.eq .unsup
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    add x4, x26, 0x80
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    mov x4, 4
    str x4, [sp, 64 + ES_IBYTES]
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x8, 3 | (elf64_obj.R_X86_64_PLT32 << 8)
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_IREL_OFF]
    b .build_and_finish
.jcc_local:
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_SHORT
    b.eq .jcc_short
    cmp x4, XBR_NEAR
    b.eq .jcc_near
    ldr x5, [sp, 288]
    cbnz x5, .jcc_near
.jcc_short:
    mov x10, 0
    tst x9, sapphire.EVF_UNRES
    b.ne .jcc_short_em
    ldr x11, [sp, 280]
    add x11, x11, 2
    sub x10, x27, x11
    cmn x10, 128
    b.lt .jcc_ovf
    cmp x10, 127
    b.le .jcc_short_em
.jcc_ovf:
    ldr x4, [x23, XO_BRHINT]
    cmp x4, XBR_AUTO
    b.ne .err_br_rng
    ldr x5, [sp, 304 + 88]
    cbnz x5, .err_br_rng
    mov x0, 2
    mov x1, 1
    mov x2, 1
    b .ret_direct
.jcc_short_em:
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    add x4, x26, 0x70
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish
.jcc_near:
    mov x11, 4
    mov x12, 2
    cmp x21, 16
    csel x11, x12, x11, eq
    mov x10, 0
    tst x9, sapphire.EVF_UNRES
    b.ne .jcc_near_em
    ldr x12, [sp, 280]
    add x12, x12, 2
    add x12, x12, x11
    sub x10, x27, x12
.jcc_near_em:
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    add x4, x26, 0x80
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    str x11, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_loop:
    // loop(E2), loope/loopz(E1), loopne/loopnz(E0), jcxz/jecxz/jrcxz(E3 + optional 67)
    mov x26, 0                  // opcode
    mov x27, 0                  // need_67
    mov x0, x20
    adr x1, .k_loop
    bl sys.streq
    cbnz x0, .lp_e2
    mov x0, x20
    adr x1, .k_loope
    bl sys.streq
    cbnz x0, .lp_e1
    mov x0, x20
    adr x1, .k_loopz
    bl sys.streq
    cbnz x0, .lp_e1
    mov x0, x20
    adr x1, .k_loopne
    bl sys.streq
    cbnz x0, .lp_e0
    mov x0, x20
    adr x1, .k_loopnz
    bl sys.streq
    cbnz x0, .lp_e0
    mov x0, x20
    adr x1, .k_jcxz
    bl sys.streq
    cbnz x0, .lp_jcxz
    mov x0, x20
    adr x1, .k_jecxz
    bl sys.streq
    cbnz x0, .lp_jecxz
    mov x0, x20
    adr x1, .k_jrcxz
    bl sys.streq
    cbnz x0, .lp_jrcxz
    // xbegin rel16/rel32 (C7 F8 rel16/32)
    mov x0, x20
    adr x1, .k_xbegin
    bl sys.streq
    cbz x0, .not_1op_ctrl
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x11, 4
    mov x12, 2
    cmp x21, 16
    csel x11, x12, x11, eq
    mov x10, 0
    tst x2, sapphire.EVF_UNRES
    b.ne .xb_em
    ldr x12, [sp, 280]
    add x12, x12, 2
    add x12, x12, x11
    sub x10, x27, x12
.xb_em:
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xf8c7
    str x4, [sp, 64 + ES_OP0]
    str x11, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish
.lp_jrcxz:
    cmp x21, 64
    b.ne .unsup
    mov x26, 0xe3
    b .lp_go
.lp_jcxz:
    cmp x21, 64
    b.eq .unsup
    mov x26, 0xe3
    cmp x21, 32
    cset x27, eq
    b .lp_go
.lp_jecxz:
    mov x26, 0xe3
    cmp x21, 32
    cset x27, ne
    b .lp_go
.lp_e2: mov x26, 0xe2
    b .lp_go
.lp_e1: mov x26, 0xe1
    b .lp_go
.lp_e0: mov x26, 0xe0
.lp_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x10, 0
    tst x2, sapphire.EVF_UNRES
    b.ne .lp_em
    ldr x11, [sp, 280]
    add x11, x11, 2
    add x11, x11, x27           // +1 if 0x67 prefix
    sub x10, x0, x11
    cmn x10, 128
    b.lt .err_br_rng
    cmp x10, 127
    b.gt .err_br_rng
.lp_em:
    bl .init_es
    cbz x27, .lp_no67
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, 0x10            // ES_PFX bit4 = has_67
    str x4, [sp, 64 + ES_PFX]
.lp_no67:
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    str x26, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish

.err_br_rng:
    ldr x0, [x19, XI_FILE]
    ldr x1, [x23, XO_LINE]
    adr x2, .m_br_rng
    bl sys.diag_err
    b .fail

.not_1op_ctrl:
    // ==== 3. MOV / MOVABS (2 ops) ====
    cmp x22, 2
    b.ne .not_mov
    mov x0, x20
    adr x1, .k_movabs
    bl sys.streq
    cbz x0, .chk_mov_mnem
    // movabs r64, imm64  OR  movabs al/ax/eax/rax, [moffs64]  OR  movabs [moffs64], al/ax/eax/rax
    cmp x21, 64
    b.ne .unsup
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mabs_st
    cmp x5, XOP_MEM
    b.eq .mabs_ld
    cmp x5, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    cmp x0, XR_GP64
    b.ne .unsup
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    bl .init_es
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    ldr x7, [x23, XO_RNUM]
    and x8, x7, 7
    add x6, x8, 0xb8
    str x6, [sp, 64 + ES_OP0]
    cmp x7, 8
    b.lt .mabs_nb
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 1
    str x8, [sp, 64 + ES_REX]
.mabs_nb:
    mov x6, 8
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish
.mabs_ld:
    mov x26, 0xa0               // load: A0/A1
    mov x27, x23                // rop
    mov x9, x24                 // mop
    b .mabs_moffs
.mabs_st:
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_REG
    b.ne .unsup
    mov x26, 0xa2               // store: A2/A3
    mov x27, x24                // rop
    mov x9, x23                 // mop
.mabs_moffs:
    // Must be AL/AX/EAX/RAX and memory must have no base/index
    ldr x4, [x27, XO_RNUM]
    cbnz x4, .unsup
    ldr x4, [x27, XO_RCLS]
    cmp x4, XR_GP8H
    b.eq .unsup
    mov x0, x4
    bl is_gp
    cbz x0, .unsup
    ldr x4, [x9, XO_BASE_CLS]
    cbnz x4, .unsup
    ldr x4, [x9, XO_IDX_CLS]
    cbnz x4, .unsup
    ldr x0, [x9, XO_DISP]
    cbz x0, .unsup
    str x9, [sp, -16]!
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .fail
    mov x10, x0                 // moffs value
    ldr x0, [x27, XO_RCLS]
    bl reg_size
    mov x11, x0                 // op size 1/2/4/8
    mov x0, x9
    mov x1, x11
    bl check_mem_sz
    cbz x0, .unsup
    stp x9, x10, [sp, -32]!
    str x11, [sp, 16]
    bl .init_es_off32
    add x0, sp, 96
    ldr x1, [sp, 16]
    mov x2, 0
    bl es_apply_osize
    ldp x9, x10, [sp, 0]
    ldr x11, [sp, 16]
    add sp, sp, 32
    // Segment override if present
    ldr x4, [x9, XO_RCLS]
    cmp x4, 0
    b.lt .mabs_nseg
    add x4, x4, 1
    ldr x5, [sp, 64 + ES_PFX]
    orr x5, x5, x4, lsl 16
    str x5, [sp, 64 + ES_PFX]
.mabs_nseg:
    // Address size: 8 by default, 4 if a32 prefix
    mov x4, 8
    ldr x5, [x19, XI_ASZ]
    cmp x5, 32
    b.ne .mabs_a8
    mov x4, 4
    ldr x5, [sp, 64 + ES_PFX]
    orr x5, x5, 0x10
    str x5, [sp, 64 + ES_PFX]
.mabs_a8:
    mov x5, 1
    str x5, [sp, 64 + ES_OPLEN]
    cmp x11, 1
    cinc x26, x26, ne           // A0/A2 for 8-bit, A1/A3 for 16/32/64-bit
    str x26, [sp, 64 + ES_OP0]
    str x4, [sp, 64 + ES_IBYTES]
    str x10, [sp, 64 + ES_IVAL]
    b .build_and_finish
.chk_mov_mnem:
    mov x0, x20
    adr x1, .k_mov
    bl sys.streq
    cbz x0, .not_mov

    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]

    // mov sreg, r16/32/64 or m16 (CS cannot be destination)
    cmp x4, XOP_REG
    b.ne .mov_ns0
    ldr x6, [x23, XO_RCLS]
    cmp x6, XR_SEG
    b.ne .mov_ns0
    ldr x6, [x23, XO_RNUM]
    cmp x6, 1
    b.eq .unsup                 // mov cs, r/m is invalid
    cmp x5, XOP_REG
    b.eq .mov_sr_r
    cmp x5, XOP_MEM
    b.ne .unsup
    mov x0, x24
    mov x1, 2
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x8e
    str x6, [sp, 64 + ES_OP0]
    ldr x6, [x23, XO_RNUM]
    lsl x6, x6, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.mov_sr_r:
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x8e
    str x6, [sp, 64 + ES_OP0]
    ldr x6, [x23, XO_RNUM]
    lsl x6, x6, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.mov_ns0:
    // mov r/m16, sreg
    cmp x5, XOP_REG
    b.ne .mov_ns1
    ldr x6, [x24, XO_RCLS]
    cmp x6, XR_SEG
    b.ne .mov_ns1
    cmp x4, XOP_REG
    b.eq .mov_r_sr
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x23
    mov x1, 2
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x8c
    str x6, [sp, 64 + ES_OP0]
    ldr x6, [x24, XO_RNUM]
    lsl x6, x6, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.mov_r_sr:
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    bl .init_es
    mov x1, x26
    add x0, sp, 64
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x8c
    str x6, [sp, 64 + ES_OP0]
    ldr x6, [x24, XO_RNUM]
    lsl x6, x6, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.mov_ns1:
    // mov r, crN/drN and mov crN/drN, r
    cmp x4, XOP_REG
    b.ne .mov_chk_rm
    cmp x5, XOP_REG
    b.ne .mov_chk_ri
    ldr x6, [x23, XO_RCLS]
    ldr x7, [x24, XO_RCLS]
    cmp x6, XR_CR
    b.eq .mov_cr_r
    cmp x6, XR_DR
    b.eq .mov_dr_r
    cmp x7, XR_CR
    b.eq .mov_r_cr
    cmp x7, XR_DR
    b.eq .mov_r_dr
    b .mov_rr_gp
.mov_cr_r:
    mov x26, 0x22               // 0F 22: mov crN, r (o0=ctrl, o1=gp)
    b .mov_cd_go
.mov_dr_r:
    mov x26, 0x23               // 0F 23: mov drN, r (o0=ctrl, o1=gp)
    b .mov_cd_go
.mov_r_cr:
    mov x26, 0x20               // 0F 20: mov r, crN (o0=gp, o1=ctrl)
    b .mov_cd_go
.mov_r_dr:
    mov x26, 0x21               // 0F 21: mov r, drN (o0=gp, o1=ctrl)
.mov_cd_go:
    // ctrl op in x9, gp op in x10
    tst x26, 2
    csel x9, x23, x24, ne       // ctrl
    csel x10, x24, x23, ne      // gp
    ldr x6, [x10, XO_RCLS]
    cmp x21, 64
    b.eq .mov_cd_64
    cmp x6, XR_GP32
    b.ne .unsup
    ldr x7, [x9, XO_RNUM]
    cmp x7, 8
    b.ge .unsup                 // CR8 requires 64-bit mode
    b .mov_cd_em
.mov_cd_64:
    cmp x6, XR_GP64
    b.ne .unsup
.mov_cd_em:
    bl .init_es
    tst x26, 2
    csel x9, x23, x24, ne       // ctrl
    csel x10, x24, x23, ne      // gp
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x26, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    ldr x7, [x9, XO_RNUM]
    and x8, x7, 7
    lsl x8, x8, 16
    str x8, [sp, 64 + ES_MODRM]
    cmp x7, 8
    b.lt .mov_cd_rm
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 4               // REX.R for CR8
    str x8, [sp, 64 + ES_REX]
.mov_cd_rm:
    add x0, sp, 64
    ldr x1, [x10, XO_RCLS]
    ldr x2, [x10, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.mov_rr_gp:
    // mov reg, reg — canonical MR form 88/89 (r/m=o0, reg=o1) matching llvm-mc & GNU as
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x89
    mov x7, 0x88
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    b .build_and_finish

.mov_chk_ri:
    cmp x5, XOP_IMM
    b.ne .mov_reg_mem
    // mov reg, imm
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0 // sz
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0                 // imm.lo
    mov x9, x1                  // imm.hi
    mov x10, x2                 // flags
    // Check relocatable immediate (mov r64/r32, sym [+ addend])
    stp x9, x10, [sp, -16]!
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    mov x1, 0                   // is_pc_rel = false
    bl core.symbol_needs_reloc
    ldp x9, x10, [sp], 16
    cbz x0, .mri_no_rel
    cmp x26, 4
    b.eq .mri_rel_ok
    cmp x26, 8
    b.ne .unsup
.mri_rel_ok:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    ldr x7, [x23, XO_RNUM]
    and x8, x7, 7
    add x6, x8, 0xb8
    str x6, [sp, 64 + ES_OP0]
    cmp x7, 8
    b.lt .mri_rel_nb
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 1
    str x8, [sp, 64 + ES_REX]
.mri_rel_nb:
    str x26, [sp, 64 + ES_IBYTES]
    ldr x6, [x28, sapphire.ST_EV_RSYM]
    ldr x7, [x28, sapphire.ST_TMP_BUF]
    ldr x8, [x28, sapphire.ST_EV_RADD]
    str x8, [x7, XR_ADD_OFF]
    mov x4, elf64_obj.R_X86_64_32
    mov x5, elf64_obj.R_X86_64_64
    cmp x26, 8
    csel x4, x5, x4, eq
    mov x8, 1
    orr x8, x8, x4, lsl 8
    orr x8, x8, x6, lsl 16
    str x8, [x7, XR_IREL_OFF]
    b .build_and_finish
.mri_no_rel:
    // Validate immediate width for 8/16/32-bit destinations
    cmp x26, 8
    b.eq .mri_range_ok
    stp x9, x10, [sp, -16]!
    mov x0, x27
    mov x1, x9
    mov x2, x10
    mov x3, x26
    mov x4, 0
    bl imm_fits_sz
    ldp x9, x10, [sp], 16
    cbz x0, .unsup
.mri_range_ok:
    // Candidate 1: B0+rb / B8+rd imm (full width)
    stp x9, x10, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    add x0, sp, 80
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 80 + ES_OPLEN]
    mov x6, 0xb8
    mov x7, 0xb0
    cmp x26, 1
    csel x6, x7, x6, eq
    ldr x7, [x23, XO_RNUM]
    and x8, x7, 7
    add x6, x6, x8
    str x6, [sp, 80 + ES_OP0]
    ldr x8, [sp, 80 + ES_REX]
    cmp x7, 8
    b.lt .mri_nb
    orr x8, x8, 1
.mri_nb:
    ldr x11, [x23, XO_RCLS]
    cmp x11, XR_GP8
    b.ne .mri_nh
    cmp x7, 4
    b.lt .mri_nh
    orr x8, x8, 0x10
.mri_nh:
    cmp x11, XR_GP8H
    b.ne .mri_sr
    orr x8, x8, 0x20
.mri_sr:
    str x8, [sp, 80 + ES_REX]
    str x26, [sp, 80 + ES_IBYTES]
    str x27, [sp, 80 + ES_IVAL]
    add x0, sp, 80
    add x1, sp, 48
    bl build_cand
    add x0, sp, 16
    add x1, sp, 48
    bl cand_consider
    ldp x9, x10, [sp], 16
    // Candidate 2: for 64-bit reg with NON-label-dep literal fitting signed 32-bit -> C7 /0 id (7 bytes!)
    cmp x26, 8
    b.ne .finish
    tst x10, sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
    b.ne .finish
    mov x0, x27
    mov x1, x9
    mov x2, 32
    bl sys.i128_fits_signed
    cbz x0, .finish
    bl .init_es
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xc7
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    mov x6, 4
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.mov_reg_mem:
    cmp x5, XOP_MEM
    b.ne .unsup
    mov x26, 1                  // load = 1
    mov x27, x23                // rop
    mov x9, x24                 // mop
    b .mov_rm_go
.mov_chk_rm:
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_REG
    b.ne .mov_mem_imm
    mov x26, 0                  // load = 0
    mov x27, x24                // rop
    mov x9, x23                 // mop
.mov_rm_go:
    ldr x0, [x27, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x10, x0
    mov x0, x9
    mov x1, x10
    bl check_mem_sz
    cbz x0, .unsup
    stp x9, x10, [sp, -16]!
    mov x0, x19
    mov x1, x9
    mov x2, x21
    add x3, sp, 208
    bl resolve_mem
    ldp x9, x10, [sp], 16
    cbz x0, .fail
    // In 16/32-bit mode, consider shorter moffs A0..A3 when acc (AL/AX/EAX) and abs-only mem
    cmp x21, 64
    b.eq .mrm_modrm
    ldr x4, [sp, 192 + EM_ABS_ONLY]
    cbz x4, .mrm_modrm
    ldr x4, [x27, XO_RNUM]
    cbnz x4, .mrm_modrm
    ldr x4, [x27, XO_RCLS]
    cmp x4, XR_GP8H
    b.eq .mrm_modrm
    str x10, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    add x0, sp, 80
    ldr x1, [sp, 0]
    mov x2, 0
    bl es_apply_osize
    ldr x10, [sp], 16
    // Apply segment override & 0x67 from resolved EncMem
    ldr x4, [sp, 192 + EM_SEG]
    cmp x4, 0
    b.lt .mrm_mf_ns
    add x4, x4, 1
    ldr x5, [sp, 64 + ES_PFX]
    orr x5, x5, x4, lsl 16
    str x5, [sp, 64 + ES_PFX]
.mrm_mf_ns:
    ldr x4, [sp, 192 + EM_ASZ]
    cmp x4, x21
    b.eq .mrm_mf_na
    ldr x5, [sp, 64 + ES_PFX]
    orr x5, x5, 0x10
    str x5, [sp, 64 + ES_PFX]
.mrm_mf_na:
    mov x5, 1
    str x5, [sp, 64 + ES_OPLEN]
    mov x6, 0xa2                // store: A2/A3
    mov x7, 0xa0                // load: A0/A1
    cbnz x26, .mrm_mf_ld
    b .mrm_mf_op
.mrm_mf_ld:
    mov x6, x7
.mrm_mf_op:
    cmp x10, 1
    cinc x6, x6, ne
    str x6, [sp, 64 + ES_OP0]
    lsr x4, x4, 3               // 2 or 4 bytes
    str x4, [sp, 64 + ES_IBYTES]
    ldr x5, [sp, 192 + EM_RAW_LO]
    str x5, [sp, 64 + ES_IVAL]
    str x10, [sp, -16]!
    add x0, sp, 80
    add x1, sp, 48
    bl build_cand
    add x0, sp, 16
    add x1, sp, 48
    bl cand_consider
    ldr x10, [sp], 16
.mrm_modrm:
    bl .init_es
    add x0, sp, 64
    mov x1, x10
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    cbnz x26, .mrm_ld
    mov x6, 0x89
    mov x7, 0x88
    cmp x10, 1
    csel x6, x7, x6, eq
    b .mrm_op
.mrm_ld:
    mov x6, 0x8b
    mov x7, 0x8a
    cmp x10, 1
    csel x6, x7, x6, eq
.mrm_op:
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x27, XO_RCLS]
    ldr x2, [x27, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.mov_mem_imm:
    cmp x5, XOP_IMM
    b.ne .unsup
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, x26
    mov x4, 0
    cmp x26, 8
    b.ne .mmi_chk
    mov x3, 4
    mov x4, 2
.mmi_chk:
    bl imm_fits_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xc7
    mov x7, 0xc6
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.err_ambig:
    ldr x0, [x19, XI_FILE]
    ldr x1, [x23, XO_LINE]
    adr x2, .m_ambig
    bl sys.diag_err
    b .fail

.not_mov:
    // ==== 4. ALU Group 1 (add/or/adc/sbb/and/sub/xor/cmp) ====
    cmp x22, 2
    b.ne .not_alu
    adr x26, .alu_tbl
    mov x27, 0
.al_lp:
    cmp x27, 8
    b.ge .not_alu
    ldr x1, [x26, x27, lsl 3]
    mov x0, x20
    bl sys.streq
    cbnz x0, .alu_hit
    add x27, x27, 1
    b .al_lp
.alu_hit:
    // x27 = alu_op (0..7), base_op = x27 * 8
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .alu_mr
    cmp x5, XOP_REG
    b.ne .alu_chk_ri
    // reg, reg: validate both are GP and same size; emit canonical MR form (base+0/1) matching llvm-mc & GNU as
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 3
    cmp x26, 1
    cinc x6, x6, ne
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    b .build_and_finish

.alu_chk_ri:
    cmp x5, XOP_IMM
    b.eq .alu_imm
    cmp x5, XOP_MEM
    b.ne .unsup
    // reg, mem (base + 2/3)
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    mov x0, x24
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 3
    add x6, x6, 2
    cmp x26, 1
    cinc x6, x6, ne
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.alu_mr:
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_IMM
    b.eq .alu_imm
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    mov x0, x23
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    cmp x27, 7                  // cmp is NOT lockable
    b.eq .alu_mr_nl
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1
.alu_mr_nl:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 3
    cmp x26, 1
    cinc x6, x6, ne
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.alu_imm:
    // o0 = reg or mem, o1 = imm
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .ai_mem
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    b .ai_eval
.ai_mem:
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    cmp x27, 7                  // cmp is NOT lockable
    b.eq .ai_eval
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1
.ai_eval:
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    // Save imm.lo(x0), imm.hi(x1), flags(x2) on stack
    stp x0, x1, [sp, -32]!
    str x2, [sp, 16]
    // Validate immediate width
    mov x3, x26
    mov x4, 0
    cmp x26, 8
    b.ne .ai_rng_chk
    mov x3, 4
    mov x4, 2
.ai_rng_chk:
    bl imm_fits_sz
    cbnz x0, .ai_rng_ok
    add sp, sp, 32
    b .unsup
.ai_rng_ok:
    ldp x0, x1, [sp, 0]
    ldr x2, [sp, 16]
    // Candidate A: 83 /alu ib if sz>=2 && !label_dep && !unres && fits_signed(8) (mod op_sz for 16/32)
    cmp x26, 2
    b.lt .ai_acc
    mov x1, x2
    mov x2, x26
    bl imm_fits_s8_for_sz
    cbz x0, .ai_acc
    add sp, sp, 32
    sub sp, sp, 32
    bl .init_es_off32
    add x0, sp, 96
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 96 + ES_OPLEN]
    mov x6, 0x83
    str x6, [sp, 96 + ES_OP0]
    lsl x6, x27, 16
    str x6, [sp, 96 + ES_MODRM]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .ai_a_m
    add x0, sp, 96
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .ai_a_b
.ai_a_m:
    add x0, sp, 96
    add x1, sp, 224
    bl es_apply_rm_mem
.ai_a_b:
    mov x6, 1
    str x6, [sp, 96 + ES_IBYTES]
    ldr x6, [sp, 0]
    str x6, [sp, 96 + ES_IVAL]
    add x0, sp, 96
    add x1, sp, 64
    bl build_cand
    add x0, sp, 32
    add x1, sp, 64
    bl cand_consider

.ai_acc:
    // Candidate B: short acc (base+4/5) if o0 is AL/AX/EAX/RAX
    // For 16-bit AX with imm8, prefer 83 /alu ib (Candidate A) if already valid to match llvm-mc/gas
    cmp x26, 2
    b.ne .ai_acc_go
    ldrb w4, [sp, 32 + XC_VALID]
    cbnz w4, .ai_gen
.ai_acc_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .ai_gen
    ldr x5, [x23, XO_RNUM]
    cbnz x5, .ai_gen
    ldr x5, [x23, XO_RCLS]
    cmp x5, XR_GP8H
    b.eq .ai_gen
    bl .init_es_off32
    add x0, sp, 96
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 96 + ES_OPLEN]
    lsl x6, x27, 3
    add x6, x6, 4
    cmp x26, 1
    cinc x6, x6, ne
    str x6, [sp, 96 + ES_OP0]
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 96 + ES_IBYTES]
    ldr x6, [sp, 0]
    str x6, [sp, 96 + ES_IVAL]
    add x0, sp, 96
    add x1, sp, 64
    bl build_cand
    add x0, sp, 32
    add x1, sp, 64
    bl cand_consider

.ai_gen:
    // Candidate C: 80/81 /alu imm
    bl .init_es_off32
    add x0, sp, 96
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 96 + ES_OPLEN]
    mov x6, 0x81
    mov x7, 0x80
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 96 + ES_OP0]
    lsl x6, x27, 16
    str x6, [sp, 96 + ES_MODRM]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .ai_c_m
    add x0, sp, 96
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .ai_c_b
.ai_c_m:
    add x0, sp, 96
    add x1, sp, 224
    bl es_apply_rm_mem
.ai_c_b:
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 96 + ES_IBYTES]
    ldr x6, [sp, 0]
    str x6, [sp, 96 + ES_IVAL]
    add x0, sp, 96
    add x1, sp, 64
    bl build_cand
    add x0, sp, 32
    add x1, sp, 64
    bl cand_consider
    add sp, sp, 32
    b .finish

.not_alu:
    // ==== 5. TEST, LEA, MOVZX, MOVSX, MOVSXD, BSF, BSR, CMOVcc, IMUL, SHIFTS ====
    cmp x22, 2
    b.ne .chk_1op_ops

    // test r/m, r  OR  test r, m  OR  test r/m, imm
    mov x0, x20
    adr x1, .k_test
    bl sys.streq
    cbz x0, .chk_lea
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_IMM
    b.eq .tst_imm
    cmp x4, XOP_MEM
    b.eq .tst_rm_rev
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    mov x26, x0
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .tst_mr_go
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
.tst_mr_go:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x85
    mov x7, 0x84
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .tst_m
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.tst_m:
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x23
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.tst_rm_rev:
    // test r, m (commutative alias for test m, r)
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0
    mov x0, x24
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x85
    mov x7, 0x84
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.tst_imm:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .tsti_m
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    b .tsti_ev
.tsti_m:
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.tsti_ev:
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0                 // imm
    mov x3, x26
    mov x4, 0
    cmp x26, 8
    b.ne .tsti_rng
    mov x3, 4
    mov x4, 2                   // 64-bit test imm is sign-extended imm32
.tsti_rng:
    bl imm_fits_sz
    cbz x0, .unsup
    // Candidate 1: short accumulator form A8/A9 when o0 is al/ax/eax/rax
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .tsti_f6
    ldr x5, [x23, XO_RNUM]
    cbnz x5, .tsti_f6
    ldr x5, [x23, XO_RCLS]
    cmp x5, XR_GP8H
    b.eq .tsti_f6
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xa9
    mov x7, 0xa8
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    add x1, sp, 32
    bl build_cand
    mov x0, sp
    add x1, sp, 32
    bl cand_consider
.tsti_f6:
    // Candidate 2: F6 /0 ib or F7 /0 iw/id
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xf7
    mov x7, 0xf6
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .tsti_f6m
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .tsti_f6i
.tsti_f6m:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
.tsti_f6i:
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_lea:
    mov x0, x20
    adr x1, .k_lea
    bl sys.streq
    cbz x0, .chk_movzx
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x8d
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_movzx:
    mov x0, x20
    adr x1, .k_movzx
    bl sys.streq
    cbnz x0, .do_mzx
    mov x0, x20
    adr x1, .k_movsx
    bl sys.streq
    cbnz x0, .do_msx
    mov x0, x20
    adr x1, .k_movsxd
    bl sys.streq
    cbnz x0, .do_msxd
    b .chk_bsf
.do_mzx: mov x27, 0xb6
    b .mzx_go
.do_msx: mov x27, 0xbe
.mzx_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mzx_chk_m
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 1
    b.eq .mzx_ssz
    cmp x0, 2
    b.ne .unsup
    b .mzx_ssz
.mzx_chk_m:
    cmp x4, XOP_MEM
    b.ne .unsup
.mzx_m:
    ldr x0, [x24, XO_SZHINT]
    cbz x0, .err_ambig
    cmp x0, 1
    b.eq .mzx_ssz
    cmp x0, 2
    b.ne .unsup
.mzx_ssz:
    cmp x0, x26
    b.ge .unsup                 // src width must be strictly narrower than dst width
    cmp x0, 2
    cinc x27, x27, eq
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mzx_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.mzx_rm_m:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.do_msxd:
    cmp x21, 64
    b.ne .unsup
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0                 // dst size (2, 4, or 8)
    mov x27, 4                  // expected src size: 4 for r64/r32, 2 for r16
    cmp x26, 2
    csel x27, x26, x27, eq
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.eq .msxd_r
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x24
    mov x1, x27
    bl check_mem_sz
    cbz x0, .unsup
    b .msxd_em
.msxd_r:
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x27
    b.ne .unsup
.msxd_em:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x63
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mzx_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_bsf:
    mov x0, x20
    adr x1, .k_bsf
    bl sys.streq
    cbnz x0, .do_bsf
    mov x0, x20
    adr x1, .k_bsr
    bl sys.streq
    cbnz x0, .do_bsr
    // cmovcc?
    ldrb w4, [x20]
    cmp w4, 'c'
    b.ne .chk_sh
    ldrb w4, [x20,1]
    cmp w4, 'm'
    b.ne .chk_sh
    ldrb w4, [x20,2]
    cmp w4, 'o'
    b.ne .chk_sh
    ldrb w4, [x20,3]
    cmp w4, 'v'
    b.ne .chk_sh
    add x0, x20, 4
    bl parse_cc
    cmp x0, 0
    b.lt .chk_sh
    add x27, x0, 0x40
    b .op0f_r_rm
.do_bsf: mov x27, 0xbc
    b .op0f_r_rm
.do_bsr: mov x27, 0xbd
.op0f_r_rm:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.eq .op0f_chk_r2
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x24
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    b .op0f_ok
.op0f_chk_r2:
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
.op0f_ok:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mzx_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_sh:
    // Shifts: rol(0), ror(1), rcl(2), rcr(3), shl/sal(4), shr(5), sar(7)
    mov x27, -1
    mov x0, x20
    adr x1, .k_rol
    bl sys.streq
    cbnz x0, .sh0
    mov x0, x20
    adr x1, .k_ror
    bl sys.streq
    cbnz x0, .sh1
    mov x0, x20
    adr x1, .k_rcl
    bl sys.streq
    cbnz x0, .sh2
    mov x0, x20
    adr x1, .k_rcr
    bl sys.streq
    cbnz x0, .sh3
    mov x0, x20
    adr x1, .k_shl
    bl sys.streq
    cbnz x0, .sh4
    mov x0, x20
    adr x1, .k_sal
    bl sys.streq
    cbnz x0, .sh4
    mov x0, x20
    adr x1, .k_shr
    bl sys.streq
    cbnz x0, .sh5
    mov x0, x20
    adr x1, .k_sar
    bl sys.streq
    cbnz x0, .sh7
    b .try_simd
.sh0: mov x27, 0
    b .sh_go
.sh1: mov x27, 1
    b .sh_go
.sh2: mov x27, 2
    b .sh_go
.sh3: mov x27, 3
    b .sh_go
.sh4: mov x27, 4
    b .sh_go
.sh5: mov x27, 5
    b .sh_go
.sh7: mov x27, 7
.sh_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .sh_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .sh_cnt
.sh_mem:
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
.sh_cnt:
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.eq .sh_cl
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    str x0, [sp, -16]!
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    ldr x4, [sp], 16
    cbz x0, .unsup
    mov x0, x4
    cmp x0, 1
    b.ne .sh_ib
    mov x6, 0xd1
    mov x7, 0xd0
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    b .build_and_finish
.sh_ib:
    mov x6, 0xc1
    mov x7, 0xc0
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    mov x6, 1
    str x6, [sp, 64 + ES_IBYTES]
    str x0, [sp, 64 + ES_IVAL]
    b .build_and_finish
.sh_cl:
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 1
    b.ne .unsup
    ldr x0, [x24, XO_RNUM]
    cmp x0, 1
    b.ne .unsup
    mov x6, 0xd3
    mov x7, 0xd2
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    b .build_and_finish

.chk_1op_ops:
    // 3-op IMUL r, r/m, imm  AND  SHLD/SHRD r/m, r, imm8/cl
    cmp x22, 3
    b.ne .chk_1op_only
    mov x0, x20
    adr x1, .k_shld
    bl sys.streq
    cbnz x0, .do_shld
    mov x0, x20
    adr x1, .k_shrd
    bl sys.streq
    cbnz x0, .do_shrd
    mov x0, x20
    adr x1, .k_imul
    bl sys.streq
    cbnz x0, .do_imul3
    // BMI1/BMI2 3-op: andn, mulx, pdep, pext, bextr, bzhi, shlx, sarx, shrx, rorx
    adr x26, .bmi3_tbl
.bmi3_l:
    ldr x1, [x26]
    cbz x1, .try_simd
    mov x0, x20
    bl sys.streq
    cbnz x0, .bmi3_hit
    add x26, x26, 16
    b .bmi3_l
.bmi3_hit:
    ldr x27, [x26, 8]
    lsr x9, x27, 12
    and x9, x9, 3               // pat: 0=(r,v,rm), 1=(r,rm,v), 2=(r,rm,imm8)
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .bmi3_sz_ok
    cmp x0, 8
    b.ne .unsup
    cmp x21, 64
    b.ne .unsup
.bmi3_sz_ok:
    mov x26, x0
    cmp x9, 2
    b.eq .bmi3_rorx
    cmp x9, 1
    b.eq .bmi3_p1
    mov x10, x24                // vvvv_op
    mov x11, x25                // rm_op
    b .bmi3_chk_vr
.bmi3_p1:
    mov x10, x25                // vvvv_op
    mov x11, x24                // rm_op
.bmi3_chk_vr:
    ldr x4, [x10, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x10, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    ldr x4, [x11, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi3_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x11, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .bmi3_emit
.bmi3_m:
    ldr x4, [x11, XO_SZHINT]
    cbz x4, .bmi3_mres
    cmp x4, x26
    b.ne .unsup
.bmi3_mres:
    stp x10, x11, [sp, -16]!
    mov x0, x19
    mov x1, x11
    mov x2, x21
    add x3, sp, 208
    bl resolve_mem
    ldp x10, x11, [sp], 16
    cbz x0, .fail
.bmi3_emit:
    stp x10, x11, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    ldp x10, x11, [sp], 16
    mov x4, 0x100
    lsr x5, x27, 10
    and x5, x5, 3
    orr x4, x4, x5, lsl 12      // map
    lsr x5, x27, 8
    and x5, x5, 3
    orr x4, x4, x5, lsl 18      // pp
    cmp x26, 8
    b.ne .bmi3_nw
    orr x4, x4, 1 << 21         // W=1
.bmi3_nw:
    ldr x5, [x10, XO_RNUM]
    orr x4, x4, x5, lsl 24      // vvvv
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    and x4, x27, 0xff
    str x4, [sp, 64 + ES_OP0]
    str x11, [sp, -16]!
    add x0, sp, 80
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x11, [sp], 16
    ldr x4, [x11, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi3_rm_m
    add x0, sp, 64
    ldr x1, [x11, XO_RCLS]
    ldr x2, [x11, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.bmi3_rm_m:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.bmi3_rorx:
    ldr x4, [x25, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .rorx_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .rorx_ev
.rorx_m:
    ldr x4, [x24, XO_SZHINT]
    cbz x4, .rorx_mres
    cmp x4, x26
    b.ne .unsup
.rorx_mres:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.rorx_ev:
    ldr x0, [x25, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    str x0, [sp, -16]!
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    ldr x9, [sp], 16
    cbz x0, .unsup
    str x9, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    ldr x9, [sp], 16
    movz x4, 0x3100
    movk x4, 0x000c, lsl 16
    cmp x26, 8
    b.ne .rorx_nw
    orr x4, x4, 1 << 21
.rorx_nw:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xf0
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x9, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi3_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.do_shld: mov x27, 0xa4
    b .shd_go
.do_shrd: mov x27, 0xac
.shd_go:
    // o0 = r/m16/32/64, o1 = r16/32/64, o2 = imm8 or cl
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x26, x0                 // sz
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .shd_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .shd_c
.shd_m:
    ldr x0, [x23, XO_SZHINT]
    cbz x0, .shd_mres
    cmp x0, x26
    b.ne .unsup
.shd_mres:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.shd_c:
    ldr x4, [x25, XO_KIND]
    cmp x4, XOP_REG
    b.eq .shd_cl
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x25, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    str x0, [sp, -16]!
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    ldr x9, [sp], 16
    cbz x0, .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    lsl x6, x27, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    mov x6, 1
    str x6, [sp, 64 + ES_IBYTES]
    str x9, [sp, 64 + ES_IVAL]
    b .shd_rm
.shd_cl:
    ldr x0, [x25, XO_RCLS]
    bl reg_size
    cmp x0, 1
    b.ne .unsup
    ldr x0, [x25, XO_RNUM]
    cmp x0, 1
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    add x6, x27, 1
    lsl x6, x6, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
.shd_rm:
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .shd_rm_m
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.shd_rm_m:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.do_imul3:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_REG
    b.eq .im3_r_ok
    cmp x5, XOP_MEM
    b.ne .unsup
.im3_r_ok:
    ldr x4, [x25, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x26, x0
    cmp x5, XOP_MEM
    b.eq .im3_mem_chk
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .im3_eval
.im3_mem_chk:
    ldr x0, [x24, XO_SZHINT]
    cbz x0, .im3_mem_res
    cmp x0, x26
    b.ne .unsup
.im3_mem_res:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.im3_eval:
    ldr x0, [x25, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    stp x0, x2, [sp, -16]!      // save lo, flags
    mov x3, x26
    mov x4, 0
    cmp x26, 8
    b.ne .im3_rng
    mov x3, 4
    mov x4, 2                   // 64-bit imul imm is sign-extended imm32
.im3_rng:
    bl imm_fits_sz
    ldp x27, x9, [sp], 16       // x27=lo, x9=flags
    cbz x0, .unsup
    mov x0, x27
    mov x1, x9
    mov x2, x26
    bl imm_fits_s8_for_sz
    mov x25, x0                 // x25 = fits_s8
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    cbz x25, .im32
    mov x6, 0x6b
    str x6, [sp, 64 + ES_OP0]
    mov x6, 1
    str x6, [sp, 64 + ES_IBYTES]
    b .im_rm
.im32:
    mov x6, 0x69
    str x6, [sp, 64 + ES_OP0]
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 64 + ES_IBYTES]
.im_rm:
    str x27, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_MEM
    b.eq .im_rm_mem
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.im_rm_mem:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_1op_only:
    cmp x22, 1
    b.ne .try_simd
    // push / pop
    mov x0, x20
    adr x1, .k_push
    bl sys.streq
    cbnz x0, .do_push
    mov x0, x20
    adr x1, .k_pop
    bl sys.streq
    cbnz x0, .do_pop
    // inc / dec
    mov x0, x20
    adr x1, .k_inc
    bl sys.streq
    cbnz x0, .do_inc
    mov x0, x20
    adr x1, .k_dec
    bl sys.streq
    cbnz x0, .do_dec
    // bswap
    mov x0, x20
    adr x1, .k_bswap
    bl sys.streq
    cbnz x0, .do_bswap
    // setcc
    ldrb w4, [x20]
    cmp w4, 's'
    b.ne .chk_g3
    ldrb w4, [x20,1]
    cmp w4, 'e'
    b.ne .chk_g3
    ldrb w4, [x20,2]
    cmp w4, 't'
    b.ne .chk_g3
    add x0, x20, 3
    bl parse_cc
    cmp x0, 0
    b.lt .chk_g3
    mov x27, x0
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .setcc_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 1
    b.ne .unsup
    bl .init_es
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    add x6, x27, 0x90
    lsl x6, x6, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.setcc_mem:
    ldr x5, [x23, XO_SZHINT]
    cbz x5, .setcc_mres
    cmp x5, 1
    b.ne .unsup
.setcc_mres:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    add x6, x27, 0x90
    lsl x6, x6, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_g3:
    mov x0, x20
    adr x1, .k_not
    bl sys.streq
    cbnz x0, .g3_2
    mov x0, x20
    adr x1, .k_neg
    bl sys.streq
    cbnz x0, .g3_3
    mov x0, x20
    adr x1, .k_mul
    bl sys.streq
    cbnz x0, .g3_4
    mov x0, x20
    adr x1, .k_imul
    bl sys.streq
    cbnz x0, .g3_5
    mov x0, x20
    adr x1, .k_div
    bl sys.streq
    cbnz x0, .g3_6
    mov x0, x20
    adr x1, .k_idiv
    bl sys.streq
    cbnz x0, .g3_7
.try_simd:
    mov x0, x19
    mov x1, x21
    mov x2, sp                  // best*
    add x3, sp, 64              // es*
    add x4, sp, 192             // mem*
    bl x86_simd.try_encode
    cbz x0, .chk_sys_priv
    cbz x1, .fail
    b .finish
.g3_2: mov x27, 2
    b .g3_go
.g3_3: mov x27, 3
    b .g3_go
.g3_4: mov x27, 4
    b .g3_go
.g3_5: mov x27, 5
    b .g3_go
.g3_6: mov x27, 6
    b .g3_go
.g3_7: mov x27, 7
.g3_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .g3_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xf7
    mov x7, 0xf6
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    lsl x6, x27, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.g3_mem:
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    // not(/2) and neg(/3) on memory are lockable
    cmp x27, 2
    b.eq .g3_mlock
    cmp x27, 3
    b.ne .g3_mnl
.g3_mlock:
    mov x4, 1
    str x4, [sp, 296]
.g3_mnl:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xf7
    mov x7, 0xf6
    cmp x26, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    lsl x6, x27, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.do_push: mov x26, 0x50
    b .pp_go
.do_pop:  mov x26, 0x58
.pp_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .pp_mem
    cmp x4, XOP_IMM
    b.eq .pp_imm
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x23, XO_RCLS]
    cmp x5, XR_SEG
    b.eq .pp_seg
    mov x0, x5
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x27, x0
    cmp x27, 2
    b.lt .unsup                 // 8-bit push/pop illegal
    cmp x21, 64
    b.ne .pp_not64
    cmp x27, 4
    b.eq .unsup                 // 32-bit push/pop illegal in 64-bit mode
    b .pp_reg_ok
.pp_not64:
    cmp x27, 8
    b.eq .unsup                 // 64-bit push/pop illegal in 16/32-bit mode
.pp_reg_ok:
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 1
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    ldr x7, [x23, XO_RNUM]
    and x8, x7, 7
    add x6, x26, x8
    str x6, [sp, 64 + ES_OP0]
    cmp x7, 8
    b.lt .build_and_finish
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 1
    str x8, [sp, 64 + ES_REX]
    b .build_and_finish
.pp_seg:
    // Segment register push/pop: es(0), cs(1), ss(2), ds(3), fs(4), gs(5)
    ldr x7, [x23, XO_RNUM]
    cmp x7, 4
    b.ge .pp_fsgs
    // es/cs/ss/ds: illegal in 64-bit mode
    cmp x21, 64
    b.eq .unsup
    // pop cs is always illegal
    cmp x26, 0x58
    b.ne .pp_seg_p
    cmp x7, 1
    b.eq .unsup
.pp_seg_p:
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    // push: 06, 0E, 16, 1E = (rnum<<3) | 6; pop: +1
    lsl x6, x7, 3
    orr x6, x6, 6
    cmp x26, 0x58
    cinc x6, x6, eq
    str x6, [sp, 64 + ES_OP0]
    b .build_and_finish
.pp_fsgs:
    // fs(4): 0F A0 / 0F A1; gs(5): 0F A8 / 0F A9
    bl .init_es
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xa0
    cmp x7, 5
    b.ne .pp_fg2
    mov x6, 0xa8
.pp_fg2:
    cmp x26, 0x58
    cinc x6, x6, eq
    lsl x6, x6, 8
    orr x6, x6, 0x0f
    str x6, [sp, 64 + ES_OP0]
    b .build_and_finish
.pp_mem:
    ldr x27, [x23, XO_SZHINT]
    cbz x27, .err_ambig
    cmp x27, 2
    b.lt .unsup
    mov x0, x27
    bl is_gp_sz
    cbz x0, .unsup
    cmp x21, 64
    b.ne .ppm_not64
    cmp x27, 4
    b.eq .unsup
    b .ppm_ok
.ppm_not64:
    cmp x27, 4
    b.gt .unsup
.ppm_ok:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 1
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    cmp x26, 0x58
    b.eq .ppm_pop
    mov x6, 0xff
    str x6, [sp, 64 + ES_OP0]
    mov x6, 6 << 16
    str x6, [sp, 64 + ES_MODRM]
    b .ppm_rm
.ppm_pop:
    mov x6, 0x8f
    str x6, [sp, 64 + ES_OP0]
    str xzr, [sp, 64 + ES_MODRM]
.ppm_rm:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.pp_imm:
    // push imm8 (6A) or imm16/32 (68); pop imm is illegal
    cmp x26, 0x58
    b.eq .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    stp x0, x1, [sp, -32]!
    str x2, [sp, 16]
    // Validate against operand-width immediate range first
    mov x3, 4
    mov x4, 0
    cmp x21, 16
    b.ne .ppi_chk64
    mov x3, 2
    b .ppi_chk
.ppi_chk64:
    cmp x21, 64
    b.ne .ppi_chk
    mov x4, 2                   // signed 32-bit in 64-bit mode
.ppi_chk:
    str x3, [sp, 24]
    bl imm_fits_sz
    cbnz x0, .ppi_rng_ok
    add sp, sp, 32
    b .unsup
.ppi_rng_ok:
    ldr x0, [sp, 0]
    ldr x1, [sp, 16]
    ldr x2, [sp, 24]
    cmp x21, 64
    b.ne .ppi_s8_chk
    mov x2, 8
.ppi_s8_chk:
    bl imm_fits_s8_for_sz
    cbz x0, .ppi_wide
    ldp x27, x9, [sp, 0]
    add sp, sp, 32
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x6a
    str x6, [sp, 64 + ES_OP0]
    mov x6, 1
    str x6, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish
.ppi_wide:
    ldr x26, [sp, 24]
    ldp x27, x9, [sp, 0]
    add sp, sp, 32
    bl .init_es
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x68
    str x6, [sp, 64 + ES_OP0]
    str x26, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.do_inc: mov x26, 0
    b .id_go
.do_dec: mov x26, 1
.id_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .id_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cbz x0, .unsup
    mov x27, x0
    cmp x21, 64
    b.eq .id_ff
    cmp x27, 2
    b.lt .id_ff
    // 40+rd / 48+rd in 16/32-bit mode
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0x40
    add x6, x6, x26, lsl 3
    ldr x7, [x23, XO_RNUM]
    add x6, x6, x7
    str x6, [sp, 64 + ES_OP0]
    b .build_and_finish
.id_ff:
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xff
    mov x7, 0xfe
    cmp x27, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    lsl x6, x26, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.id_mem:
    ldr x27, [x23, XO_SZHINT]
    cbz x27, .err_ambig
    mov x0, x27
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1 for inc/dec mem
    bl .init_es
    cmp x27, 1
    b.eq .idm_op
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
.idm_op:
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    mov x6, 0xff
    mov x7, 0xfe
    cmp x27, 1
    csel x6, x7, x6, eq
    str x6, [sp, 64 + ES_OP0]
    lsl x6, x26, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.do_bswap:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .bswap_ok
    cmp x0, 8
    b.ne .unsup
.bswap_ok:
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 2
    str x6, [sp, 64 + ES_OPLEN]
    ldr x7, [x23, XO_RNUM]
    and x8, x7, 7
    add x8, x8, 0xc8
    lsl x8, x8, 8
    orr x8, x8, 0x0f
    str x8, [sp, 64 + ES_OP0]
    cmp x7, 8
    b.lt .build_and_finish
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 1
    str x8, [sp, 64 + ES_REX]
    b .build_and_finish

.chk_sys_priv:
    // ==== 12. Privileged / System & Extended GP 1-op & 2-op instructions ====
    cmp x22, 1
    b.eq .sys_1op
    cmp x22, 2
    b.ne .unsup

    // -- enter imm16, imm8 (C8 iw ib) --
    mov x0, x20
    adr x1, .k_enter
    bl sys.streq
    cbz x0, .chk_xchg
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x26, x0
    mov x3, 2
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xc8
    str x4, [sp, 64 + ES_OP0]
    mov x4, 2
    str x4, [sp, 64 + ES_IBYTES]
    str x26, [sp, 64 + ES_IVAL]
    mov x4, 1
    str x4, [sp, 64 + ES_I2BYTES]
    str x27, [sp, 64 + ES_I2VAL]
    b .build_and_finish

.chk_xchg:
    // -- xchg r/m, r  OR  xchg r, m --
    mov x0, x20
    adr x1, .k_xchg
    bl sys.streq
    cbz x0, .chk_cmpxchg
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .xchg_mr
    cmp x5, XOP_MEM
    b.eq .xchg_rm
    cmp x5, XOP_REG
    b.ne .unsup
    // xchg r, r
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    // Short form 90+r if sz >= 2 and one operand is reg 0 (and not 64-bit xchg eax, eax)
    cmp x26, 2
    b.lt .xchg_rr_86
    ldr x6, [x23, XO_RNUM]
    ldr x7, [x24, XO_RNUM]
    cbz x6, .xchg_acc0
    cbnz x7, .xchg_rr_86
    mov x7, x6                  // other reg in x7
.xchg_acc0:
    // Avoid encoding 64-bit `xchg eax, eax` as 0x90 (which is NOP, doesn't zero upper 32)
    cmp x21, 64
    b.ne .xchg_90
    cmp x26, 4
    b.ne .xchg_90
    cbz x7, .xchg_rr_86
.xchg_90:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    and x8, x7, 7
    add x8, x8, 0x90
    str x8, [sp, 64 + ES_OP0]
    cmp x7, 8
    b.lt .build_and_finish
    ldr x8, [sp, 64 + ES_REX]
    orr x8, x8, 1
    str x8, [sp, 64 + ES_REX]
    b .build_and_finish
.xchg_rr_86:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x87
    mov x5, 0x86
    cmp x26, 1
    csel x4, x5, x4, eq
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.xchg_rm:
    mov x27, x23                // rop
    mov x9, x24                 // mop
    b .xchg_m_go
.xchg_mr:
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_REG
    b.ne .unsup
    mov x27, x24                // rop
    mov x9, x23                 // mop
.xchg_m_go:
    ldr x0, [x27, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x27, XO_RCLS]
    bl reg_size
    mov x26, x0
    mov x0, x9
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x9
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x87
    mov x5, 0x86
    cmp x26, 1
    csel x4, x5, x4, eq
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x27, XO_RCLS]
    ldr x2, [x27, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_cmpxchg:
    // -- cmpxchg r/m, r (0F B0/B1) and xadd r/m, r (0F C0/C1) --
    mov x27, 0xb0
    mov x0, x20
    adr x1, .k_cmpxchg
    bl sys.streq
    cbnz x0, .cx_go
    mov x27, 0xc0
    mov x0, x20
    adr x1, .k_xadd
    bl sys.streq
    cbz x0, .chk_movbe
.cx_go:
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    mov x26, x0
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .cx_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    cmp x26, 1
    cinc x27, x27, ne
    lsl x4, x27, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.cx_mem:
    mov x0, x23
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    cmp x26, 1
    cinc x27, x27, ne
    lsl x4, x27, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_movbe:
    // -- movbe r, m (0F 38 F0) / movbe m, r (0F 38 F1) --
    mov x0, x20
    adr x1, .k_movbe
    bl sys.streq
    cbz x0, .chk_in_io
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .mbe_st
    cmp x5, XOP_MEM
    b.ne .unsup
    mov x27, 0xf0
    mov x9, x24                 // mop
    mov x10, x23                // rop
    b .mbe_go
.mbe_st:
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_REG
    b.ne .unsup
    mov x27, 0xf1
    mov x9, x23                 // mop
    mov x10, x24                // rop
.mbe_go:
    ldr x0, [x10, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x10, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    mov x0, x9
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    stp x9, x10, [sp, -16]!
    mov x0, x19
    mov x1, x9
    mov x2, x21
    add x3, sp, 208
    bl resolve_mem
    ldp x9, x10, [sp], 16
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    orr x4, x4, x27, lsl 16
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x10, XO_RCLS]
    ldr x2, [x10, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_in_io:
    // -- BMI1 2-op: blsr(1), blsmsk(2), blsi(3): VEX.NDD.LZ.0F38.W0/W1 F3 /1..3 --
    adr x26, .bmi2_tbl
.bmi2_l:
    ldr x1, [x26]
    cbz x1, .chk_adx
    mov x0, x20
    bl sys.streq
    cbnz x0, .bmi2_hit
    add x26, x26, 16
    b .bmi2_l
.bmi2_hit:
    ldr x27, [x26, 8]           // /1, /2, /3
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .bmi2_sz_ok
    cmp x0, 8
    b.ne .unsup
    cmp x21, 64
    b.ne .unsup
.bmi2_sz_ok:
    mov x26, x0
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi2_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .bmi2_emit
.bmi2_m:
    ldr x4, [x24, XO_SZHINT]
    cbz x4, .bmi2_mres
    cmp x4, x26
    b.ne .unsup
.bmi2_mres:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.bmi2_emit:
    bl .init_es
    mov x4, 0x100 | (2 << 12)   // map=0F38(2), pp=0
    cmp x26, 8
    b.ne .bmi2_nw
    orr x4, x4, 1 << 21         // W=1
.bmi2_nw:
    ldr x5, [x23, XO_RNUM]
    orr x4, x4, x5, lsl 24      // vvvv = dst
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xf3
    str x4, [sp, 64 + ES_OP0]
    lsl x4, x27, 16
    str x4, [sp, 64 + ES_MODRM]
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi2_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.bmi2_rm_m:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_adx:
    // -- adcx (66 0F 38 F6 /r) & adox (F3 0F 38 F6 /r): r32/64, r/m32/64 --
    mov x27, 0x66
    mov x0, x20
    adr x1, .k_adcx
    bl sys.streq
    cbnz x0, .adx_go
    mov x27, 0xf3
    mov x0, x20
    adr x1, .k_adox
    bl sys.streq
    cbz x0, .chk_invpcid
.adx_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .adx_sz_ok
    cmp x0, 8
    b.ne .unsup
    cmp x21, 64
    b.ne .unsup
.adx_sz_ok:
    mov x26, x0
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .adx_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .adx_em
.adx_m:
    ldr x4, [x24, XO_SZHINT]
    cbz x4, .adx_mres
    cmp x4, x26
    b.ne .unsup
.adx_mres:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.adx_em:
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, x27, lsl 8
    str x4, [sp, 64 + ES_PFX]
    cmp x26, 8
    b.ne .adx_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
.adx_nw:
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    movk x4, 0x00f6, lsl 16
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi2_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_invpcid:
    // -- invept(80), invvpid(81), invpcid(82): 66 0F 38 80..82 /r (r32/64, m128) --
    mov x27, 0x80
    mov x0, x20
    adr x1, .k_invept
    bl sys.streq
    cbnz x0, .ip_go
    mov x27, 0x81
    mov x0, x20
    adr x1, .k_invvpid
    bl sys.streq
    cbnz x0, .ip_go
    mov x27, 0x82
    mov x0, x20
    adr x1, .k_invpcid
    bl sys.streq
    cbz x0, .chk_vmrw
.ip_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x21, 64
    b.eq .ip_64
    cmp x0, 4
    b.ne .unsup
    b .ip_ok
.ip_64:
    cmp x0, 8
    b.ne .unsup
.ip_ok:
    mov x0, x24
    mov x1, 16
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    mov x5, 0x66
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    orr x4, x4, x27, lsl 16
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_vmrw:
    // -- vmread r/m, r (0F 78 /r) & vmwrite r, r/m (0F 79 /r) --
    mov x0, x20
    adr x1, .k_vmread
    bl sys.streq
    cbnz x0, .do_vmread
    mov x0, x20
    adr x1, .k_vmwrite
    bl sys.streq
    cbz x0, .chk_dir_enq
    // vmwrite r, r/m (0F 79 /r): o0=reg, o1=r/m
    mov x27, 0x79
    mov x9, x23                 // reg_op
    mov x10, x24                // rm_op
    b .vmrw_go
.do_vmread:
    // vmread r/m, r (0F 78 /r): o0=r/m, o1=reg
    mov x27, 0x78
    mov x9, x24                 // reg_op
    mov x10, x23                // rm_op
.vmrw_go:
    ldr x4, [x9, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x9, XO_RCLS]
    bl reg_size
    mov x26, 4
    mov x5, 8
    cmp x21, 64
    csel x26, x5, x26, eq
    cmp x0, x26
    b.ne .unsup
    ldr x4, [x10, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .vmrw_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x10, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    stp x9, x10, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    ldp x9, x10, [sp], 16
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x27, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    stp x9, x10, [sp, -16]!
    add x0, sp, 80
    ldr x1, [x9, XO_RCLS]
    ldr x2, [x9, XO_RNUM]
    bl es_apply_reg_fld
    ldp x9, x10, [sp], 16
    add x0, sp, 64
    ldr x1, [x10, XO_RCLS]
    ldr x2, [x10, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.vmrw_m:
    mov x0, x10
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    stp x9, x10, [sp, -16]!
    mov x0, x19
    mov x1, x10
    mov x2, x21
    add x3, sp, 208
    bl resolve_mem
    ldp x9, x10, [sp], 16
    cbz x0, .fail
    str x9, [sp, -16]!
    add x0, sp, 80
    bl .init_es_at
    ldr x9, [sp], 16
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x27, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x9, XO_RCLS]
    ldr x2, [x9, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_dir_enq:
    // -- movdir64b(66), enqcmd(F2), enqcmds(F3): <pfx> 0F 38 F8 /r (r_addr, m512) --
    mov x27, 0x66
    mov x0, x20
    adr x1, .k_movdir64b
    bl sys.streq
    cbnz x0, .de_go
    mov x27, 0xf2
    mov x0, x20
    adr x1, .k_enqcmd
    bl sys.streq
    cbnz x0, .de_go
    mov x27, 0xf3
    mov x0, x20
    adr x1, .k_enqcmds
    bl sys.streq
    cbz x0, .chk_wrss_diri
.de_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0                 // 2/4/8 addr size
    cmp x21, 64
    b.eq .de_64
    cmp x26, 4
    b.ne .unsup
    b .de_ok
.de_64:
    cmp x26, 4
    b.eq .de_ok
    cmp x26, 8
    b.ne .unsup
.de_ok:
    mov x0, x24
    mov x1, 64
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    // dst reg width must match resolved memory address size
    ldr x4, [sp, 192 + EM_ASZ]
    lsl x5, x26, 3
    cmp x4, x5
    b.ne .unsup
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, x27, lsl 8
    // Add 0x67 if 32-bit reg in 64-bit mode
    cmp x21, 64
    b.ne .de_n67
    cmp x26, 4
    b.ne .de_n67
    orr x4, x4, 0x10
.de_n67:
    str x4, [sp, 64 + ES_PFX]
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    movk x4, 0x00f8, lsl 16
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_wrss_diri:
    // -- movdiri (0F 38 F9), wrssd (0F 38 F6), wrssq (REX.W 0F 38 F6), wrussd (66 0F 38 F5), wrussq (66 REX.W 0F 38 F5) --
    // All are m32/64, r32/64
    adr x26, .wrss_tbl
.wrss_l:
    ldr x1, [x26]
    cbz x1, .chk_invlpga2
    mov x0, x20
    bl sys.streq
    cbnz x0, .wrss_hit
    add x26, x26, 16
    b .wrss_l
.wrss_hit:
    // [x26+8]: op(0..7) | pfx(8..15) | req_sz(16..19: 0=4/8, 4=4only, 8=8only)
    ldr x27, [x26, 8]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    mov x26, x0
    lsr x5, x27, 16
    and x5, x5, 15
    cbz x5, .wrss_any48
    cmp x26, x5
    b.ne .unsup
    b .wrss_szok
.wrss_any48:
    cmp x26, 4
    b.eq .wrss_szok
    cmp x26, 8
    b.ne .unsup
.wrss_szok:
    cmp x26, 8
    b.ne .wrss_mres
    cmp x21, 64
    b.ne .unsup
.wrss_mres:
    mov x0, x23
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    lsr x5, x27, 8
    and x5, x5, 0xff
    cbz x5, .wrss_np
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
.wrss_np:
    cmp x26, 8
    b.ne .wrss_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
.wrss_nw:
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    and x5, x27, 0xff
    orr x4, x4, x5, lsl 16
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_invlpga2:
    // -- invlpga ax/eax/rax, ecx (0F 01 DF + optional 0x67) --
    mov x0, x20
    adr x1, .k_invlpga
    bl sys.streq
    cbz x0, .chk_ud01
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x23, XO_RNUM]
    cbnz x5, .unsup
    ldr x5, [x24, XO_RCLS]
    cmp x5, XR_GP32
    b.ne .unsup
    ldr x5, [x24, XO_RNUM]
    cmp x5, 1                   // ecx
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    lsl x26, x0, 3              // 16, 32, or 64
    cmp x21, 64
    b.ne .ilp_n64
    cmp x26, 16
    b.eq .unsup
    b .ilp_em
.ilp_n64:
    cmp x26, 64
    b.eq .unsup
.ilp_em:
    bl .init_es
    cmp x26, x21
    b.eq .ilp_n67
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, 0x10
    str x4, [sp, 64 + ES_PFX]
.ilp_n67:
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x010f
    movk x4, 0x00df, lsl 16
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish

.chk_ud01:
    // -- ud0 r, r/m (0F FF /r) & ud1 r, r/m (0F B9 /r) --
    mov x27, 0xff
    mov x0, x20
    adr x1, .k_ud0
    bl sys.streq
    cbnz x0, .ud01_go
    mov x27, 0xb9
    mov x0, x20
    adr x1, .k_ud1
    bl sys.streq
    cbz x0, .chk_leg2
.ud01_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .ud_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    b .ud_em
.ud_m:
    mov x0, x24
    mov x1, x26
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.ud_em:
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x27, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .bmi2_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_leg2:
    // -- bound r16/32, m (62 /r, 16/32-bit only) --
    mov x0, x20
    adr x1, .k_bound
    bl sys.streq
    cbz x0, .chk_arpl
    cmp x21, 64
    b.eq .unsup
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.eq .bnd_ok
    cmp x0, 4
    b.ne .unsup
.bnd_ok:
    mov x26, x0
    mov x0, x24
    lsl x1, x26, 1              // m16&16 = dword (4) for r16, m32&32 = qword (8) for r32
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x62
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_arpl:
    // -- arpl r/m16, r16 (63 /r, 16/32-bit only) --
    mov x0, x20
    adr x1, .k_arpl
    bl sys.streq
    cbz x0, .chk_lseg
    cmp x21, 64
    b.eq .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.ne .unsup
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .arpl_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.ne .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x63
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.arpl_m:
    mov x0, x23
    mov x1, 2
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x63
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_lseg:
    // -- lds(C5), les(C4) (16/32-bit only); lss(0F B2), lfs(0F B4), lgs(0F B5) (all modes) --
    mov x27, 0
    mov x0, x20
    adr x1, .k_lds
    bl sys.streq
    cbnz x0, .lseg_c5
    mov x0, x20
    adr x1, .k_les
    bl sys.streq
    cbnz x0, .lseg_c4
    mov x0, x20
    adr x1, .k_lss
    bl sys.streq
    cbnz x0, .lseg_b2
    mov x0, x20
    adr x1, .k_lfs
    bl sys.streq
    cbnz x0, .lseg_b4
    mov x0, x20
    adr x1, .k_lgs
    bl sys.streq
    cbz x0, .chk_in_real
    mov x27, 0x1b5              // bit8=2-byte 0F
    b .lseg_go
.lseg_b4: mov x27, 0x1b4
    b .lseg_go
.lseg_b2: mov x27, 0x1b2
    b .lseg_go
.lseg_c4:
    cmp x21, 64
    b.eq .unsup
    mov x27, 0xc4
    b .lseg_go
.lseg_c5:
    cmp x21, 64
    b.eq .unsup
    mov x27, 0xc5
.lseg_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    tst x27, 0x100
    b.ne .lseg_2b
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    str x27, [sp, 64 + ES_OP0]
    b .lseg_rm
.lseg_2b:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    and x4, x27, 0xff
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
.lseg_rm:
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_in_real:
    // -- in al/ax/eax, imm8|dx --
    mov x0, x20
    adr x1, .k_in
    bl sys.streq
    cbz x0, .chk_out
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x23, XO_RNUM]
    cbnz x5, .unsup             // must be al/ax/eax (num 0)
    ldr x0, [x23, XO_RCLS]
    cmp x0, XR_GP8H
    b.eq .unsup
    bl reg_size
    mov x26, x0                 // 1, 2, or 4
    cmp x26, 1
    b.eq .in_sz_ok
    cmp x26, 2
    b.eq .in_sz_ok
    cmp x26, 4
    b.ne .unsup
.in_sz_ok:
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_IMM
    b.eq .in_imm
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x24, XO_RCLS]
    cmp x5, XR_GP16
    b.ne .unsup
    ldr x5, [x24, XO_RNUM]
    cmp x5, 2                   // dx
    b.ne .unsup
    bl .init_es
    cmp x26, 1
    b.eq .in_dx_b
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.in_dx_b:
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xec
    mov x5, 0xed
    cmp x26, 1
    csel x4, x4, x5, eq
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish
.in_imm:
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1                   // unsigned 8-bit port [0, 255]
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    cmp x26, 1
    b.eq .in_im_b
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.in_im_b:
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xe4
    mov x5, 0xe5
    cmp x26, 1
    csel x4, x4, x5, eq
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_out:
    mov x0, x20
    adr x1, .k_out
    bl sys.streq
    cbz x0, .chk_lar_lsl
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x24, XO_RNUM]
    cbnz x5, .unsup
    ldr x0, [x24, XO_RCLS]
    cmp x0, XR_GP8H
    b.eq .unsup
    bl reg_size
    mov x26, x0
    cmp x26, 1
    b.eq .out_sz_ok
    cmp x26, 2
    b.eq .out_sz_ok
    cmp x26, 4
    b.ne .unsup
.out_sz_ok:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.eq .out_imm
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x23, XO_RCLS]
    cmp x5, XR_GP16
    b.ne .unsup
    ldr x5, [x23, XO_RNUM]
    cmp x5, 2
    b.ne .unsup
    bl .init_es
    cmp x26, 1
    b.eq .out_dx_b
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.out_dx_b:
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xee
    mov x5, 0xef
    cmp x26, 1
    csel x4, x4, x5, eq
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish
.out_imm:
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1                   // unsigned 8-bit port [0, 255]
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    cmp x26, 1
    b.eq .out_im_b
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.out_im_b:
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xe6
    mov x5, 0xe7
    cmp x26, 1
    csel x4, x4, x5, eq
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish

.chk_lar_lsl:
    // lar / lsl r16/32/64, r/m16 (0F 02 / 0F 03)
    mov x26, 0x02
    mov x0, x20
    adr x1, .k_lar
    bl sys.streq
    cbnz x0, .do_lar_lsl
    mov x26, 0x03
    mov x0, x20
    adr x1, .k_lsl
    bl sys.streq
    cbz x0, .chk_imul2
.do_lar_lsl:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x27, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x26, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x4, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.eq .ll_reg
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x24
    mov x1, 2
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.ll_reg:
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_imul2:
    // 2-op imul r16/32/64, r/m16/32/64 (0F AF /r) or imul r, imm (6B/69)
    mov x0, x20
    adr x1, .k_imul
    bl sys.streq
    cbz x0, .chk_bt
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x26, x0                 // sz
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_IMM
    b.eq .im2_imm
    cmp x5, XOP_MEM
    b.eq .im2_mem
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x26
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xaf0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.im2_mem:
    ldr x4, [x24, XO_SZHINT]
    cbz x4, .im2_mres
    cmp x4, x26
    b.ne .unsup
.im2_mres:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xaf0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.im2_imm:
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    stp x0, x2, [sp, -16]!
    mov x3, x26
    mov x4, 0
    cmp x26, 8
    b.ne .im2_rng
    mov x3, 4
    mov x4, 2
.im2_rng:
    bl imm_fits_sz
    ldp x27, x9, [sp], 16
    cbz x0, .unsup
    mov x0, x27
    mov x1, x9
    mov x2, x26
    bl imm_fits_s8_for_sz
    mov x25, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x6, 1
    str x6, [sp, 64 + ES_OPLEN]
    cbz x25, .im2_i32
    mov x6, 0x6b
    str x6, [sp, 64 + ES_OP0]
    mov x6, 1
    str x6, [sp, 64 + ES_IBYTES]
    b .im2_iem
.im2_i32:
    mov x6, 0x69
    str x6, [sp, 64 + ES_OP0]
    mov x6, 4
    cmp x26, 8
    csel x6, x6, x26, eq
    str x6, [sp, 64 + ES_IBYTES]
.im2_iem:
    str x27, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_bt:
    // bt(0), bts(1), btr(2), btc(3): reg (0F A3/AB/B3/BB) and imm8 (0F BA /4..7 ib)
    adr x26, .bt_tbl
.bt_l:
    ldr x1, [x26]
    cbz x1, .chk_cnt
    mov x0, x20
    bl sys.streq
    cbnz x0, .bt_found
    add x26, x26, 16
    b .bt_l
.bt_found:
    ldr x26, [x26, 8]           // idx 0..3
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_IMM
    b.eq .bt_imm
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x27, x0                 // sz
    cmp x4, XOP_MEM
    b.eq .bt_mr
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, x27
    b.ne .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xa3
    add x4, x4, x26, lsl 3      // A3, AB, B3, BB
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.bt_mr:
    ldr x4, [x23, XO_SZHINT]
    cbz x4, .bt_mres
    cmp x4, x27
    b.ne .unsup
.bt_mres:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    cbz x26, .bt_mr_nl          // bt is NOT lockable; bts/btr/btc are
    mov x4, 1
    str x4, [sp, 296]
.bt_mr_nl:
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0xa3
    add x4, x4, x26, lsl 3
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.bt_imm:
    cmp x4, XOP_MEM
    b.eq .bt_mi
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x27, x0
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x25, x0                 // imm8 in x25
    mov x3, 1
    mov x4, 1                   // unsigned 8-bit bit index [0, 255]
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xba0f
    str x4, [sp, 64 + ES_OP0]
    add x5, x26, 4              // /4..7
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x25, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.bt_mi:
    ldr x27, [x23, XO_SZHINT]
    cbz x27, .err_ambig
    cmp x27, 2
    b.lt .unsup
    mov x0, x27
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    cbz x26, .bt_mi_nl          // bt is NOT lockable; bts/btr/btc are
    mov x4, 1
    str x4, [sp, 296]
.bt_mi_nl:
    ldr x0, [x24, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x25, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xba0f
    str x4, [sp, 64 + ES_OP0]
    add x5, x26, 4
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x25, [sp, 64 + ES_IVAL]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_cnt:
    // popcnt(B8), tzcnt(BC), lzcnt(BD): F3 0F op /r (r16/32/64, r/m16/32/64)
    adr x26, .cnt_tbl
.cnt_l:
    ldr x1, [x26]
    cbz x1, .chk_crc32
    mov x0, x20
    bl sys.streq
    cbnz x0, .cnt_found
    add x26, x26, 16
    b .cnt_l
.cnt_found:
    ldr x26, [x26, 8]           // op2 (B8/BC/BD)
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x27, x0                 // sz
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_MEM
    b.eq .cnt_mem
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    cmp x0, x27
    b.ne .unsup
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    movz x5, 0xf300
    orr x4, x4, x5
    str x4, [sp, 64 + ES_PFX]
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x26, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.cnt_mem:
    ldr x4, [x24, XO_SZHINT]
    cbz x4, .cnt_mres
    cmp x4, x27
    b.ne .unsup
.cnt_mres:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    movz x5, 0xf300
    orr x4, x4, x5
    str x4, [sp, 64 + ES_PFX]
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    lsl x4, x26, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_crc32:
    // crc32 r32, r/m8/16/32 and crc32 r64, r/m8/64: [66] F2 [REX] 0F 38 F0/F1 /r
    mov x0, x20
    adr x1, .k_crc32
    bl sys.streq
    cbz x0, .chk_avx512
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .crc_d_ok
    cmp x0, 8
    b.ne .unsup
.crc_d_ok:
    mov x26, x0                 // dst_sz (4 or 8)
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_MEM
    b.eq .crc_mem
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x0, [x24, XO_RCLS]
    bl reg_size
    mov x27, x0                 // src_sz (1, 2, 4, or 8)
    b .crc_chk_pair
.crc_mem:
    ldr x27, [x24, XO_SZHINT]
    cbz x27, .err_ambig
.crc_chk_pair:
    // Valid pairs: (4,1), (4,2), (4,4), (8,1), (8,8)
    cmp x26, 4
    b.ne .crc_chk8
    cmp x27, 1
    b.eq .crc_ok
    cmp x27, 2
    b.eq .crc_ok
    cmp x27, 4
    b.eq .crc_ok
    b .unsup
.crc_chk8:
    cmp x27, 1
    b.eq .crc_ok
    cmp x27, 8
    b.ne .unsup
.crc_ok:
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_MEM
    b.ne .crc_em
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
.crc_em:
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    movz x5, 0xf200
    orr x4, x4, x5              // mand_pfx = F2
    str x4, [sp, 64 + ES_PFX]
    // Apply 66 if src_sz==2 (or 16-bit mode and src_sz==4); REX.W if dst_sz==8
    cmp x26, 8
    b.ne .crc_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
    b .crc_op
.crc_nw:
    cmp x27, 2
    b.eq .crc_os
    cmp x27, 4
    b.ne .crc_op
.crc_os:
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
.crc_op:
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x380f
    movk x4, 0x00f1, lsl 16
    movz x5, 0x380f
    movk x5, 0x00f0, lsl 16
    cmp x27, 1
    csel x4, x5, x4, eq
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    ldr x5, [x24, XO_KIND]
    cmp x5, XOP_MEM
    b.eq .crc_rm_m
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.crc_rm_m:
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.chk_avx512:
    // ==== 12b. AVX-512 EVEX 512-bit moves & VEX kmovw/kmovq ====
    // Check kmovw / kmovq first
    mov x26, 0                  // is_kmovq
    mov x0, x20
    adr x1, .k_kmovw
    bl sys.streq
    cbnz x0, .do_kmov
    mov x26, 1
    mov x0, x20
    adr x1, .k_kmovq
    bl sys.streq
    cbz x0, .chk_evex_mov
    cmp x21, 64
    b.ne .unsup
.do_kmov:
    // o0=k, o1=k -> VEX.L0.0F.W(is_q) 90 /r
    // o0=k, o1=m -> VEX.L0.0F.W(is_q) 90 /r
    // o0=m, o1=k -> VEX.L0.0F.W(is_q) 91 /r
    // o0=k, o1=gp(32/64) -> VEX.L0.(0|F2).0F.W(is_q) 92 /r
    // o0=gp(32/64), o1=k -> VEX.L0.(0|F2).0F.W(is_q) 93 /r
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .km_mk
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x6, [x23, XO_RCLS]
    cmp x6, XR_K
    b.ne .km_gk
    // o0 is k
    cmp x5, XOP_MEM
    b.eq .km_km
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x7, [x24, XO_RCLS]
    cmp x7, XR_K
    b.eq .km_kk
    // o0=k, o1=gp32(kmovw) or gp64(kmovq)
    mov x8, XR_GP32
    mov x9, XR_GP64
    cmp x26, 0
    csel x8, x9, x8, ne
    cmp x7, x8
    b.ne .unsup
    bl .init_es
    mov x4, 0x100 | (1 << 12)   // use_vex, map=1, L=0
    cbz x26, .km_kg_w
    orr x4, x4, 3 << 18         // pp=3 (F2) for kmovq k, r64
    orr x4, x4, 1 << 21         // W=1
.km_kg_w:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x92
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.km_kk:
    bl .init_es
    mov x4, 0x100 | (1 << 12)
    cbz x26, .km_kk_w
    orr x4, x4, 1 << 21         // W=1
.km_kk_w:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x90
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.km_km:
    mov x0, x24
    mov x1, 2
    mov x2, 8
    cmp x26, 0
    csel x1, x2, x1, ne
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 0x100 | (1 << 12)
    cbz x26, .km_km_w
    orr x4, x4, 1 << 21
.km_km_w:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x90
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.km_mk:
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x7, [x24, XO_RCLS]
    cmp x7, XR_K
    b.ne .unsup
    mov x0, x23
    mov x1, 2
    mov x2, 8
    cmp x26, 0
    csel x1, x2, x1, ne
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 0x100 | (1 << 12)
    cbz x26, .km_mk_w
    orr x4, x4, 1 << 21
.km_mk_w:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x91
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.km_gk:
    // o0=gp32(kmovw) or gp64(kmovq), o1=k
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x7, [x24, XO_RCLS]
    cmp x7, XR_K
    b.ne .unsup
    mov x8, XR_GP32
    mov x9, XR_GP64
    cmp x26, 0
    csel x8, x9, x8, ne
    cmp x6, x8
    b.ne .unsup
    bl .init_es
    mov x4, 0x100 | (1 << 12)
    cbz x26, .km_gk_w
    orr x4, x4, 3 << 18         // pp=3 (F2)
    orr x4, x4, 1 << 21         // W=1
.km_gk_w:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    mov x4, 0x93
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_reg_fld
    add x0, sp, 64
    ldr x1, [x24, XO_RCLS]
    ldr x2, [x24, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.chk_evex_mov:
    // EVEX 512-bit ZMM load/store/reg-reg moves (64-bit mode only)
    // Table entry: (name, load_op | (store_op<<8) | (pp<<16) | (W<<20))
    cmp x21, 64
    b.ne .unsup
    adr x26, .evex_mov_tbl
.emv_l:
    ldr x1, [x26]
    cbz x1, .unsup
    mov x0, x20
    bl sys.streq
    cbnz x0, .emv_found
    add x26, x26, 16
    b .emv_l
.emv_found:
    ldr x27, [x26, 8]           // packed spec
    ldr x4, [x23, XO_KIND]
    ldr x5, [x24, XO_KIND]
    cmp x4, XOP_REG
    b.ne .emv_st
    ldr x6, [x23, XO_RCLS]
    cmp x6, XR_ZMM
    b.ne .unsup
    cmp x5, XOP_REG
    b.eq .emv_rr
    cmp x5, XOP_MEM
    b.ne .unsup
    // Load: zmm, [mem]
    ldr x6, [x24, XO_SZHINT]
    cbz x6, .emv_ld_sz_ok
    cmp x6, 64
    b.ne .unsup
.emv_ld_sz_ok:
    mov x0, x19
    mov x1, x24
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x26, 0                  // is_store = 0
    b .emv_mem_go
.emv_st:
    // Store: [mem], zmm
    cmp x4, XOP_MEM
    b.ne .unsup
    cmp x5, XOP_REG
    b.ne .unsup
    ldr x6, [x24, XO_RCLS]
    cmp x6, XR_ZMM
    b.ne .unsup
    ldr x6, [x23, XO_SZHINT]
    cbz x6, .emv_st_sz_ok
    cmp x6, 64
    b.ne .unsup
.emv_st_sz_ok:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x26, 1                  // is_store = 1
.emv_mem_go:
    // Adjust EVEX 512-bit disp8*64 on EncMem at [sp, 176]
    ldr x4, [sp, 192 + EM_RIPREL]
    cbnz x4, .emv_m_ok
    ldr x4, [sp, 192 + EM_ABS_ONLY]
    cbnz x4, .emv_m_ok
    ldr x5, [sp, 192 + EM_PACK]
    and x6, x5, 3               // mod
    cbz x6, .emv_m_ok
    ldr x7, [sp, 192 + EM_DISPU32]
    lsl x7, x7, 32
    asr x7, x7, 32              // sign-extended disp32
    tst x7, 63
    b.ne .emv_m_d32
    asr x8, x7, 6               // disp / 64
    cmn x8, 128
    b.lt .emv_m_d32
    cmp x8, 127
    b.gt .emv_m_d32
    // Compress to mod=1, dbytes=1, disp=disp/64
    bic x5, x5, 3
    orr x5, x5, 1
    bic x5, x5, 0xf << 28
    orr x5, x5, 1 << 28
    str x5, [sp, 192 + EM_PACK]
    str x8, [sp, 192 + EM_DISPU32]
    b .emv_m_ok
.emv_m_d32:
    // Cannot use disp8*64 -> force mod=2, dbytes=4
    bic x5, x5, 3
    orr x5, x5, 2
    bic x5, x5, 0xf << 28
    orr x5, x5, 4 << 28
    str x5, [sp, 192 + EM_PACK]
.emv_m_ok:
    bl .init_es
    // Set EVEX bits in ES_REX: bit9=use_evex, mm=1, LL=2(512), pp, W
    movz x4, 0x1200
    movk x4, 0x0020, lsl 16
    lsr x5, x27, 16
    and x5, x5, 3               // pp
    orr x4, x4, x5, lsl 18
    lsr x5, x27, 20
    and x5, x5, 1               // W
    orr x4, x4, x5, lsl 22
    // reg = zmm operand (o0 if load, o1 if store)
    mov x9, x23
    cmp x26, 0
    csel x9, x24, x9, ne
    ldr x6, [x9, XO_RNUM]       // 0..31
    tst x6, 8
    b.eq .emv_nr
    orr x4, x4, 4               // R
.emv_nr:
    tst x6, 16
    b.eq .emv_nrp
    orr x4, x4, 1 << 6          // R'
.emv_nrp:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    and x4, x27, 0xff
    lsr x5, x27, 8
    and x5, x5, 0xff
    cmp x26, 0
    csel x4, x5, x4, ne
    str x4, [sp, 64 + ES_OP0]
    and x6, x6, 7
    lsl x6, x6, 16
    str x6, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.emv_rr:
    ldr x6, [x24, XO_RCLS]
    cmp x6, XR_ZMM
    b.ne .unsup
    bl .init_es
    movz x4, 0x1200
    movk x4, 0x0020, lsl 16
    lsr x5, x27, 16
    and x5, x5, 3               // pp
    orr x4, x4, x5, lsl 18
    lsr x5, x27, 20
    and x5, x5, 1               // W
    orr x4, x4, x5, lsl 22
    ldr x6, [x23, XO_RNUM]      // reg (dst zmm 0..31)
    ldr x7, [x24, XO_RNUM]      // rm  (src zmm 0..31)
    tst x6, 8
    b.eq .err_nr
    orr x4, x4, 4               // R
.err_nr:
    tst x6, 16
    b.eq .err_nrp
    orr x4, x4, 1 << 6          // R'
.err_nrp:
    tst x7, 8
    b.eq .err_nb
    orr x4, x4, 1               // B
.err_nb:
    tst x7, 16
    b.eq .err_nx
    orr x4, x4, 2               // X = rm[4]
.err_nx:
    str x4, [sp, 64 + ES_REX]
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    and x4, x27, 0xff           // load_op
    str x4, [sp, 64 + ES_OP0]
    and x6, x6, 7
    and x7, x7, 7
    mov x8, 1 | (3 << 8)        // has_modrm=1, mod=3
    orr x8, x8, x6, lsl 16
    orr x8, x8, x7, lsl 24
    str x8, [sp, 64 + ES_MODRM]
    b .build_and_finish

.sys_1op:
    // cmpxchg8b m64 (0F C7 /1), cmpxchg16b m128 (REX.W 0F C7 /1)
    mov x0, x20
    adr x1, .k_cmpxchg8b
    bl sys.streq
    cbnz x0, .do_cx8b
    mov x0, x20
    adr x1, .k_cmpxchg16b
    bl sys.streq
    cbnz x0, .do_cx16b
    // rdrand r16/32/64 (0F C7 /6), rdseed r16/32/64 (0F C7 /7)
    mov x0, x20
    adr x1, .k_rdrand
    bl sys.streq
    cbnz x0, .do_rdrand
    mov x0, x20
    adr x1, .k_rdseed
    bl sys.streq
    cbnz x0, .do_rdseed
    // multi-byte nop r/m16/32/64 (0F 1F /0)
    mov x0, x20
    adr x1, .k_nop
    bl sys.streq
    cbnz x0, .do_nop_rm
    // aam imm8 (D4 ib) / aad imm8 (D5 ib) (16/32-bit only)
    mov x0, x20
    adr x1, .k_aam
    bl sys.streq
    cbnz x0, .do_aam1
    mov x0, x20
    adr x1, .k_aad
    bl sys.streq
    cbnz x0, .do_aad1
    // smsw r/m16/32/64 (0F 01 /4) / lmsw r/m16 (0F 01 /6)
    mov x0, x20
    adr x1, .k_smsw
    bl sys.streq
    cbnz x0, .do_smsw
    mov x0, x20
    adr x1, .k_lmsw
    bl sys.streq
    cbnz x0, .do_lmsw
    // clflush (0F AE /7), clflushopt (66 0F AE /7), clwb (66 0F AE /6)
    mov x0, x20
    adr x1, .k_clflush
    bl sys.streq
    cbnz x0, .do_clf
    mov x0, x20
    adr x1, .k_clflushopt
    bl sys.streq
    cbnz x0, .do_clfo
    mov x0, x20
    adr x1, .k_clwb
    bl sys.streq
    cbnz x0, .do_clwb
    // rdpid r32/64 (F3 0F C7 /7)
    mov x0, x20
    adr x1, .k_rdpid
    bl sys.streq
    cbnz x0, .do_rdpid
    // xabort imm8 (C6 F8 ib) / hreset imm8 (F3 0F 3A F0 C0 ib)
    mov x0, x20
    adr x1, .k_xabort
    bl sys.streq
    cbnz x0, .do_xabort
    mov x0, x20
    adr x1, .k_hreset
    bl sys.streq
    cbnz x0, .do_hreset
    // 1-op mem table: vmptrld, vmptrst, vmclear, vmxon, rstorssp, clrssbsy
    adr x26, .sys_1m_tbl
.s1m_l:
    ldr x1, [x26]
    cbz x1, .s1r_chk
    mov x0, x20
    bl sys.streq
    cbnz x0, .s1m_hit
    add x26, x26, 16
    b .s1m_l
.s1m_hit:
    // [x26+8]: op2(0..7) | reg_ext(8..10) | pfx(16..23)
    ldr x27, [x26, 8]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x23
    mov x1, 8
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    lsr x5, x27, 16
    and x5, x5, 0xff
    cbz x5, .s1m_np
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
.s1m_np:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    and x5, x27, 0xff
    lsl x5, x5, 8
    orr x5, x5, 0x0f
    str x5, [sp, 64 + ES_OP0]
    lsr x5, x27, 8
    and x5, x5, 7
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.s1r_chk:
    // 1-op reg table: incsspd, incsspq, rdsspd, rdsspq, umonitor, umwait, tpause, senduipi
    adr x26, .sys_1r_tbl
.s1r_l:
    ldr x1, [x26]
    cbz x1, .s1svm_chk
    mov x0, x20
    bl sys.streq
    cbnz x0, .s1r_hit
    add x26, x26, 16
    b .s1r_l
.s1r_hit:
    // [x26+8]: op2(0..7) | reg_ext(8..10) | pfx(16..23) | kind(24..27):
    //   0=r32, 1=r64(64only+REX.W), 2=addr_reg(umonitor), 3=r64(64only,no REX.W: senduipi)
    ldr x27, [x26, 8]
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    mov x26, x0
    lsr x5, x27, 24
    and x5, x5, 15
    cbz x5, .s1r_k0
    cmp x5, 1
    b.eq .s1r_k1
    cmp x5, 2
    b.eq .s1r_k2
    // kind 3: r64, 64-bit only, no REX.W (senduipi)
    cmp x21, 64
    b.ne .unsup
    cmp x26, 8
    b.ne .unsup
    b .s1r_em
.s1r_k0:
    cmp x26, 4
    b.ne .unsup
    b .s1r_em
.s1r_k1:
    cmp x21, 64
    b.ne .unsup
    cmp x26, 8
    b.ne .unsup
    b .s1r_em
.s1r_k2:
    // umonitor: addr-size reg (r32 in 32-bit, r32/r64 in 64-bit, r16/r32 in 16-bit)
    cmp x21, 64
    b.eq .s1r_k2_64
    cmp x26, 8
    b.eq .unsup
    cmp x26, 2
    b.lt .unsup
    b .s1r_em
.s1r_k2_64:
    cmp x26, 4
    b.eq .s1r_em
    cmp x26, 8
    b.ne .unsup
.s1r_em:
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    lsr x5, x27, 16
    and x5, x5, 0xff
    orr x4, x4, x5, lsl 8
    lsr x5, x27, 24
    and x5, x5, 15
    cmp x5, 2
    b.ne .s1r_n67
    lsl x6, x26, 3
    cmp x6, x21
    b.eq .s1r_n67
    orr x4, x4, 0x10
.s1r_n67:
    str x4, [sp, 64 + ES_PFX]
    cmp x5, 1
    b.ne .s1r_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
.s1r_nw:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    and x5, x27, 0xff
    lsl x5, x5, 8
    orr x5, x5, 0x0f
    str x5, [sp, 64 + ES_OP0]
    lsr x5, x27, 8
    and x5, x5, 7
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.s1svm_chk:
    // SVM 1-op reg forms: vmrun(D8)/vmload(DA)/vmsave(DB) ax/eax/rax, skinit(DE) eax
    mov x27, 0xd8
    mov x0, x20
    adr x1, .k_vmrun
    bl sys.streq
    cbnz x0, .svm1_go
    mov x27, 0xda
    mov x0, x20
    adr x1, .k_vmload
    bl sys.streq
    cbnz x0, .svm1_go
    mov x27, 0xdb
    mov x0, x20
    adr x1, .k_vmsave
    bl sys.streq
    cbnz x0, .svm1_go
    mov x27, 0xde
    mov x0, x20
    adr x1, .k_skinit
    bl sys.streq
    cbz x0, .sys_0f01_chk
.svm1_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x5, [x23, XO_RNUM]
    cbnz x5, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    lsl x26, x0, 3
    cmp x27, 0xde
    b.ne .svm1_asz
    cmp x26, 32
    b.ne .unsup
    mov x26, x21                // skinit eax never emits 0x67
    b .svm1_em
.svm1_asz:
    cmp x21, 64
    b.ne .svm1_n64
    cmp x26, 16
    b.eq .unsup
    b .svm1_em
.svm1_n64:
    cmp x26, 64
    b.eq .unsup
.svm1_em:
    bl .init_es
    cmp x26, x21
    b.eq .svm1_n67
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, 0x10
    str x4, [sp, 64 + ES_PFX]
.svm1_n67:
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x010f
    orr x4, x4, x27, lsl 16
    str x4, [sp, 64 + ES_OP0]
    b .build_and_finish
.do_xabort:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xf8c6
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish
.do_hreset:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    mov x5, 0xf3
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
    mov x4, 3
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x3a0f
    movk x4, 0x00f0, lsl 16
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1 | (3 << 8)
    str x4, [sp, 64 + ES_MODRM]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish
    b .sys_0f01_chk
.do_aam1: mov x26, 0xd4
    b .aa_imm_go
.do_aad1: mov x26, 0xd5
.aa_imm_go:
    cmp x21, 64
    b.eq .unsup
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_IMM
    b.ne .unsup
    ldr x0, [x23, XO_BASE_CLS]
    bl expr.eval
    cbz x3, .fail
    mov x27, x0
    mov x3, 1
    mov x4, 1
    bl imm_fits_sz
    cbz x0, .unsup
    bl .init_es
    mov x4, 1
    str x4, [sp, 64 + ES_OPLEN]
    str x26, [sp, 64 + ES_OP0]
    mov x4, 1
    str x4, [sp, 64 + ES_IBYTES]
    str x27, [sp, 64 + ES_IVAL]
    b .build_and_finish
.do_smsw: mov x27, 4
    b .msw_go
.do_lmsw: mov x27, 6
.msw_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .msw_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    cmp x27, 6
    b.ne .msw_r_ok
    cmp x0, 2
    b.ne .unsup                 // lmsw only accepts r16
.msw_r_ok:
    mov x26, x0
    bl .init_es
    cmp x27, 6
    b.eq .msw_r_noos
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.msw_r_noos:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x010f
    str x4, [sp, 64 + ES_OP0]
    lsl x4, x27, 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.msw_m:
    ldr x4, [x23, XO_SZHINT]
    cbz x4, .msw_mres
    cmp x4, 2
    b.ne .unsup
.msw_mres:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x010f
    str x4, [sp, 64 + ES_OP0]
    lsl x4, x27, 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.do_clf:  mov x26, 0
    mov x27, 7
    b .clf_go
.do_clfo: mov x26, 0x66
    mov x27, 7
    b .clf_go
.do_clwb: mov x26, 0x66
    mov x27, 6
.clf_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    cbz x26, .clf_np
    ldr x4, [sp, 64 + ES_PFX]
    orr x4, x4, x26, lsl 8
    str x4, [sp, 64 + ES_PFX]
.clf_np:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xae0f
    str x4, [sp, 64 + ES_OP0]
    lsl x4, x27, 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.do_rdpid:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x21, 64
    b.eq .rdp_64
    cmp x0, 4
    b.ne .unsup
    b .rdp_ok
.rdp_64:
    cmp x0, 8
    b.ne .unsup
.rdp_ok:
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    mov x5, 0xf3
    orr x4, x4, x5, lsl 8
    str x4, [sp, 64 + ES_PFX]
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xc70f
    str x4, [sp, 64 + ES_OP0]
    mov x4, 7 << 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.do_cx8b: mov x27, 0
    b .cx8_go
.do_cx16b:
    cmp x21, 64
    b.ne .unsup
    mov x27, 1
.cx8_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x23
    mov x1, 8
    lsl x1, x1, x27             // 8 for cmpxchg8b, 16 for cmpxchg16b
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    mov x4, 1
    str x4, [sp, 296]           // lock_ok = 1
    bl .init_es
    cbz x27, .cx8_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
.cx8_nw:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xc70f
    str x4, [sp, 64 + ES_OP0]
    mov x4, 1 << 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.do_rdrand: mov x27, 6
    b .rdr_go
.do_rdseed: mov x27, 7
.rdr_go:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xc70f
    str x4, [sp, 64 + ES_OP0]
    lsl x4, x27, 16
    str x4, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.do_nop_rm:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .nop_m
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl is_gp
    cbz x0, .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 2
    b.lt .unsup
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x1f0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.nop_m:
    ldr x26, [x23, XO_SZHINT]
    cbz x26, .err_ambig
    cmp x26, 2
    b.lt .unsup
    mov x0, x26
    bl is_gp_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x1f0f
    str x4, [sp, 64 + ES_OP0]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish
.sys_0f01_chk:
    // Memory-only 0F 01 /r: sgdt(0), sidt(1), lgdt(2), lidt(3), invlpg(7)
    adr x26, .sys_0f01_tbl
.s01_l:
    ldr x1, [x26]
    cbz x1, .sys_chk_0f00
    mov x0, x20
    bl sys.streq
    cbnz x0, .s01_found
    add x26, x26, 16
    b .s01_l
.s01_found:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x010f
    str x4, [sp, 64 + ES_OP0]
    ldr x5, [x26, 8]
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.sys_chk_0f00:
    // 0F 00 /0..5: sldt(0), str(1), lldt(2), ltr(3), verr(4), verw(5)
    adr x26, .sys_0f00_tbl
.s00_l:
    ldr x1, [x26]
    cbz x1, .sys_chk_fsgs
    mov x0, x20
    bl sys.streq
    cbnz x0, .s00_found
    add x26, x26, 16
    b .s00_l
.s00_found:
    ldr x27, [x26, 8]           // reg_ext 0..5
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.eq .s00_mem
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x27, 2
    b.lt .s00_sldt_r
    // lldt/ltr/verr/verw reg must be r16 (no 66 prefix)
    cmp x0, 2
    b.ne .unsup
    bl .init_es
    b .s00_reg_em
.s00_sldt_r:
    cmp x0, 2
    b.lt .unsup
    cmp x0, 8
    b.gt .unsup
    mov x26, x0
    bl .init_es
    add x0, sp, 64
    mov x1, x26
    mov x2, 0
    bl es_apply_osize
.s00_reg_em:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x000f
    str x4, [sp, 64 + ES_OP0]
    lsl x5, x27, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish
.s00_mem:
    mov x0, x23
    mov x1, 2
    bl check_mem_sz
    cbz x0, .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0x000f
    str x4, [sp, 64 + ES_OP0]
    lsl x5, x27, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

.sys_chk_fsgs:
    // rdfsbase(0), rdgsbase(1), wrfsbase(2), wrgsbase(3): F3 0F AE /r (64-bit mode, r32/r64)
    adr x26, .sys_fsgs_tbl
.sfg_l:
    ldr x1, [x26]
    cbz x1, .sys_chk_xsave
    mov x0, x20
    bl sys.streq
    cbnz x0, .sfg_found
    add x26, x26, 16
    b .sfg_l
.sfg_found:
    cmp x21, 64
    b.ne .unsup
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_REG
    b.ne .unsup
    ldr x0, [x23, XO_RCLS]
    bl reg_size
    cmp x0, 4
    b.eq .sfg_ok
    cmp x0, 8
    b.ne .unsup
.sfg_ok:
    mov x27, x0
    bl .init_es
    ldr x4, [sp, 64 + ES_PFX]
    movz x5, 0xf300
    orr x4, x4, x5              // mand_pfx = F3
    str x4, [sp, 64 + ES_PFX]
    add x0, sp, 64
    mov x1, x27
    mov x2, 0
    bl es_apply_osize
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    movz x4, 0xae0f
    str x4, [sp, 64 + ES_OP0]
    ldr x5, [x26, 8]
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    ldr x1, [x23, XO_RCLS]
    ldr x2, [x23, XO_RNUM]
    bl es_apply_rm_reg
    b .build_and_finish

.sys_chk_xsave:
    // FXSAVE/FXRSTOR/XSAVE/XRSTOR/XSAVEOPT (0F AE) and XSAVEC/XSAVES/XRSTORS (0F C7), mem only
    // Table entry: (name, op2 | (ext<<8) | (is64<<16))
    adr x26, .sys_xsave_tbl
.sxs_l:
    ldr x1, [x26]
    cbz x1, .unsup
    mov x0, x20
    bl sys.streq
    cbnz x0, .sxs_found
    add x26, x26, 16
    b .sxs_l
.sxs_found:
    ldr x27, [x26, 8]
    tst x27, 1 << 16
    b.eq .sxs_m
    cmp x21, 64
    b.ne .unsup
.sxs_m:
    ldr x4, [x23, XO_KIND]
    cmp x4, XOP_MEM
    b.ne .unsup
    mov x0, x19
    mov x1, x23
    mov x2, x21
    add x3, sp, 192
    bl resolve_mem
    cbz x0, .fail
    bl .init_es
    tst x27, 1 << 16
    b.eq .sxs_nw
    add x0, sp, 64
    mov x1, 8
    mov x2, 0
    bl es_apply_osize
.sxs_nw:
    mov x4, 2
    str x4, [sp, 64 + ES_OPLEN]
    and x4, x27, 0xff
    lsl x4, x4, 8
    orr x4, x4, 0x0f
    str x4, [sp, 64 + ES_OP0]
    lsr x5, x27, 8
    and x5, x5, 7
    lsl x5, x5, 16
    str x5, [sp, 64 + ES_MODRM]
    add x0, sp, 64
    add x1, sp, 192
    bl es_apply_rm_mem
    b .build_and_finish

// ---- Internal helpers for init_es ----
.init_es:
    add x0, sp, 64
    b .init_es_at
.init_es_off32:
    add x0, sp, 96
.init_es_at:
    mov x1, x19
    mov x2, x21
    b es_init

.build_and_finish:
    add x0, sp, 64
    add x1, sp, 32
    bl build_cand
    mov x0, sp
    add x1, sp, 32
    bl cand_consider

.finish:
    ldr x4, [x19, XI_LOCK]
    cbz x4, .fin_lock_ok
    ldr x5, [sp, 296]
    cbz x5, .unsup
.fin_lock_ok:
    ldrb w4, [sp, XC_VALID]
    cbz w4, .unsup
    ldrb w26, [sp, XC_LEN]
    ldr x5, [sp, 304 + 88]      // emit_mode
    cbz x5, .ret_sz
    ldrb w4, [sp, XC_RL_H]
    cbz w4, .fin_bytes
    ldr x6, [sp, 272]           // stmt*
    ldr x0, [x6, sapphire.SN_OFFSET]
    ldrb w7, [sp, XC_RL_O]
    add x0, x0, x7
    ldrb w1, [sp, XC_RL_T]
    ldr x2, [sp, XC_RL_S]
    ldrsb x7, [sp, XC_RL_A]
    ldr x8, [x28, sapphire.ST_TMP_BUF]
    ldr x3, [x8, XR_ADD_OFF]
    add x3, x3, x7
    bl core.emit_obj_reloc
.fin_bytes:
    add x0, sp, XC_BYTES
    mov x1, x26
    bl sys.out_bytes
.ret_sz:
    mov x0, x26
    mov x1, 1
    mov x2, 0
    b .ret_direct

.unsup:
    ldr x0, [x19, XI_FILE]
    ldr x1, [x19, XI_LINE]
    adr x2, .m_unsup
    bl sys.diag_err
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ret_direct:
    add sp, sp, 304
    ldr x27, [sp, 96]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// ---- x86 Mnemonic Tables ----
.k_nop:   byte "nop",0
.k_hlt:   byte "hlt",0
.k_ret:   byte "ret",0
.k_retn:  byte "retn",0
.k_retf:  byte "retf",0
.k_retfq: byte "retfq",0
.k_ljmp:  byte "ljmp",0
.k_lcall: byte "lcall",0
.k_fxsave:    byte "fxsave",0
.k_fxsave64:  byte "fxsave64",0
.k_fxrstor:   byte "fxrstor",0
.k_fxrstor64: byte "fxrstor64",0
.k_xsave:     byte "xsave",0
.k_xsave64:   byte "xsave64",0
.k_xrstor:    byte "xrstor",0
.k_xrstor64:  byte "xrstor64",0
.k_xsaveopt:  byte "xsaveopt",0
.k_xsaveopt64: byte "xsaveopt64",0
.k_xsavec:    byte "xsavec",0
.k_xsavec64:  byte "xsavec64",0
.k_xsaves:    byte "xsaves",0
.k_xsaves64:  byte "xsaves64",0
.k_xrstors:   byte "xrstors",0
.k_xrstors64: byte "xrstors64",0
.k_leave: byte "leave",0
.k_cli:   byte "cli",0
.k_sti:   byte "sti",0
.k_cld:   byte "cld",0
.k_std:   byte "std",0
.k_clc:   byte "clc",0
.k_stc:   byte "stc",0
.k_cmc:   byte "cmc",0
.k_int3:  byte "int3",0
.k_int:   byte "int",0
.k_movsb: byte "movsb",0
.k_movsw: byte "movsw",0
.k_movsd: byte "movsd",0
.k_movsq: byte "movsq",0
.k_stosb: byte "stosb",0
.k_stosw: byte "stosw",0
.k_stosd: byte "stosd",0
.k_stosq: byte "stosq",0
.k_lodsb: byte "lodsb",0
.k_lodsw: byte "lodsw",0
.k_lodsd: byte "lodsd",0
.k_lodsq: byte "lodsq",0
.k_cmpsb: byte "cmpsb",0
.k_cmpsw: byte "cmpsw",0
.k_cmpsd: byte "cmpsd",0
.k_cmpsq: byte "cmpsq",0
.k_scasb: byte "scasb",0
.k_scasw: byte "scasw",0
.k_scasd: byte "scasd",0
.k_scasq: byte "scasq",0
.k_pushf:  byte "pushf",0
.k_popf:   byte "popf",0
.k_pushfw: byte "pushfw",0
.k_popfw:  byte "popfw",0
.k_pushfd: byte "pushfd",0
.k_popfd:  byte "popfd",0
.k_pushfq: byte "pushfq",0
.k_popfq:  byte "popfq",0
.k_lahf:   byte "lahf",0
.k_sahf:   byte "sahf",0
.k_cbw:    byte "cbw",0
.k_cwde:   byte "cwde",0
.k_cdqe:   byte "cdqe",0
.k_cwd:    byte "cwd",0
.k_cdq:    byte "cdq",0
.k_cqo:    byte "cqo",0
.k_loope:  byte "loope",0
.k_loopz:  byte "loopz",0
.k_loopne: byte "loopne",0
.k_loopnz: byte "loopnz",0
.k_jcxz:   byte "jcxz",0
.k_jecxz:  byte "jecxz",0
.k_jrcxz:  byte "jrcxz",0
.k_enter:  byte "enter",0
.k_shld:   byte "shld",0
.k_shrd:   byte "shrd",0
.k_xchg:   byte "xchg",0
.k_cmpxchg: byte "cmpxchg",0
.k_cmpxchg8b: byte "cmpxchg8b",0
.k_cmpxchg16b: byte "cmpxchg16b",0
.k_xadd:   byte "xadd",0
.k_rdrand: byte "rdrand",0
.k_rdseed: byte "rdseed",0
.k_movbe:  byte "movbe",0
.k_aaa:    byte "aaa",0
.k_aas:    byte "aas",0
.k_daa:    byte "daa",0
.k_das:    byte "das",0
.k_salc:   byte "salc",0
.k_aam:    byte "aam",0
.k_aad:    byte "aad",0
.k_pusha:  byte "pusha",0
.k_popa:   byte "popa",0
.k_pushaw: byte "pushaw",0
.k_popaw:  byte "popaw",0
.k_pushad: byte "pushad",0
.k_popad:  byte "popad",0
.k_xlat:   byte "xlat",0
.k_xlatb:  byte "xlatb",0
.k_bound:  byte "bound",0
.k_arpl:   byte "arpl",0
.k_lds:    byte "lds",0
.k_les:    byte "les",0
.k_lfs:    byte "lfs",0
.k_lgs:    byte "lgs",0
.k_lss:    byte "lss",0
.k_smsw:   byte "smsw",0
.k_lmsw:   byte "lmsw",0
.k_clflush:    byte "clflush",0
.k_clflushopt: byte "clflushopt",0
.k_clwb:       byte "clwb",0
.k_monitor:    byte "monitor",0
.k_mwait:      byte "mwait",0
.k_clac:       byte "clac",0
.k_stac:       byte "stac",0
.k_endbr64:    byte "endbr64",0
.k_endbr32:    byte "endbr32",0
.k_invpcid:    byte "invpcid",0
.k_rdpid:      byte "rdpid",0
.k_ud0:        byte "ud0",0
.k_ud1:        byte "ud1",0
.k_andn:   byte "andn",0
.k_bextr:  byte "bextr",0
.k_blsi:   byte "blsi",0
.k_blsmsk: byte "blsmsk",0
.k_blsr:   byte "blsr",0
.k_bzhi:   byte "bzhi",0
.k_mulx:   byte "mulx",0
.k_pdep:   byte "pdep",0
.k_pext:   byte "pext",0
.k_rorx:   byte "rorx",0
.k_sarx:   byte "sarx",0
.k_shlx:   byte "shlx",0
.k_shrx:   byte "shrx",0
.k_adcx:   byte "adcx",0
.k_adox:   byte "adox",0
.k_vmxon:     byte "vmxon",0
.k_vmxoff:    byte "vmxoff",0
.k_vmclear:   byte "vmclear",0
.k_vmptrld:   byte "vmptrld",0
.k_vmptrst:   byte "vmptrst",0
.k_vmread:    byte "vmread",0
.k_vmwrite:   byte "vmwrite",0
.k_vmlaunch:  byte "vmlaunch",0
.k_vmresume:  byte "vmresume",0
.k_vmcall:    byte "vmcall",0
.k_vmfunc:    byte "vmfunc",0
.k_invept:    byte "invept",0
.k_invvpid:   byte "invvpid",0
.k_vmrun:     byte "vmrun",0
.k_vmload:    byte "vmload",0
.k_vmsave:    byte "vmsave",0
.k_vmmcall:   byte "vmmcall",0
.k_stgi:      byte "stgi",0
.k_clgi:      byte "clgi",0
.k_skinit:    byte "skinit",0
.k_invlpga:   byte "invlpga",0
.k_xbegin:    byte "xbegin",0
.k_xend:      byte "xend",0
.k_xabort:    byte "xabort",0
.k_xtest:     byte "xtest",0
.k_incsspd:   byte "incsspd",0
.k_incsspq:   byte "incsspq",0
.k_rdsspd:    byte "rdsspd",0
.k_rdsspq:    byte "rdsspq",0
.k_saveprevssp: byte "saveprevssp",0
.k_rstorssp:  byte "rstorssp",0
.k_wrssd:     byte "wrssd",0
.k_wrssq:     byte "wrssq",0
.k_wrussd:    byte "wrussd",0
.k_wrussq:    byte "wrussq",0
.k_setssbsy:  byte "setssbsy",0
.k_clrssbsy:  byte "clrssbsy",0
.k_rdpkru:    byte "rdpkru",0
.k_wrpkru:    byte "wrpkru",0
.k_wbnoinvd:  byte "wbnoinvd",0
.k_rsm:       byte "rsm",0
.k_serialize: byte "serialize",0
.k_movdiri:   byte "movdiri",0
.k_movdir64b: byte "movdir64b",0
.k_enqcmd:    byte "enqcmd",0
.k_enqcmds:   byte "enqcmds",0
.k_umonitor:  byte "umonitor",0
.k_umwait:    byte "umwait",0
.k_tpause:    byte "tpause",0
.k_getsec:    byte "getsec",0
.k_invlpgb:   byte "invlpgb",0
.k_tlbsync:   byte "tlbsync",0
.k_rdpru:     byte "rdpru",0
.k_mcommit:   byte "mcommit",0
.k_clzero:    byte "clzero",0
.k_monitorx:  byte "monitorx",0
.k_mwaitx:    byte "mwaitx",0
.k_hreset:    byte "hreset",0
.k_uiret:     byte "uiret",0
.k_testui:    byte "testui",0
.k_clui:      byte "clui",0
.k_stui:      byte "stui",0
.k_senduipi:  byte "senduipi",0
.k_cpuid: byte "cpuid",0
.k_rdtsc: byte "rdtsc",0
.k_ud2:        byte "ud2",0
.k_syscall:    byte "syscall",0
.k_xgetbv:     byte "xgetbv",0
.k_lfence:     byte "lfence",0
.k_mfence:     byte "mfence",0
.k_sfence:     byte "sfence",0
.k_vzeroupper: byte "vzeroupper",0
.k_vzeroall:   byte "vzeroall",0
.k_iret:  byte "iret",0
.k_iretw: byte "iretw",0
.k_iretd: byte "iretd",0
.k_iretq: byte "iretq",0
.k_into:  byte "into",0
.k_icebp: byte "icebp",0
.k_int1:  byte "int1",0
.k_pause: byte "pause",0
.k_wrmsr: byte "wrmsr",0
.k_rdmsr: byte "rdmsr",0
.k_rdpmc: byte "rdpmc",0
.k_rdtscp: byte "rdtscp",0
.k_wbinvd: byte "wbinvd",0
.k_invd:  byte "invd",0
.k_clts:  byte "clts",0
.k_swapgs: byte "swapgs",0
.k_sysret: byte "sysret",0
.k_sysretq: byte "sysretq",0
.k_sysenter: byte "sysenter",0
.k_sysexit: byte "sysexit",0
.k_sysexitq: byte "sysexitq",0
.k_xsetbv: byte "xsetbv",0
.k_insb:  byte "insb",0
.k_insw:  byte "insw",0
.k_insd:  byte "insd",0
.k_outsb: byte "outsb",0
.k_outsw: byte "outsw",0
.k_outsd: byte "outsd",0
.k_in:    byte "in",0
.k_out:   byte "out",0
.k_sgdt:  byte "sgdt",0
.k_sidt:  byte "sidt",0
.k_lgdt:  byte "lgdt",0
.k_lidt:  byte "lidt",0
.k_invlpg: byte "invlpg",0
.k_sldt:  byte "sldt",0
.k_str:   byte "str",0
.k_lldt:  byte "lldt",0
.k_ltr:   byte "ltr",0
.k_verr:  byte "verr",0
.k_verw:  byte "verw",0
.k_lar:   byte "lar",0
.k_lsl:   byte "lsl",0
.k_bt:    byte "bt",0
.k_bts:   byte "bts",0
.k_btr:   byte "btr",0
.k_btc:   byte "btc",0
.k_popcnt: byte "popcnt",0
.k_lzcnt:  byte "lzcnt",0
.k_tzcnt:  byte "tzcnt",0
.k_crc32:  byte "crc32",0
.k_kmovw:  byte "kmovw",0
.k_kmovq:  byte "kmovq",0
.k_vmovdqu64: byte "vmovdqu64",0
.k_vmovdqu32: byte "vmovdqu32",0
.k_vmovdqa64: byte "vmovdqa64",0
.k_vmovdqa32: byte "vmovdqa32",0
.k_vmovups:   byte "vmovups",0
.k_vmovaps:   byte "vmovaps",0
.k_rdfsbase: byte "rdfsbase",0
.k_rdgsbase: byte "rdgsbase",0
.k_wrfsbase: byte "wrfsbase",0
.k_wrgsbase: byte "wrgsbase",0
.k_jmp:   byte "jmp",0
.k_call:  byte "call",0
.k_loop:  byte "loop",0
.k_mov:   byte "mov",0
.k_movabs: byte "movabs",0
.k_add:   byte "add",0
.k_or:    byte "or",0
.k_adc:   byte "adc",0
.k_sbb:   byte "sbb",0
.k_and:   byte "and",0
.k_sub:   byte "sub",0
.k_xor:   byte "xor",0
.k_cmp:   byte "cmp",0
.k_test:  byte "test",0
.k_lea:   byte "lea",0
.k_movzx: byte "movzx",0
.k_movsx: byte "movsx",0
.k_movsxd: byte "movsxd",0
.k_bsf:   byte "bsf",0
.k_bsr:   byte "bsr",0
.k_rol:   byte "rol",0
.k_ror:   byte "ror",0
.k_rcl:   byte "rcl",0
.k_rcr:   byte "rcr",0
.k_shl:   byte "shl",0
.k_sal:   byte "sal",0
.k_shr:   byte "shr",0
.k_sar:   byte "sar",0
.k_imul:  byte "imul",0
.k_mul:   byte "mul",0
.k_div:   byte "div",0
.k_idiv:  byte "idiv",0
.k_not:   byte "not",0
.k_neg:   byte "neg",0
.k_push:  byte "push",0
.k_pop:   byte "pop",0
.k_inc:   byte "inc",0
.k_dec:   byte "dec",0
.k_bswap: byte "bswap",0

.m_br_rng: byte "branch target displacement out of range [-128, 127]", 0
.m_ambig:  byte "ambiguous operand size; specify byte, word, dword, or qword", 0
.m_unsup:  byte "unknown or unsupported x86 instruction/operand form", 0

align 8
.z_tbl:
    qword .k_nop,     (1<<24)|0x90, 0
    qword .k_hlt,     (1<<24)|0xf4, 0
    qword .k_ret,     (1<<24)|0xc3, 0
    qword .k_retn,    (1<<24)|0xc3, 0
    qword .k_retf,    (1<<24)|0xcb, 0
    qword .k_retfq,   (1<<24)|0xcb, 8
    qword .k_leave,   (1<<24)|0xc9, 0
    qword .k_cli,     (1<<24)|0xfa, 0
    qword .k_sti,     (1<<24)|0xfb, 0
    qword .k_cld,     (1<<24)|0xfc, 0
    qword .k_std,     (1<<24)|0xfd, 0
    qword .k_clc,     (1<<24)|0xf8, 0
    qword .k_stc,     (1<<24)|0xf9, 0
    qword .k_cmc,     (1<<24)|0xf5, 0
    qword .k_int3,    (1<<24)|0xcc, 0
    qword .k_icebp,   (1<<24)|0xf1, 0
    qword .k_int1,    (1<<24)|0xf1, 0
    qword .k_pause,   (2<<24)|(0x90<<8)|0xf3, 0
    qword .k_iret,    (1<<24)|0xcf, 0
    qword .k_iretw,   (1<<24)|0xcf, 2
    qword .k_iretd,   (1<<24)|0xcf, 4
    qword .k_iretq,   (1<<24)|0xcf, 8
    qword .k_insb,    (1<<24)|0x6c, 0
    qword .k_insw,    (1<<24)|0x6d, 2
    qword .k_insd,    (1<<24)|0x6d, 4
    qword .k_outsb,   (1<<24)|0x6e, 0
    qword .k_outsw,   (1<<24)|0x6f, 2
    qword .k_outsd,   (1<<24)|0x6f, 4
    qword .k_movsb,   (1<<24)|0xa4, 0
    qword .k_movsw,   (1<<24)|0xa5, 2
    qword .k_movsd,   (1<<24)|0xa5, 4
    qword .k_movsq,   (1<<24)|0xa5, 8
    qword .k_stosb,   (1<<24)|0xaa, 0
    qword .k_stosw,   (1<<24)|0xab, 2
    qword .k_stosd,   (1<<24)|0xab, 4
    qword .k_stosq,   (1<<24)|0xab, 8
    qword .k_lodsb,   (1<<24)|0xac, 0
    qword .k_lodsw,   (1<<24)|0xad, 2
    qword .k_lodsd,   (1<<24)|0xad, 4
    qword .k_lodsq,   (1<<24)|0xad, 8
    qword .k_cmpsb,   (1<<24)|0xa6, 0
    qword .k_cmpsw,   (1<<24)|0xa7, 2
    qword .k_cmpsd,   (1<<24)|0xa7, 4
    qword .k_cmpsq,   (1<<24)|0xa7, 8
    qword .k_scasb,   (1<<24)|0xae, 0
    qword .k_scasw,   (1<<24)|0xaf, 2
    qword .k_scasd,   (1<<24)|0xaf, 4
    qword .k_scasq,   (1<<24)|0xaf, 8
    qword .k_pushf,   (1<<24)|0x9c, 0
    qword .k_popf,    (1<<24)|0x9d, 0
    qword .k_pushfw,  (1<<24)|0x9c, 2
    qword .k_popfw,   (1<<24)|0x9d, 2
    qword .k_pushfd,  (1<<24)|0x9c, 4
    qword .k_popfd,   (1<<24)|0x9d, 4
    qword .k_pushfq,  (1<<24)|0x9c, 0
    qword .k_popfq,   (1<<24)|0x9d, 0
    qword .k_lahf,    (1<<24)|0x9f, 0
    qword .k_sahf,    (1<<24)|0x9e, 0
    qword .k_cbw,     (1<<24)|0x98, 2
    qword .k_cwde,    (1<<24)|0x98, 4
    qword .k_cdqe,    (1<<24)|0x98, 8
    qword .k_cwd,     (1<<24)|0x99, 2
    qword .k_cdq,     (1<<24)|0x99, 4
    qword .k_cqo,     (1<<24)|0x99, 8
    qword .k_aaa,     (1<<24)|0x37, 0
    qword .k_aas,     (1<<24)|0x3f, 0
    qword .k_daa,     (1<<24)|0x27, 0
    qword .k_das,     (1<<24)|0x2f, 0
    qword .k_salc,    (1<<24)|0xd6, 0
    qword .k_aam,     (2<<24)|(0x0a<<8)|0xd4, 0
    qword .k_aad,     (2<<24)|(0x0a<<8)|0xd5, 0
    qword .k_pusha,   (1<<24)|0x60, 0
    qword .k_popa,    (1<<24)|0x61, 0
    qword .k_pushaw,  (1<<24)|0x60, 2
    qword .k_popaw,   (1<<24)|0x61, 2
    qword .k_pushad,  (1<<24)|0x60, 4
    qword .k_popad,   (1<<24)|0x61, 4
    qword .k_xlat,    (1<<24)|0xd7, 0
    qword .k_xlatb,   (1<<24)|0xd7, 0
    qword .k_monitor, (3<<24)|(0xc8<<16)|(0x01<<8)|0x0f, 0
    qword .k_mwait,   (3<<24)|(0xc9<<16)|(0x01<<8)|0x0f, 0
    qword .k_clac,    (3<<24)|(0xca<<16)|(0x01<<8)|0x0f, 0
    qword .k_stac,    (3<<24)|(0xcb<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmcall,  (3<<24)|(0xc1<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmlaunch,(3<<24)|(0xc2<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmresume,(3<<24)|(0xc3<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmxoff,  (3<<24)|(0xc4<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmfunc,  (3<<24)|(0xd4<<16)|(0x01<<8)|0x0f, 0
    qword .k_xend,    (3<<24)|(0xd5<<16)|(0x01<<8)|0x0f, 0
    qword .k_xtest,   (3<<24)|(0xd6<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmrun,   (3<<24)|(0xd8<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmmcall, (3<<24)|(0xd9<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmload,  (3<<24)|(0xda<<16)|(0x01<<8)|0x0f, 0
    qword .k_vmsave,  (3<<24)|(0xdb<<16)|(0x01<<8)|0x0f, 0
    qword .k_stgi,    (3<<24)|(0xdc<<16)|(0x01<<8)|0x0f, 0
    qword .k_clgi,    (3<<24)|(0xdd<<16)|(0x01<<8)|0x0f, 0
    qword .k_skinit,  (3<<24)|(0xde<<16)|(0x01<<8)|0x0f, 0
    qword .k_invlpga, (3<<24)|(0xdf<<16)|(0x01<<8)|0x0f, 0
    qword .k_serialize,(3<<24)|(0xe8<<16)|(0x01<<8)|0x0f, 0
    qword .k_rdpkru,  (3<<24)|(0xee<<16)|(0x01<<8)|0x0f, 0
    qword .k_wrpkru,  (3<<24)|(0xef<<16)|(0x01<<8)|0x0f, 0
    qword .k_monitorx,(3<<24)|(0xfa<<16)|(0x01<<8)|0x0f, 0
    qword .k_mwaitx,  (3<<24)|(0xfb<<16)|(0x01<<8)|0x0f, 0
    qword .k_clzero,  (3<<24)|(0xfc<<16)|(0x01<<8)|0x0f, 0
    qword .k_rdpru,   (3<<24)|(0xfd<<16)|(0x01<<8)|0x0f, 0
    qword .k_invlpgb, (3<<24)|(0xfe<<16)|(0x01<<8)|0x0f, 0
    qword .k_tlbsync, (3<<24)|(0xff<<16)|(0x01<<8)|0x0f, 0
    qword .k_getsec,  (2<<24)|(0x37<<8)|0x0f, 0
    qword .k_rsm,     (2<<24)|(0xaa<<8)|0x0f, 0
    qword .k_cpuid,   (2<<24)|(0xa2<<8)|0x0f, 0
    qword .k_rdtsc,   (2<<24)|(0x31<<8)|0x0f, 0
    qword .k_wrmsr,   (2<<24)|(0x30<<8)|0x0f, 0
    qword .k_rdmsr,   (2<<24)|(0x32<<8)|0x0f, 0
    qword .k_rdpmc,   (2<<24)|(0x33<<8)|0x0f, 0
    qword .k_rdtscp,  (3<<24)|(0xf9<<16)|(0x01<<8)|0x0f, 0
    qword .k_wbinvd,  (2<<24)|(0x09<<8)|0x0f, 0
    qword .k_invd,    (2<<24)|(0x08<<8)|0x0f, 0
    qword .k_clts,    (2<<24)|(0x06<<8)|0x0f, 0
    qword .k_swapgs,  (3<<24)|(0xf8<<16)|(0x01<<8)|0x0f, 0
    qword .k_sysret,  (2<<24)|(0x07<<8)|0x0f, 0
    qword .k_sysretq, (2<<24)|(0x07<<8)|0x0f, 8
    qword .k_sysenter,(2<<24)|(0x34<<8)|0x0f, 0
    qword .k_sysexit, (2<<24)|(0x35<<8)|0x0f, 0
    qword .k_sysexitq,(2<<24)|(0x35<<8)|0x0f, 8
    qword .k_ud2,        (2<<24)|(0x0b<<8)|0x0f, 0
    qword .k_syscall,    (2<<24)|(0x05<<8)|0x0f, 0
    qword .k_xgetbv,     (3<<24)|(0xd0<<16)|(0x01<<8)|0x0f, 0
    qword .k_xsetbv,     (3<<24)|(0xd1<<16)|(0x01<<8)|0x0f, 0
    qword .k_lfence,     (3<<24)|(0xe8<<16)|(0xae<<8)|0x0f, 0
    qword .k_mfence,     (3<<24)|(0xf0<<16)|(0xae<<8)|0x0f, 0
    qword .k_sfence,     (3<<24)|(0xf8<<16)|(0xae<<8)|0x0f, 0
    qword .k_vzeroupper, (3<<24)|(0x77<<16)|(0xf8<<8)|0xc5, 0
    qword .k_vzeroall,   (3<<24)|(0x77<<16)|(0xfc<<8)|0xc5, 0
    qword 0, 0, 0

.sys_0f01_tbl:
    qword .k_sgdt, 0, .k_sidt, 1, .k_lgdt, 2, .k_lidt, 3, .k_invlpg, 7, 0, 0
.sys_0f00_tbl:
    qword .k_sldt, 0, .k_str, 1, .k_lldt, 2, .k_ltr, 3, .k_verr, 4, .k_verw, 5, 0, 0
.sys_fsgs_tbl:
    qword .k_rdfsbase, 0, .k_rdgsbase, 1, .k_wrfsbase, 2, .k_wrgsbase, 3, 0, 0
.bt_tbl:
    qword .k_bt, 0, .k_bts, 1, .k_btr, 2, .k_btc, 3, 0, 0
.cnt_tbl:
    qword .k_popcnt, 0xb8, .k_tzcnt, 0xbc, .k_lzcnt, 0xbd, 0, 0
.evex_mov_tbl:
    qword .k_vmovdqu64, 0x6f | (0x7f<<8) | (2<<16) | (1<<20)
    qword .k_vmovdqu32, 0x6f | (0x7f<<8) | (2<<16) | (0<<20)
    qword .k_vmovdqa64, 0x6f | (0x7f<<8) | (1<<16) | (1<<20)
    qword .k_vmovdqa32, 0x6f | (0x7f<<8) | (1<<16) | (0<<20)
    qword .k_vmovups,   0x10 | (0x11<<8) | (0<<16) | (0<<20)
    qword .k_vmovaps,   0x28 | (0x29<<8) | (0<<16) | (0<<20)
    qword 0, 0
.sys_xsave_tbl:
    qword .k_fxsave,     0xae | (0<<8),           .k_fxsave64,   0xae | (0<<8) | (1<<16)
    qword .k_fxrstor,    0xae | (1<<8),           .k_fxrstor64,  0xae | (1<<8) | (1<<16)
    qword .k_xsave,      0xae | (4<<8),           .k_xsave64,    0xae | (4<<8) | (1<<16)
    qword .k_xrstor,     0xae | (5<<8),           .k_xrstor64,   0xae | (5<<8) | (1<<16)
    qword .k_xsaveopt,   0xae | (6<<8),           .k_xsaveopt64, 0xae | (6<<8) | (1<<16)
    qword .k_xrstors,    0xc7 | (3<<8),           .k_xrstors64,  0xc7 | (3<<8) | (1<<16)
    qword .k_xsavec,     0xc7 | (4<<8),           .k_xsavec64,   0xc7 | (4<<8) | (1<<16)
    qword .k_xsaves,     0xc7 | (5<<8),           .k_xsaves64,   0xc7 | (5<<8) | (1<<16)
    qword 0, 0

.alu_tbl:
    qword .k_add, .k_or, .k_adc, .k_sbb, .k_and, .k_sub, .k_xor, .k_cmp
.z_no64_tbl:
    qword .k_pushfd, .k_popfd, .k_aaa, .k_aas, .k_daa, .k_das, .k_salc
    qword .k_aam, .k_aad, .k_pusha, .k_popa, .k_pushaw, .k_popaw, .k_pushad, .k_popad, 0
.bmi2_tbl:
    qword .k_blsr, 1, .k_blsmsk, 2, .k_blsi, 3, 0, 0
.bmi3_tbl:
    // op | (pp<<8) | (map<<10) | (pat<<12)
    qword .k_andn,  0xf2 | (0<<8) | (2<<10) | (0<<12)
    qword .k_mulx,  0xf6 | (3<<8) | (2<<10) | (0<<12)
    qword .k_pdep,  0xf5 | (3<<8) | (2<<10) | (0<<12)
    qword .k_pext,  0xf5 | (2<<8) | (2<<10) | (0<<12)
    qword .k_bextr, 0xf7 | (0<<8) | (2<<10) | (1<<12)
    qword .k_bzhi,  0xf5 | (0<<8) | (2<<10) | (1<<12)
    qword .k_shlx,  0xf7 | (1<<8) | (2<<10) | (1<<12)
    qword .k_sarx,  0xf7 | (2<<8) | (2<<10) | (1<<12)
    qword .k_shrx,  0xf7 | (3<<8) | (2<<10) | (1<<12)
    qword .k_rorx,  0xf0 | (3<<8) | (3<<10) | (2<<12)
    qword 0, 0
.z_f3_tbl:
    qword .k_endbr64,    (3<<24)|(0xfa<<16)|(0x1e<<8)|0x0f, 0
    qword .k_endbr32,    (3<<24)|(0xfb<<16)|(0x1e<<8)|0x0f, 0
    qword .k_wbnoinvd,   (2<<24)|(0x09<<8)|0x0f, 0
    qword .k_setssbsy,   (3<<24)|(0xe8<<16)|(0x01<<8)|0x0f, 0
    qword .k_saveprevssp,(3<<24)|(0xea<<16)|(0x01<<8)|0x0f, 0
    qword .k_mcommit,    (3<<24)|(0xfa<<16)|(0x01<<8)|0x0f, 0
    qword .k_uiret,      (3<<24)|(0xec<<16)|(0x01<<8)|0x0f, 1
    qword .k_testui,     (3<<24)|(0xed<<16)|(0x01<<8)|0x0f, 1
    qword .k_clui,       (3<<24)|(0xee<<16)|(0x01<<8)|0x0f, 1
    qword .k_stui,       (3<<24)|(0xef<<16)|(0x01<<8)|0x0f, 1
    qword 0, 0, 0
.sys_1m_tbl:
    // op2 | (reg_ext<<8) | (pfx<<16)
    qword .k_vmptrld,  0xc7 | (6<<8) | (0<<16)
    qword .k_vmptrst,  0xc7 | (7<<8) | (0<<16)
    qword .k_vmclear,  0xc7 | (6<<8) | (0x66<<16)
    qword .k_vmxon,    0xc7 | (6<<8) | (0xf3<<16)
    qword .k_rstorssp, 0x01 | (5<<8) | (0xf3<<16)
    qword .k_clrssbsy, 0xae | (6<<8) | (0xf3<<16)
    qword 0, 0
.sys_1r_tbl:
    // op2 | (reg_ext<<8) | (pfx<<16) | (kind<<24)
    qword .k_incsspd,  0xae | (5<<8) | (0xf3<<16) | (0<<24)
    qword .k_incsspq,  0xae | (5<<8) | (0xf3<<16) | (1<<24)
    qword .k_rdsspd,   0x1e | (1<<8) | (0xf3<<16) | (0<<24)
    qword .k_rdsspq,   0x1e | (1<<8) | (0xf3<<16) | (1<<24)
    qword .k_umonitor, 0xae | (6<<8) | (0xf3<<16) | (2<<24)
    qword .k_umwait,   0xae | (6<<8) | (0xf2<<16) | (0<<24)
    qword .k_tpause,   0xae | (6<<8) | (0x66<<16) | (0<<24)
    qword .k_senduipi, 0xc7 | (6<<8) | (0xf3<<16) | (3<<24)
    qword 0, 0
.wrss_tbl:
    // op3 | (pfx<<8) | (req_sz<<16)
    qword .k_movdiri, 0xf9 | (0<<8) | (0<<16)
    qword .k_wrssd,   0xf6 | (0<<8) | (4<<16)
    qword .k_wrssq,   0xf6 | (0<<8) | (8<<16)
    qword .k_wrussd,  0xf5 | (0x66<<8) | (4<<16)
    qword .k_wrussq,  0xf5 | (0x66<<8) | (8<<16)
    qword 0, 0
