// x86 x87 FPU Encoder & Disassembler (16-, 32-, 64-bit modes)

align 4
// Helper: emit_fixed_x87(x0=es, x1=best, x2=packed_ops, x3=oplen) -> x0=1, x1=1
emit_fixed_x87:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // es
    mov x20, x1                 // best
    str x3, [x19, x86_enc.ES_OPLEN]
    str x2, [x19, x86_enc.ES_OP0]
    mov x0, x19
    mov x1, x20
    bl x86_simd.finish_cand
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// Helper: emit_mem_x87(x0=insn, x1=op*, x2=mode_bits, x3=es, x4=mem, x5=best, x6=op_and_wait, x7=ext)
// op_and_wait: bits0..7 = op (D8..DF), bit8 = prepend 0x9B (fwait)
emit_mem_x87:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // insn
    mov x20, x1                 // op*
    mov x21, x2                 // mode_bits
    mov x22, x3                 // es
    mov x23, x4                 // mem
    mov x24, x5                 // best
    stp x6, x7, [sp, -16]!
    mov x0, x22
    mov x1, x19
    mov x2, x21
    bl x86_enc.es_init
    ldp x6, x7, [sp], 16
    tbz x6, 8, .emx_nowait
    mov x4, 2
    str x4, [x22, x86_enc.ES_OPLEN]
    and x5, x6, 255
    lsl x5, x5, 8
    mov x4, 0x9b
    orr x5, x5, x4
    str x5, [x22, x86_enc.ES_OP0]
    b .emx_mrm
.emx_nowait:
    mov x4, 1
    str x4, [x22, x86_enc.ES_OPLEN]
    and x5, x6, 255
    str x5, [x22, x86_enc.ES_OP0]
.emx_mrm:
    lsl x4, x7, 16
    str x4, [x22, x86_enc.ES_MODRM]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x23
    mov x5, -3                  // MEM ONLY
    mov x6, 0                   // size already validated by caller
    bl x86_simd.apply_rm_op
    cbz x0, .emx_unh
    cmp x0, 2
    b.eq .emx_err
    mov x0, x22
    mov x1, x24
    bl x86_simd.finish_cand
    b .emx_ret
.emx_unh:
    mov x0, 0
    mov x1, 0
    b .emx_ret
.emx_err:
    mov x0, 1
    mov x1, 0
.emx_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ---- Main x87 Encoder Entry ----
// try_encode(x0=insn, x1=mode_bits, x2=best*, x3=es*, x4=mem*) -> x0=handled(1/0), x1=ok(1/0)
try_encode:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x4,  [sp, 80]      // [sp,88] = mem*
    stp x2,  x3,  [sp, 96]      // [sp,96] = best*, [sp,104] = es*

    mov x19, x0                 // insn*
    mov x20, x1                 // mode_bits
    ldr x21, [x19, x86_enc.XI_MNEM]
    ldr x22, [x19, x86_enc.XI_NOPS]
    add x23, x19, x86_enc.XI_OPS
    add x24, x23, x86_enc.XO_SIZE

    // Quick reject: x87 mnemonics start with 'f' or "wait"
    ldrb w4, [x21]
    cmp w4, 'f'
    b.eq .is_x87
    cmp w4, 'w'
    b.ne .unhandled
.is_x87:

    // ==== 0-operand x87 instructions ====
    cbnz x22, .chk_1op
    adr x9, x87_0op_tbl
.z0_loop:
    ldr x1, [x9]
    cbz x1, .unhandled
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .z0_hit
    add x9, x9, 16
    b .z0_loop
.z0_hit:
    ldr x10, [x9, 8]            // op0|(op1<<8)|(op2<<16)|(len<<24)
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    and x2, x10, 0xffffff
    lsr x3, x10, 24
    bl emit_fixed_x87
    b .ret

    // ==== 1-operand x87 instructions ====
.chk_1op:
    cmp x22, 1
    b.ne .chk_2op

    // 1a. fnstsw ax (DF E0) / fstsw ax (9B DF E0)
    ldr x4, [x23, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .chk_1op_mem
    ldr x5, [x23, x86_enc.XO_RCLS]
    cmp x5, x86_enc.XR_GP16
    b.ne .chk_1op_st
    ldr x6, [x23, x86_enc.XO_RNUM]
    cbnz x6, .unhandled         // must be ax (rnum==0)
    mov x0, x21
    adr x1, s_fnstsw
    bl sys.streq
    movz x10, 0xe0df
    movk x10, 0x0200, lsl 16
    cbnz x0, .emit_1op_fix
    mov x0, x21
    adr x1, s_fstsw
    bl sys.streq
    movz x10, 0xdf9b
    movk x10, 0x03e0, lsl 16
    cbz x0, .unhandled
.emit_1op_fix:
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    and x2, x10, 0xffffff
    lsr x3, x10, 24
    bl emit_fixed_x87
    b .ret

.chk_1op_st:
    // 1b. 1-operand st(i): fld, fst, fstp, fxch, fcom, fcomp, fucom, fucomp, ffree, ffreep,
    //     fcomi, fcomip, fucomi, fucomip, faddp, fmulp, fsubp, fsubrp, fdivp, fdivrp
    cmp x5, x86_enc.XR_ST
    b.ne .unhandled
    adr x9, x87_1st_tbl
.s1_loop:
    ldr x1, [x9]
    cbz x1, .unhandled
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .s1_hit
    add x9, x9, 16
    b .s1_loop
.s1_hit:
    ldr x10, [x9, 8]            // op0 | (base_modrm << 8)
    ldr x6, [x23, x86_enc.XO_RNUM]
    add x10, x10, x6, lsl 8
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    mov x2, x10
    mov x3, 2
    bl emit_fixed_x87
    b .ret

.chk_1op_mem:
    cmp x4, x86_enc.XOP_MEM
    b.ne .unhandled
    ldr x25, [x23, x86_enc.XO_SZHINT] // 0, 2, 4, 8, 10, ...

    // 1c. Sized memory table (fld, fst, fstp, fild, fist, fistp, fisttp, fbld, fbstp,
    //     fadd..fdivr, fiadd..fidivr, fldcw, fnstcw, fstcw, fnstsw, fstsw, fldenv, fnstenv, fstenv, frstor, fnsave, fsave)
    // Entry (24 bytes): [0]=name, [8]=sz_req (0=any/unsized, 2/4/8/10=exact), [16]=op_and_wait | (ext << 16)
    adr x9, x87_mem_tbl
.m1_loop:
    ldr x1, [x9]
    cbz x1, .unhandled
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .m1_name
    add x9, x9, 24
    b .m1_loop
.m1_name:
    ldr x5, [x9, 8]             // sz_req
    // If sz_req == 0 (unsized env/state): accept szhint==0 only
    cbnz x5, .m1_chk_sz
    cbnz x25, .unhandled
    b .m1_go
.m1_chk_sz:
    // If szhint == 0, check if this entry is a single-size instruction (bit 24 set in [x9,16])
    cbnz x25, .m1_cmp_sz
    ldr x6, [x9, 16]
    tbnz x6, 24, .m1_go         // unambiguous single-size mem instruction (fldcw/fnstcw/fstcw/fnstsw/fstsw/fbld/fbstp)
    b .unhandled                // ambiguous size (e.g., `fld [rdi]` without dword/qword/tword)
.m1_cmp_sz:
    cmp x25, x5
    b.eq .m1_go
    add x9, x9, 24
    b .m1_loop
.m1_go:
    ldr x6, [x9, 16]
    lsr x7, x6, 16
    and x7, x7, 7               // ext
    and x6, x6, 0x1ff           // op | wait_flag
    mov x0, x19
    mov x1, x23
    mov x2, x20
    ldr x3, [sp, 104]
    ldr x4, [sp, 88]
    ldr x5, [sp, 96]
    bl emit_mem_x87
    b .ret

    // ==== 2-operand x87 instructions: st(0), st(i) or st(i), st(0) ====
.chk_2op:
    cmp x22, 2
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_KIND]
    ldr x5, [x24, x86_enc.XO_KIND]
    cmp x4, x86_enc.XOP_REG
    b.ne .unhandled
    cmp x5, x86_enc.XOP_REG
    b.ne .unhandled
    ldr x4, [x23, x86_enc.XO_RCLS]
    ldr x5, [x24, x86_enc.XO_RCLS]
    cmp x4, x86_enc.XR_ST
    b.ne .unhandled
    cmp x5, x86_enc.XR_ST
    b.ne .unhandled
    ldr x25, [x23, x86_enc.XO_RNUM] // r0
    ldr x26, [x24, x86_enc.XO_RNUM] // r1

    // Table entry (24 bytes):
    //   [0]=name, [8]=st0_sti_enc (0 if illegal), [16]=sti_st0_enc (0 if illegal)
    //   enc = op0 | (base_modrm << 8)
    adr x9, x87_2st_tbl
.s2_loop:
    ldr x1, [x9]
    cbz x1, .unhandled
    mov x0, x21
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .s2_hit
    add x9, x9, 24
    b .s2_loop
.s2_hit:
    // Prefer st(0), st(i) when r0==0 and st0_sti_enc != 0
    cbnz x25, .s2_chk_rev
    ldr x10, [x9, 8]
    cbz x10, .s2_chk_rev
    add x10, x10, x26, lsl 8
    b .s2_emit
.s2_chk_rev:
    cbnz x26, .unhandled        // one operand must be st(0)
    ldr x10, [x9, 16]
    cbz x10, .unhandled
    add x10, x10, x25, lsl 8
.s2_emit:
    str x10, [sp, -16]!
    ldr x0, [sp, 16 + 104]
    mov x1, x19
    mov x2, x20
    bl x86_enc.es_init
    ldr x10, [sp], 16
    ldr x0, [sp, 104]
    ldr x1, [sp, 96]
    mov x2, x10
    mov x3, 2
    bl emit_fixed_x87
    b .ret

.unhandled:
    mov x0, 0
    mov x1, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// ============================================================================
// x87 FPU Disassembler: disasm_x87(x0=Dec*, x1=op [0x9B or 0xD8..0xDF]) -> x0=ok
// ============================================================================
out_st:
    // x0=idx (0..7) -> outputs "st(N)"
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    adr x0, s_st_lp
    bl sys.out_cstr
    mov x0, x19
    bl sys.out_dec
    mov w0, ')'
    bl sys.out_push_byte
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

disasm_x87:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // Dec*
    mov x20, x1                 // op

    cmp x20, 0x9b
    b.ne .dx_esc
    adr x0, s_wait
    bl sys.out_cstr
    mov x0, 1
    b .dx_ret

.dx_esc:
    // Peek modrm byte
    ldr x4, [x19, x86_dis.DC_POS]
    ldr x5, [x19, x86_dis.DC_LEN]
    cmp x4, x5
    b.ge .dx_fail
    ldr x6, [x19, x86_dis.DC_CODE]
    ldrb w21, [x6, x4]          // modrm
    lsr w22, w21, 6             // mod
    cmp w22, 3
    b.eq .dx_reg

    // ---- Memory form (mod != 3): lookup in x87_dis_mem_tbl[(op-0xD8)*8 + ext] ----
    lsr w23, w21, 3
    and w23, w23, 7             // ext
    sub x4, x20, 0xd8
    lsl x4, x4, 3
    add x4, x4, x23             // 0..63
    lsl x4, x4, 4               // * 16 bytes per entry
    adr x5, x87_dis_mem_tbl
    ldr x22, [x5, x4]           // name (0 if invalid)
    cbz x22, .dx_fail
    add x4, x4, 8
    ldr x23, [x5, x4]           // sz (0=unsized, 2/4/8/10)
    mov x0, x19
    mov x1, x23
    cmp x23, 0
    cset x2, ne                 // show_sz = (sz != 0)
    mov x3, 0
    bl x86_dis.decode_modrm_str
    cbz x0, .dx_fail
    str x2, [sp, -16]!
    mov x0, x22
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_cstr
    mov x0, 1
    b .dx_ret

    // ---- Register form (mod == 3, modrm in C0..FF) ----
.dx_reg:
    // Consume modrm byte
    add x4, x4, 1
    str x4, [x19, x86_dis.DC_POS]
    // First check exact 2-byte fixed opcodes (op | (modrm<<8)) in x87_dis_fix_tbl
    orr x22, x20, x21, lsl 8
    adr x9, x87_dis_fix_tbl
.dxf_loop:
    ldr x4, [x9]
    cbz x4, .dx_reg_grp
    cmp x4, x22
    b.eq .dxf_hit
    add x9, x9, 16
    b .dxf_loop
.dxf_hit:
    ldr x0, [x9, 8]
    bl sys.out_cstr
    mov x0, 1
    b .dx_ret

.dx_reg_grp:
    // Group lookup: idx = (op - 0xD8)*8 + ((modrm >> 3) & 7), rm = modrm & 7
    lsr x23, x21, 3
    and x23, x23, 7             // grp (0..7)
    and x24, x21, 7             // sti (0..7)
    sub x4, x20, 0xd8
    lsl x4, x4, 3
    add x4, x4, x23             // 0..63
    lsl x4, x4, 4
    adr x5, x87_dis_reg_tbl
    ldr x22, [x5, x4]           // name (0 if invalid)
    cbz x22, .dx_fail
    add x4, x4, 8
    ldr x23, [x5, x4]           // fmt: 1="st(i)", 2="st(0), st(i)", 3="st(i), st(0)"
    mov x0, x22
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    cmp x23, 1
    b.ne .dxr_2
    mov x0, x24
    bl out_st
    mov x0, 1
    b .dx_ret
.dxr_2:
    cmp x23, 2
    b.ne .dxr_3
    mov x0, 0
    bl out_st
    adr x0, s_xcm
    bl sys.out_cstr
    mov x0, x24
    bl out_st
    mov x0, 1
    b .dx_ret
.dxr_3:
    mov x0, x24
    bl out_st
    adr x0, s_xcm
    bl sys.out_cstr
    mov x0, 0
    bl out_st
    mov x0, 1
    b .dx_ret

.dx_fail:
    mov x0, 0
.dx_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ============================================================================
// x87 Tables & Strings
// ============================================================================
s_st_lp:   byte "st(",0
s_xcm:     byte ", ",0
s_wait:    byte "wait",0
s_fwait:   byte "fwait",0
s_fnop:    byte "fnop",0
s_fchs:    byte "fchs",0
s_fabs:    byte "fabs",0
s_ftst:    byte "ftst",0
s_fxam:    byte "fxam",0
s_fld1:    byte "fld1",0
s_fldl2t:  byte "fldl2t",0
s_fldl2e:  byte "fldl2e",0
s_fldpi:   byte "fldpi",0
s_fldlg2:  byte "fldlg2",0
s_fldln2:  byte "fldln2",0
s_fldz:    byte "fldz",0
s_f2xm1:   byte "f2xm1",0
s_fyl2x:   byte "fyl2x",0
s_fptan:   byte "fptan",0
s_fpatan:  byte "fpatan",0
s_fxtract: byte "fxtract",0
s_fprem1:  byte "fprem1",0
s_fdecstp: byte "fdecstp",0
s_fincstp: byte "fincstp",0
s_fprem:   byte "fprem",0
s_fyl2xp1: byte "fyl2xp1",0
s_fsqrt:   byte "fsqrt",0
s_fsincos: byte "fsincos",0
s_frndint: byte "frndint",0
s_fscale:  byte "fscale",0
s_fsin:    byte "fsin",0
s_fcos:    byte "fcos",0
s_fcompp:  byte "fcompp",0
s_fucompp: byte "fucompp",0
s_fnclex:  byte "fnclex",0
s_fclex:   byte "fclex",0
s_fninit:  byte "fninit",0
s_finit:   byte "finit",0
s_fnstsw_ax: byte "fnstsw ax",0

s_fld:     byte "fld",0
s_fst:     byte "fst",0
s_fstp:    byte "fstp",0
s_fxch:    byte "fxch",0
s_fild:    byte "fild",0
s_fist:    byte "fist",0
s_fistp:   byte "fistp",0
s_fisttp:  byte "fisttp",0
s_fbld:    byte "fbld",0
s_fbstp:   byte "fbstp",0
s_fadd:    byte "fadd",0
s_fmul:    byte "fmul",0
s_fcom:    byte "fcom",0
s_fcomp:   byte "fcomp",0
s_fsub:    byte "fsub",0
s_fsubr:   byte "fsubr",0
s_fdiv:    byte "fdiv",0
s_fdivr:   byte "fdivr",0
s_faddp:   byte "faddp",0
s_fmulp:   byte "fmulp",0
s_fsubp:   byte "fsubp",0
s_fsubrp:  byte "fsubrp",0
s_fdivp:   byte "fdivp",0
s_fdivrp:  byte "fdivrp",0
s_fiadd:   byte "fiadd",0
s_fimul:   byte "fimul",0
s_ficom:   byte "ficom",0
s_ficomp:  byte "ficomp",0
s_fisub:   byte "fisub",0
s_fisubr:  byte "fisubr",0
s_fidiv:   byte "fidiv",0
s_fidivr:  byte "fidivr",0
s_fucom:   byte "fucom",0
s_fucomp:  byte "fucomp",0
s_fcomi:   byte "fcomi",0
s_fcomip:  byte "fcomip",0
s_fucomi:  byte "fucomi",0
s_fucomip: byte "fucomip",0
s_ffree:   byte "ffree",0
s_ffreep:  byte "ffreep",0
s_fcmovb:  byte "fcmovb",0
s_fcmove:  byte "fcmove",0
s_fcmovbe: byte "fcmovbe",0
s_fcmovu:  byte "fcmovu",0
s_fcmovnb: byte "fcmovnb",0
s_fcmovne: byte "fcmovne",0
s_fcmovnbe: byte "fcmovnbe",0
s_fcmovnu: byte "fcmovnu",0
s_fldcw:   byte "fldcw",0
s_fnstcw:  byte "fnstcw",0
s_fstcw:   byte "fstcw",0
s_fnstsw:  byte "fnstsw",0
s_fstsw:   byte "fstsw",0
s_fldenv:  byte "fldenv",0
s_fnstenv: byte "fnstenv",0
s_fstenv:  byte "fstenv",0
s_frstor:  byte "frstor",0
s_fnsave:  byte "fnsave",0
s_fsave:   byte "fsave",0

align 8
x87_0op_tbl:
    qword s_wait,    0x9b | (1<<24)
    qword s_fwait,   0x9b | (1<<24)
    qword s_fnop,    0xd0d9 | (2<<24)
    qword s_fchs,    0xe0d9 | (2<<24)
    qword s_fabs,    0xe1d9 | (2<<24)
    qword s_ftst,    0xe4d9 | (2<<24)
    qword s_fxam,    0xe5d9 | (2<<24)
    qword s_fld1,    0xe8d9 | (2<<24)
    qword s_fldl2t,  0xe9d9 | (2<<24)
    qword s_fldl2e,  0xead9 | (2<<24)
    qword s_fldpi,   0xebd9 | (2<<24)
    qword s_fldlg2,  0xecd9 | (2<<24)
    qword s_fldln2,  0xedd9 | (2<<24)
    qword s_fldz,    0xeed9 | (2<<24)
    qword s_f2xm1,   0xf0d9 | (2<<24)
    qword s_fyl2x,   0xf1d9 | (2<<24)
    qword s_fptan,   0xf2d9 | (2<<24)
    qword s_fpatan,  0xf3d9 | (2<<24)
    qword s_fxtract, 0xf4d9 | (2<<24)
    qword s_fprem1,  0xf5d9 | (2<<24)
    qword s_fdecstp, 0xf6d9 | (2<<24)
    qword s_fincstp, 0xf7d9 | (2<<24)
    qword s_fprem,   0xf8d9 | (2<<24)
    qword s_fyl2xp1, 0xf9d9 | (2<<24)
    qword s_fsqrt,   0xfad9 | (2<<24)
    qword s_fsincos, 0xfbd9 | (2<<24)
    qword s_frndint, 0xfcd9 | (2<<24)
    qword s_fscale,  0xfdd9 | (2<<24)
    qword s_fsin,    0xfed9 | (2<<24)
    qword s_fcos,    0xffd9 | (2<<24)
    qword s_fcompp,  0xd9de | (2<<24)
    qword s_fucompp, 0xe9da | (2<<24)
    qword s_fnclex,  0xe2db | (2<<24)
    qword s_fclex,   0xe2db9b | (3<<24)
    qword s_fninit,  0xe3db | (2<<24)
    qword s_finit,   0xe3db9b | (3<<24)
    // Implicit-operand 0-op forms (st(1))
    qword s_fxch,    0xc9d9 | (2<<24)
    qword s_fcom,    0xd1d8 | (2<<24)
    qword s_fcomp,   0xd9d8 | (2<<24)
    qword s_fucom,   0xe1dd | (2<<24)
    qword s_fucomp,  0xe9dd | (2<<24)
    qword s_faddp,   0xc1de | (2<<24)
    qword s_fmulp,   0xc9de | (2<<24)
    qword s_fsubrp,  0xe1de | (2<<24)
    qword s_fsubp,   0xe9de | (2<<24)
    qword s_fdivrp,  0xf1de | (2<<24)
    qword s_fdivp,   0xf9de | (2<<24)
    qword 0, 0

x87_1st_tbl:
    qword s_fld,     0xc0d9
    qword s_fxch,    0xc8d9
    qword s_fst,     0xd0dd
    qword s_fstp,    0xd8dd
    qword s_fcom,    0xd0d8
    qword s_fcomp,   0xd8d8
    qword s_fucom,   0xe0dd
    qword s_fucomp,  0xe8dd
    qword s_ffree,   0xc0dd
    qword s_ffreep,  0xc0df
    qword s_fcomi,   0xf0db
    qword s_fcomip,  0xf0df
    qword s_fucomi,  0xe8db
    qword s_fucomip, 0xe8df
    qword s_faddp,   0xc0de
    qword s_fmulp,   0xc8de
    qword s_fsubrp,  0xe0de
    qword s_fsubp,   0xe8de
    qword s_fdivrp,  0xf0de
    qword s_fdivp,   0xf8de
    qword 0, 0

x87_2st_tbl:
    // name, st(0),st(i) enc, st(i),st(0) enc
    qword s_fadd,     0xc0d8, 0xc0dc
    qword s_fmul,     0xc8d8, 0xc8dc
    qword s_fsub,     0xe0d8, 0xe8dc
    qword s_fsubr,    0xe8d8, 0xe0dc
    qword s_fdiv,     0xf0d8, 0xf8dc
    qword s_fdivr,    0xf8d8, 0xf0dc
    qword s_faddp,    0,      0xc0de
    qword s_fmulp,    0,      0xc8de
    qword s_fsubp,    0,      0xe8de
    qword s_fsubrp,   0,      0xe0de
    qword s_fdivp,    0,      0xf8de
    qword s_fdivrp,   0,      0xf0de
    qword s_fcomi,    0xf0db, 0
    qword s_fcomip,   0xf0df, 0
    qword s_fucomi,   0xe8db, 0
    qword s_fucomip,  0xe8df, 0
    qword s_fcmovb,   0xc0da, 0
    qword s_fcmove,   0xc8da, 0
    qword s_fcmovbe,  0xd0da, 0
    qword s_fcmovu,   0xd8da, 0
    qword s_fcmovnb,  0xc0db, 0
    qword s_fcmovne,  0xc8db, 0
    qword s_fcmovnbe, 0xd0db, 0
    qword s_fcmovnu,  0xd8db, 0
    qword 0, 0, 0

X87_UNAMB = 1 << 24
X87_WAIT  = 1 << 8

x87_mem_tbl:
    // name, sz_req (0=unsized), op | wait | (ext<<16) | (X87_UNAMB if single size)
    qword s_fld,     4,  0xd9 | (0<<16)
    qword s_fld,     8,  0xdd | (0<<16)
    qword s_fld,     10, 0xdb | (5<<16)
    qword s_fst,     4,  0xd9 | (2<<16)
    qword s_fst,     8,  0xdd | (2<<16)
    qword s_fstp,    4,  0xd9 | (3<<16)
    qword s_fstp,    8,  0xdd | (3<<16)
    qword s_fstp,    10, 0xdb | (7<<16)
    qword s_fbld,    10, 0xdf | (4<<16) | X87_UNAMB
    qword s_fbstp,   10, 0xdf | (6<<16) | X87_UNAMB
    qword s_fild,    2,  0xdf | (0<<16)
    qword s_fild,    4,  0xdb | (0<<16)
    qword s_fild,    8,  0xdf | (5<<16)
    qword s_fist,    2,  0xdf | (2<<16)
    qword s_fist,    4,  0xdb | (2<<16)
    qword s_fistp,   2,  0xdf | (3<<16)
    qword s_fistp,   4,  0xdb | (3<<16)
    qword s_fistp,   8,  0xdf | (7<<16)
    qword s_fisttp,  2,  0xdf | (1<<16)
    qword s_fisttp,  4,  0xdb | (1<<16)
    qword s_fisttp,  8,  0xdd | (1<<16)
    // FP arithmetic m32fp (D8) / m64fp (DC)
    qword s_fadd,    4,  0xd8 | (0<<16)
    qword s_fadd,    8,  0xdc | (0<<16)
    qword s_fmul,    4,  0xd8 | (1<<16)
    qword s_fmul,    8,  0xdc | (1<<16)
    qword s_fcom,    4,  0xd8 | (2<<16)
    qword s_fcom,    8,  0xdc | (2<<16)
    qword s_fcomp,   4,  0xd8 | (3<<16)
    qword s_fcomp,   8,  0xdc | (3<<16)
    qword s_fsub,    4,  0xd8 | (4<<16)
    qword s_fsub,    8,  0xdc | (4<<16)
    qword s_fsubr,   4,  0xd8 | (5<<16)
    qword s_fsubr,   8,  0xdc | (5<<16)
    qword s_fdiv,    4,  0xd8 | (6<<16)
    qword s_fdiv,    8,  0xdc | (6<<16)
    qword s_fdivr,   4,  0xd8 | (7<<16)
    qword s_fdivr,   8,  0xdc | (7<<16)
    // Integer arithmetic m16int (DE) / m32int (DA)
    qword s_fiadd,   2,  0xde | (0<<16)
    qword s_fiadd,   4,  0xda | (0<<16)
    qword s_fimul,   2,  0xde | (1<<16)
    qword s_fimul,   4,  0xda | (1<<16)
    qword s_ficom,   2,  0xde | (2<<16)
    qword s_ficom,   4,  0xda | (2<<16)
    qword s_ficomp,  2,  0xde | (3<<16)
    qword s_ficomp,  4,  0xda | (3<<16)
    qword s_fisub,   2,  0xde | (4<<16)
    qword s_fisub,   4,  0xda | (4<<16)
    qword s_fisubr,  2,  0xde | (5<<16)
    qword s_fisubr,  4,  0xda | (5<<16)
    qword s_fidiv,   2,  0xde | (6<<16)
    qword s_fidiv,   4,  0xda | (6<<16)
    qword s_fidivr,  2,  0xde | (7<<16)
    qword s_fidivr,  4,  0xda | (7<<16)
    // Control / environment / state
    qword s_fldcw,   2,  0xd9 | (5<<16) | X87_UNAMB
    qword s_fnstcw,  2,  0xd9 | (7<<16) | X87_UNAMB
    qword s_fstcw,   2,  0xd9 | X87_WAIT | (7<<16) | X87_UNAMB
    qword s_fnstsw,  2,  0xdd | (7<<16) | X87_UNAMB
    qword s_fstsw,   2,  0xdd | X87_WAIT | (7<<16) | X87_UNAMB
    qword s_fldenv,  0,  0xd9 | (4<<16)
    qword s_fnstenv, 0,  0xd9 | (6<<16)
    qword s_fstenv,  0,  0xd9 | X87_WAIT | (6<<16)
    qword s_frstor,  0,  0xdd | (4<<16)
    qword s_fnsave,  0,  0xdd | (6<<16)
    qword s_fsave,   0,  0xdd | X87_WAIT | (6<<16)
    qword 0, 0, 0

// Disassembler memory table: 64 entries = (op - 0xD8)*8 + ext -> (name, sz)
x87_dis_mem_tbl:
    // D8 /0..7 (m32fp)
    qword s_fadd, 4,    s_fmul, 4,    s_fcom, 4,    s_fcomp, 4
    qword s_fsub, 4,    s_fsubr, 4,   s_fdiv, 4,    s_fdivr, 4
    // D9 /0..7
    qword s_fld, 4,     0, 0,         s_fst, 4,     s_fstp, 4
    qword s_fldenv, 0,  s_fldcw, 2,   s_fnstenv, 0, s_fnstcw, 2
    // DA /0..7 (m32int)
    qword s_fiadd, 4,   s_fimul, 4,   s_ficom, 4,   s_ficomp, 4
    qword s_fisub, 4,   s_fisubr, 4,  s_fidiv, 4,   s_fidivr, 4
    // DB /0..7
    qword s_fild, 4,    s_fisttp, 4,  s_fist, 4,    s_fistp, 4
    qword 0, 0,         s_fld, 10,    0, 0,         s_fstp, 10
    // DC /0..7 (m64fp)
    qword s_fadd, 8,    s_fmul, 8,    s_fcom, 8,    s_fcomp, 8
    qword s_fsub, 8,    s_fsubr, 8,   s_fdiv, 8,    s_fdivr, 8
    // DD /0..7
    qword s_fld, 8,     s_fisttp, 8,  s_fst, 8,     s_fstp, 8
    qword s_frstor, 0,  0, 0,         s_fnsave, 0,  s_fnstsw, 2
    // DE /0..7 (m16int)
    qword s_fiadd, 2,   s_fimul, 2,   s_ficom, 2,   s_ficomp, 2
    qword s_fisub, 2,   s_fisubr, 2,  s_fidiv, 2,   s_fidivr, 2
    // DF /0..7
    qword s_fild, 2,    s_fisttp, 2,  s_fist, 2,    s_fistp, 2
    qword s_fbld, 10,   s_fild, 8,    s_fbstp, 10,  s_fistp, 8

// Disassembler exact 2-byte fixed reg-form table: (op | (modrm<<8), cstr*)
x87_dis_fix_tbl:
    qword 0xd0d9, s_fnop
    qword 0xe0d9, s_fchs
    qword 0xe1d9, s_fabs
    qword 0xe4d9, s_ftst
    qword 0xe5d9, s_fxam
    qword 0xe8d9, s_fld1
    qword 0xe9d9, s_fldl2t
    qword 0xead9, s_fldl2e
    qword 0xebd9, s_fldpi
    qword 0xecd9, s_fldlg2
    qword 0xedd9, s_fldln2
    qword 0xeed9, s_fldz
    qword 0xf0d9, s_f2xm1
    qword 0xf1d9, s_fyl2x
    qword 0xf2d9, s_fptan
    qword 0xf3d9, s_fpatan
    qword 0xf4d9, s_fxtract
    qword 0xf5d9, s_fprem1
    qword 0xf6d9, s_fdecstp
    qword 0xf7d9, s_fincstp
    qword 0xf8d9, s_fprem
    qword 0xf9d9, s_fyl2xp1
    qword 0xfad9, s_fsqrt
    qword 0xfbd9, s_fsincos
    qword 0xfcd9, s_frndint
    qword 0xfdd9, s_fscale
    qword 0xfed9, s_fsin
    qword 0xffd9, s_fcos
    qword 0xe9da, s_fucompp
    qword 0xe2db, s_fnclex
    qword 0xe3db, s_fninit
    qword 0xd9de, s_fcompp
    qword 0xe0df, s_fnstsw_ax
    qword 0, 0

// Disassembler register-group table: 64 entries = (op - 0xD8)*8 + ((modrm>>3)&7)
// fmt: 1="st(i)", 2="st(0), st(i)", 3="st(i), st(0)"
x87_dis_reg_tbl:
    // D8 C0..FF
    qword s_fadd, 2,    s_fmul, 2,    s_fcom, 1,    s_fcomp, 1
    qword s_fsub, 2,    s_fsubr, 2,   s_fdiv, 2,    s_fdivr, 2
    // D9 C0..FF (C0=fld, C8=fxch; D0..FF handled in fix_tbl)
    qword s_fld, 1,     s_fxch, 1,    0, 0,         0, 0
    qword 0, 0,         0, 0,         0, 0,         0, 0
    // DA C0..FF (fcmovb/e/be/u)
    qword s_fcmovb, 2,  s_fcmove, 2,  s_fcmovbe, 2, s_fcmovu, 2
    qword 0, 0,         0, 0,         0, 0,         0, 0
    // DB C0..FF (fcmovnb/ne/nbe/nu, fucomi, fcomi)
    qword s_fcmovnb, 2, s_fcmovne, 2, s_fcmovnbe, 2, s_fcmovnu, 2
    qword 0, 0,         s_fucomi, 2,  s_fcomi, 2,   0, 0
    // DC C0..FF (reversed sub/subr/div/divr!)
    qword s_fadd, 3,    s_fmul, 3,    0, 0,         0, 0
    qword s_fsubr, 3,   s_fsub, 3,    s_fdivr, 3,   s_fdiv, 3
    // DD C0..FF (ffree, fst, fstp, fucom, fucomp)
    qword s_ffree, 1,   0, 0,         s_fst, 1,     s_fstp, 1
    qword s_fucom, 1,   s_fucomp, 1,  0, 0,         0, 0
    // DE C0..FF (faddp, fmulp, fsubrp, fsubp, fdivrp, fdivp)
    qword s_faddp, 3,   s_fmulp, 3,   0, 0,         0, 0
    qword s_fsubrp, 3,  s_fsubp, 3,   s_fdivrp, 3,  s_fdivp, 3
    // DF C0..FF (ffreep, fucomip, fcomip)
    qword s_ffreep, 1,  0, 0,         0, 0,         0, 0
    qword 0, 0,         s_fucomip, 2, s_fcomip, 2,  0, 0
