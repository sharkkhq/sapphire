// AArch64 (ARMv8-A A64) Disassembler (written in AArch64 assembly)

align 4
// out_reg(x0=rnum, x1=is64, x2=sp_mode)
out_reg:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    and x19, x0, 31
    mov x20, x1
    cmp x19, 31
    b.eq .r31
    mov w0, 'w'
    mov w3, 'x'
    cmp x20, 0
    csel w0, w3, w0, ne
    bl sys.out_push_byte
    mov x0, x19
    bl sys.out_dec
    b .ret
.r31:
    cbnz x20, .r31_64
    adr x0, .s_wzr
    adr x1, .s_wsp
    cmp x2, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ret
.r31_64:
    adr x0, .s_xzr
    adr x1, .s_sp
    cmp x2, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.s_xzr: byte "xzr", 0
.s_sp:  byte "sp", 0
.s_wzr: byte "wzr", 0
.s_wsp: byte "wsp", 0

align 4
// out_comma()
out_comma:
    stp x29, x30, [sp, -16]!
    adr x0, .s_cm
    bl sys.out_cstr
    ldp x29, x30, [sp], 16
    ret
.s_cm: byte ", ", 0

align 4
// sign_ext(x0=val, x1=bits) -> x0
sign_ext:
    mov x2, 64
    sub x2, x2, x1
    lsl x0, x0, x2
    asr x0, x0, x2
    ret

// out_cond(x0=cond 0..15)
out_cond:
    stp x29, x30, [sp, -16]!
    and x0, x0, 15
    adr x1, .cond_names
    ldr x0, [x1, x0, lsl 3]
    bl sys.out_cstr
    ldp x29, x30, [sp], 16
    ret

.cn0:  byte "eq", 0
.cn1:  byte "ne", 0
.cn2:  byte "hs", 0
.cn3:  byte "lo", 0
.cn4:  byte "mi", 0
.cn5:  byte "pl", 0
.cn6:  byte "vs", 0
.cn7:  byte "vc", 0
.cn8:  byte "hi", 0
.cn9:  byte "ls", 0
.cn10: byte "ge", 0
.cn11: byte "lt", 0
.cn12: byte "gt", 0
.cn13: byte "le", 0
.cn14: byte "al", 0
.cn15: byte "nv", 0
align 8
.cond_names:
    qword .cn0, .cn1, .cn2, .cn3, .cn4, .cn5, .cn6, .cn7
    qword .cn8, .cn9, .cn10, .cn11, .cn12, .cn13, .cn14, .cn15

t_sh0: byte "lsl", 0
t_sh1: byte "lsr", 0
t_sh2: byte "asr", 0
t_sh3: byte "ror", 0
align 8
t_sh_names:
    qword t_sh0, t_sh1, t_sh2, t_sh3

t_ex0: byte "uxtb", 0
t_ex1: byte "uxth", 0
t_ex2: byte "uxtw", 0
t_ex3: byte "uxtx", 0
t_ex4: byte "sxtb", 0
t_ex5: byte "sxth", 0
t_ex6: byte "sxtw", 0
t_ex7: byte "sxtx", 0
align 8
t_ext_names:
    qword t_ex0, t_ex1, t_ex2, t_ex3, t_ex4, t_ex5, t_ex6, t_ex7

align 4
// disasm_one(w0=word, x1=pc) — appends decoded instruction text to ST_OUT_BUF
disasm_one:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov w19, w0                 // word (zero-extended in x19)
    mov x20, x1                 // pc
    and x21, x19, 31            // rd
    lsr x22, x19, 5
    and x22, x22, 31            // rn
    lsr x23, x19, 16
    and x23, x23, 31            // rm
    lsr x24, x19, 31            // sf

    // ---- 1. Exact fixed encodings ----
    movz x4, 0x201f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f1
    adr x0, t_s_nop
    bl sys.out_cstr
    b .ret
.f1: movz x4, 0x203f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f2
    adr x0, t_s_yield
    bl sys.out_cstr
    b .ret
.f2: movz x4, 0x205f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f3
    adr x0, t_s_wfe
    bl sys.out_cstr
    b .ret
.f3: movz x4, 0x207f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f4
    adr x0, t_s_wfi
    bl sys.out_cstr
    b .ret
.f4: movz x4, 0x209f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f5
    adr x0, t_s_sev
    bl sys.out_cstr
    b .ret
.f5: movz x4, 0x20bf
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f6
    adr x0, t_s_sevl
    bl sys.out_cstr
    b .ret
.f6: movz x4, 0x03e0
    movk x4, 0xd69f, lsl 16
    cmp x19, x4
    b.ne .f7
    adr x0, t_s_eret
    bl sys.out_cstr
    b .ret
.f7: movz x4, 0x3fdf
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f8
    adr x0, t_s_isb
    bl sys.out_cstr
    b .ret
.f8: movz x4, 0x3f5f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f9
    adr x0, t_s_clrex
    bl sys.out_cstr
    b .ret
.f9: movz x4, 0x03e0
    movk x4, 0xd6bf, lsl 16
    cmp x19, x4
    b.ne .f10
    adr x0, t_s_drps
    bl sys.out_cstr
    b .ret
.f10:
    movz x4, 0x309f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f11
    adr x0, t_s_ssbb
    bl sys.out_cstr
    b .ret
.f11:
    movz x4, 0x349f
    movk x4, 0xd503, lsl 16
    cmp x19, x4
    b.ne .f12
    adr x0, t_s_pssbb
    bl sys.out_cstr
    b .ret
.f12:
    // Fixed PAuth encodings (13 hints + retaa/retab/eretaa/eretab)
    adr x25, t_pauth_fixed_tbl
.pa_fx_lp:
    ldr x4, [x25]
    cbz x4, .pa_fx_done
    cmp x19, x4
    b.eq .pa_fx_hit
    add x25, x25, 16
    b .pa_fx_lp
.pa_fx_hit:
    ldr x0, [x25, 8]
    bl sys.out_cstr
    b .ret
.pa_fx_done:
    // WFET / WFIT: (w & 0xffffffc0) == 0xd5031000
    mov x4, 0xffffffc0
    and x5, x19, x4
    movz x6, 0x1000
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.ne .not_wfxt
    adr x0, t_s_wfet_op
    adr x1, t_s_wfit_op
    tst x19, 1 << 5
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret
.not_wfxt:
    // UDF #imm16: (w & 0xffff0000) == 0x00000000
    lsr x4, x19, 16
    cbnz x4, .not_udf
    adr x0, t_s_udf_sp
    bl sys.out_cstr
    and x0, x19, 0xffff
    bl sys.out_hex
    b .ret
.not_udf:
    // HINT #imm7: (w & 0xfffff01f) == 0xd503201f
    movz x4, 0xf01f
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0x201f
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.ne .not_hint
    adr x0, t_s_hint_sp
    bl sys.out_cstr
    lsr x0, x19, 5
    and x0, x0, 0x7f
    bl sys.out_dec
    b .ret
.not_hint:
    // CLREX #imm4: (w & 0xfffff0ff) == 0xd503305f
    movz x4, 0xf0ff
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0x305f
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.ne .not_clrex_imm
    adr x0, t_s_clrex_sp
    bl sys.out_cstr
    lsr x0, x19, 8
    and x0, x0, 15
    bl sys.out_dec
    b .ret
.not_clrex_imm:

    // Barriers: dsb/dmb/isb
    movz x4, 0xf0ff
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0x309f
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.eq .d_dsb
    movz x6, 0x30bf
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.eq .d_dmb
    movz x6, 0x30df
    movk x6, 0xd503, lsl 16
    cmp x5, x6
    b.ne .not_bar
    adr x0, t_s_isb_sp
    b .d_bar_go
.d_dmb:
    adr x0, t_s_dmb_sp
    b .d_bar_go
.d_dsb:
    adr x0, t_s_dsb_sp
.d_bar_go:
    bl sys.out_cstr
    lsr x0, x19, 8
    and x0, x0, 15
    adr x1, t_bar_names
    ldr x2, [x1, x0, lsl 3]
    cbz x2, .d_bar_hex
    mov x0, x2
    bl sys.out_cstr
    b .ret
.d_bar_hex:
    bl sys.out_hex
    b .ret

.not_bar:
    // MSR PSTATE immediate: 0xd500401f | (op1<<16) | (crm<<8) | (op2<<5)
    movz x4, 0xf01f
    movk x4, 0xfff8, lsl 16
    and x5, x19, x4
    movz x6, 0x401f
    movk x6, 0xd500, lsl 16
    cmp x5, x6
    b.ne .not_pstate
    lsr x4, x19, 16
    and x4, x4, 7               // op1
    lsr x5, x19, 5
    and x5, x5, 7               // op2
    cbnz x4, .ps_chk3
    cmp x5, 5
    b.ne .not_pstate
    adr x0, t_s_msr_spsel
    b .ps_go
.ps_chk3:
    cmp x4, 3
    b.ne .not_pstate
    cmp x5, 6
    b.eq .ps_dset
    cmp x5, 7
    b.ne .not_pstate
    adr x0, t_s_msr_dclr
    b .ps_go
.ps_dset:
    adr x0, t_s_msr_dset
.ps_go:
    bl sys.out_cstr
    lsr x0, x19, 8
    and x0, x0, 15
    bl sys.out_hex
    b .ret

.not_pstate:
    // SYS aliases: ic / dc / tlbi / at (0xd5080000..0xd50fffff)
    movz x4, 0xfff8, lsl 16
    and x5, x19, x4
    movz x6, 0xd508, lsl 16
    cmp x5, x6
    b.ne .not_sysop
    adr x25, a64_enc.a64_sysop_tbl
.d_so_loop:
    ldr x4, [x25]
    cbz x4, .not_sysop
    ldr x5, [x25, 16]           // base_word
    ldr x6, [x25, 24]           // has_rt
    cbnz x6, .d_so_rt
    cmp x19, x5
    b.ne .d_so_next
    mov x0, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [x25, 8]
    bl sys.out_cstr
    b .ret
.d_so_rt:
    bic x7, x19, 31
    cmp x7, x5
    b.ne .d_so_next
    mov x0, x4
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [x25, 8]
    bl sys.out_cstr
    bl out_comma
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret
.d_so_next:
    add x25, x25, 32
    b .d_so_loop

.not_sysop:
    // Generic SYS / SYSL: (w & 0xffd80000) == 0xd5080000
    movz x4, 0xffd8, lsl 16
    and x5, x19, x4
    movz x6, 0xd508, lsl 16
    cmp x5, x6
    b.ne .not_sys_gen
    tst x19, 1 << 21
    b.ne .d_sysl
    adr x0, t_s_sys_sp
    bl sys.out_cstr
    lsr x0, x19, 16
    and x0, x0, 7
    bl sys.out_dec
    bl out_comma
    mov w0, 'c'
    bl sys.out_push_byte
    lsr x0, x19, 12
    and x0, x0, 15
    bl sys.out_dec
    bl out_comma
    mov w0, 'c'
    bl sys.out_push_byte
    lsr x0, x19, 8
    and x0, x0, 15
    bl sys.out_dec
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 7
    bl sys.out_dec
    cmp x21, 31
    b.eq .ret
    bl out_comma
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret
.d_sysl:
    adr x0, t_s_sysl_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 16
    and x0, x0, 7
    bl sys.out_dec
    bl out_comma
    mov w0, 'c'
    bl sys.out_push_byte
    lsr x0, x19, 12
    and x0, x0, 15
    bl sys.out_dec
    bl out_comma
    mov w0, 'c'
    bl sys.out_push_byte
    lsr x0, x19, 8
    and x0, x0, 15
    bl sys.out_dec
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 7
    bl sys.out_dec
    b .ret

.not_sys_gen:
    // MRS / MSR
    movz x4, 0xfff0, lsl 16
    and x5, x19, x4
    movz x6, 0xd530, lsl 16
    cmp x5, x6
    b.eq .d_mrs
    movz x6, 0xd510, lsl 16
    cmp x5, x6
    b.eq .d_msr
    b .not_sysr
.d_mrs:
    adr x0, t_s_mrs_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 0x7fff
    mov x1, 0
    bl out_sysreg
    b .ret
.d_msr:
    adr x0, t_s_msr_sp
    bl sys.out_cstr
    lsr x0, x19, 5
    and x0, x0, 0x7fff
    mov x1, 1
    bl out_sysreg
    bl out_comma
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret

.not_sysr:
    // Exceptions: svc/hvc/smc/brk/hlt/dcps1-3
    movz x4, 0x001f
    movk x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0001
    movk x6, 0xd400, lsl 16
    cmp x5, x6
    b.eq .d_svc
    movz x6, 0x0002
    movk x6, 0xd400, lsl 16
    cmp x5, x6
    b.eq .d_hvc
    movz x6, 0x0003
    movk x6, 0xd400, lsl 16
    cmp x5, x6
    b.eq .d_smc
    movz x6, 0xd420, lsl 16
    cmp x5, x6
    b.eq .d_brk
    movz x6, 0xd440, lsl 16
    cmp x5, x6
    b.eq .d_hlt
    movz x6, 0x0001
    movk x6, 0xd4a0, lsl 16
    cmp x5, x6
    b.eq .d_dcps1
    movz x6, 0x0002
    movk x6, 0xd4a0, lsl 16
    cmp x5, x6
    b.eq .d_dcps2
    movz x6, 0x0003
    movk x6, 0xd4a0, lsl 16
    cmp x5, x6
    b.eq .d_dcps3
    b .not_exc
.d_svc: adr x0, t_s_svc_sp
    b .d_exc_go
.d_hvc: adr x0, t_s_hvc_sp
    b .d_exc_go
.d_smc: adr x0, t_s_smc_sp
    b .d_exc_go
.d_brk: adr x0, t_s_brk_sp
    b .d_exc_go
.d_hlt: adr x0, t_s_hlt_sp
    b .d_exc_go
.d_dcps1: adr x0, t_s_dcps1
    b .d_dcps_go
.d_dcps2: adr x0, t_s_dcps2
    b .d_dcps_go
.d_dcps3: adr x0, t_s_dcps3
.d_dcps_go:
    bl sys.out_cstr
    lsr x0, x19, 5
    and x0, x0, 0xffff
    cbz x0, .ret
    mov w0, ' '
    bl sys.out_push_byte
    lsr x0, x19, 5
    and x0, x0, 0xffff
    bl sys.out_hex
    b .ret
.d_exc_go:
    bl sys.out_cstr
    lsr x0, x19, 5
    and x0, x0, 0xffff
    bl sys.out_hex
    b .ret

.not_exc:
    // br / blr / ret
    movz x4, 0xfc1f
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0xd61f, lsl 16
    cmp x5, x6
    b.eq .d_br
    movz x6, 0xd63f, lsl 16
    cmp x5, x6
    b.eq .d_blr
    movz x6, 0xd65f, lsl 16
    cmp x5, x6
    b.ne .not_rbr
    cmp x22, 30
    b.ne .d_ret_r
    adr x0, t_s_ret
    bl sys.out_cstr
    b .ret
.d_ret_r: adr x0, t_s_ret_sp
    b .d_rbr_go
.d_br:    adr x0, t_s_br_sp
    b .d_rbr_go
.d_blr:   adr x0, t_s_blr_sp
.d_rbr_go:
    bl sys.out_cstr
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret

.not_rbr:
    // PAuth indirect branches: braaz/brabz/blraaz/blrabz (0xd61f081f..) & braa/brab/blraa/blrab (0xd71f0800..)
    movz x4, 0xf81f
    movk x4, 0xffdf, lsl 16
    and x5, x19, x4
    movz x6, 0x081f
    movk x6, 0xd61f, lsl 16
    cmp x5, x6
    b.ne .chk_braa
    lsr x4, x19, 21
    and x4, x4, 1               // bl
    lsr x5, x19, 10
    and x5, x5, 1               // b
    orr x4, x5, x4, lsl 1
    adr x6, t_brz_names
    ldr x0, [x6, x4, lsl 3]
    b .d_rbr_go
.chk_braa:
    movz x4, 0xf800
    movk x4, 0xffdf, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0xd71f, lsl 16
    cmp x5, x6
    b.ne .not_pabr
    lsr x4, x19, 21
    and x4, x4, 1
    lsr x5, x19, 10
    and x5, x5, 1
    orr x4, x5, x4, lsl 1
    adr x6, t_bra_names
    ldr x0, [x6, x4, lsl 3]
    bl sys.out_cstr
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, 1
    mov x2, 1                   // Rm allows SP
    bl out_reg
    b .ret

.not_pabr:
    // B / BL
    movz x4, 0x7c00, lsl 16
    and x5, x19, x4
    movz x6, 0x1400, lsl 16
    cmp x5, x6
    b.ne .not_b
    adr x0, t_s_b_sp
    adr x1, t_s_bl_sp
    cmp x24, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    and x0, x19, 0x3ffffff
    mov x1, 26
    bl sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .ret

.not_b:
    // B.cond
    movz x4, 0x0010
    movk x4, 0xff00, lsl 16
    and x5, x19, x4
    movz x6, 0x5400, lsl 16
    cmp x5, x6
    b.ne .not_bcond
    adr x0, t_s_bdot
    bl sys.out_cstr
    and x0, x19, 15
    bl out_cond
    mov w0, ' '
    bl sys.out_push_byte
    lsr x0, x19, 5
    and x0, x0, 0x7ffff
    mov x1, 19
    bl sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .ret

.not_bcond:
    // CBZ / CBNZ
    movz x4, 0x7e00, lsl 16
    and x5, x19, x4
    movz x6, 0x3400, lsl 16
    cmp x5, x6
    b.ne .not_cbz
    adr x0, t_s_cbz_sp
    adr x1, t_s_cbnz_sp
    tst x19, 1 << 24
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 0x7ffff
    mov x1, 19
    bl sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .ret

.not_cbz:
    // TBZ / TBNZ
    movz x6, 0x3600, lsl 16
    cmp x5, x6
    b.ne .not_tbz
    adr x0, t_s_tbz_sp
    adr x1, t_s_tbnz_sp
    tst x19, 1 << 24
    csel x0, x1, x0, ne
    bl sys.out_cstr
    lsr x25, x19, 19
    and x25, x25, 31
    orr x25, x25, x24, lsl 5
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x25
    bl sys.out_dec
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 0x3fff
    mov x1, 14
    bl sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .ret

.not_tbz:
    // ADR / ADRP
    movz x4, 0x1f00, lsl 16
    and x5, x19, x4
    movz x6, 0x1000, lsl 16
    cmp x5, x6
    b.ne .not_adr
    adr x0, t_s_adr_sp
    adr x1, t_s_adrp_sp
    cmp x24, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x5, x19, 29
    and x5, x5, 3
    lsr x6, x19, 5
    and x6, x6, 0x7ffff
    orr x0, x5, x6, lsl 2
    mov x1, 21
    bl sign_ext
    cbnz x24, .d_adrp
    add x0, x20, x0
    bl sys.out_hex
    b .ret
.d_adrp:
    and x4, x20, ~0xfff
    add x0, x4, x0, lsl 12
    bl sys.out_hex
    b .ret

.not_adr:
    // Add/Sub imm
    movz x4, 0x1f80, lsl 16
    and x5, x19, x4
    movz x6, 0x1100, lsl 16
    cmp x5, x6
    b.ne .not_asi
    lsr x25, x19, 29
    and x25, x25, 3             // (op<<1)|S
    lsr x26, x19, 10
    and x26, x26, 0xfff         // unshifted imm12
    tst x19, 1 << 22
    cset x4, ne                 // sh (lsl #12)
    // mov sp alias: add rd, rn, #0 (sh==0) with rd==31 or rn==31
    cbnz x25, .asi_nc
    cbnz x26, .asi_nc
    cbnz x4, .asi_nc
    cmp x21, 31
    b.eq .asi_movsp
    cmp x22, 31
    b.ne .asi_nc
.asi_movsp:
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 1
    bl out_reg
    b .ret
.asi_nc:
    // cmp/cmn if S==1 and rd==31
    tst x25, 1
    b.eq .asi_3op
    cmp x21, 31
    b.ne .asi_3op
    adr x0, t_s_cmn_sp
    adr x1, t_s_cmp_sp
    tst x25, 2
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x0, x26
    bl sys.out_hex
    tst x19, 1 << 22
    b.eq .ret
    adr x0, t_s_lsl_sp
    bl sys.out_cstr
    mov x0, 12
    bl sys.out_dec
    b .ret
.asi_3op:
    adr x4, t_as_names
    ldr x0, [x4, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    eor x2, x25, 1
    and x2, x2, 1
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x0, x26
    bl sys.out_hex
    tst x19, 1 << 22
    b.eq .ret
    adr x0, t_s_lsl_sp
    bl sys.out_cstr
    mov x0, 12
    bl sys.out_dec
    b .ret

.not_asi:
    // Logical immediate
    movz x6, 0x1200, lsl 16
    cmp x5, x6
    b.ne .not_logi
    lsr x0, x19, 22
    and x0, x0, 1
    lsr x1, x19, 16
    and x1, x1, 0x3f
    lsr x2, x19, 10
    and x2, x2, 0x3f
    mov x3, 32
    mov x4, 64
    cmp x24, 0
    csel x3, x3, x4, eq
    bl a64_enc.decode_bitmask
    cbz x0, .unknown
    mov x26, x1                 // val
    lsr x25, x19, 29
    and x25, x25, 3
    cmp x25, 1
    b.ne .li_chk_tst
    cmp x22, 31
    b.ne .li_nt
    // Only alias ORR (imm) to MOV if Rd==31 (SP/WSP) OR value is NOT encodable as MOVZ/MOVN
    cmp x21, 31
    b.eq .li_mov_alias
    mov x0, x26
    mov x1, x24
    bl is_movwide
    cbnz x0, .li_nt
.li_mov_alias:
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x0, x26
    bl sys.out_hex
    b .ret
.li_chk_tst:
    // tst alias: ands xzr/wzr, rn, #imm
    cmp x25, 3
    b.ne .li_nt
    cmp x21, 31
    b.ne .li_nt
    adr x0, t_s_tst_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x26
    bl sys.out_hex
    b .ret
.li_nt:
    adr x4, t_li_names
    ldr x0, [x4, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    cmp x25, 3
    cset x2, ne
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x26
    bl sys.out_hex
    b .ret

.not_logi:
    // Move wide (movn/movz/movk)
    movz x6, 0x1280, lsl 16
    cmp x5, x6
    b.ne .not_mw
    lsr x25, x19, 29
    and x25, x25, 3
    cmp x25, 1
    b.eq .unknown
    lsr x26, x19, 21
    and x26, x26, 3
    cbnz x24, .mw_hw_ok
    cmp x26, 2
    b.hs .unknown               // 32-bit movn/movz/movk with hw>=2 is unallocated
.mw_hw_ok:
    lsr x4, x19, 5
    and x4, x4, 0xffff          // imm16
    // Preferred MOV alias for MOVZ (opc==2) and MOVN (opc==0)
    cmp x25, 2
    b.eq .mw_try_movz
    cbnz x25, .mw_raw
    // MOVN: alias to MOV if !(imm16==0 && hw!=0) && !(sf==0 && imm16==0xffff)
    cbnz x4, .mw_mn_nz
    cbnz x26, .mw_raw
.mw_mn_nz:
    cbnz x24, .mw_mn_alias
    movz x5, 0xffff
    cmp x4, x5
    b.eq .mw_raw
.mw_mn_alias:
    lsl x5, x26, 4
    lsl x4, x4, x5
    mvn x4, x4
    cbnz x24, .mw_emit_mov
    and x4, x4, 0xffffffff
    b .mw_emit_mov
.mw_try_movz:
    // MOVZ: alias to MOV if !(imm16==0 && hw!=0)
    cbnz x4, .mw_mz_alias
    cbnz x26, .mw_raw
.mw_mz_alias:
    lsl x5, x26, 4
    lsl x4, x4, x5
.mw_emit_mov:
    str x4, [sp, -16]!
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .ret
.mw_raw:
    adr x4, t_mw_names
    ldr x0, [x4, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 0xffff
    bl sys.out_hex
    cbz x26, .ret
    adr x0, t_s_lsl_sp
    bl sys.out_cstr
    lsl x0, x26, 4
    bl sys.out_dec
    b .ret

.not_mw:
    // Bitfield (sbfm/bfm/ubfm + preferred aliases)
    movz x6, 0x1300, lsl 16
    cmp x5, x6
    b.ne .not_bf
    lsr x25, x19, 29
    and x25, x25, 3             // opc: 0=sbfm, 1=bfm, 2=ubfm
    cmp x25, 3
    b.eq .unknown
    // Architectural N == sf check
    lsr x4, x19, 22
    and x4, x4, 1
    cmp x4, x24
    b.ne .unknown
    lsr x4, x19, 16
    and x4, x4, 0x3f            // immr
    lsr x5, x19, 10
    and x5, x5, 0x3f            // imms
    mov x6, 32
    mov x7, 64
    cmp x24, 0
    csel x6, x6, x7, eq         // width = 32 or 64
    sub x7, x6, 1               // max = 31 or 63
    cmp x4, x6
    b.ge .unknown
    cmp x5, x6
    b.ge .unknown
    // Check preferred aliases
    cbz x25, .bf_sbfm
    cmp x25, 2
    b.eq .bf_ubfm
    // opc == 1 (bfm): bfi if imms < immr, else bfxil
    cmp x5, x4
    b.lt .bf_bfi
    adr x0, t_s_bfxil_op
    b .bf_emit_x
.bf_bfi:
    cmp x22, 31
    b.eq .bf_bfc
    adr x0, t_s_bfi_op
    b .bf_emit_iz
.bf_bfc:
    // bfc Rd, lsb, width (no Rn)
    sub x8, x6, x4
    and x4, x8, x7              // lsb
    add x5, x5, 1               // width
    stp x4, x5, [sp, -16]!
    adr x0, t_s_bfc_op
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldp x4, x5, [sp], 16
    str x5, [sp, -16]!
    mov x0, x4
    bl sys.out_dec
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ret

.bf_sbfm:
    cmp x5, x7
    b.eq .bf_emit_asr
    cbnz x4, .bf_sbfm_gen
    cmp x5, 7
    b.eq .bf_emit_sxtb
    cmp x5, 15
    b.eq .bf_emit_sxth
    cmp x5, 31
    b.ne .bf_sbfm_gen
    cbz x24, .bf_sbfm_gen
    adr x0, t_s_sxtw_op
    b .bf_emit_extw
.bf_emit_sxtb:
    adr x0, t_s_sxtb_op
    b .bf_emit_extw
.bf_emit_sxth:
    adr x0, t_s_sxth_op
.bf_emit_extw:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 0                   // source is always Wn
    mov x2, 0
    bl out_reg
    b .ret
.bf_sbfm_gen:
    cmp x5, x4
    b.lt .bf_sbfiz
    adr x0, t_s_sbfx_op
    b .bf_emit_x
.bf_sbfiz:
    adr x0, t_s_sbfiz_op
    b .bf_emit_iz

.bf_ubfm:
    cmp x5, x7
    b.eq .bf_emit_lsr
    add x8, x5, 1
    cmp x8, x4
    b.eq .bf_emit_lsl
    cbnz x24, .bf_ubfm_gen      // uxtb/uxth aliases are 32-bit only
    cbnz x4, .bf_ubfm_gen
    cmp x5, 7
    b.eq .bf_emit_uxtb
    cmp x5, 15
    b.eq .bf_emit_uxth
.bf_ubfm_gen:
    cmp x5, x4
    b.lt .bf_ubfiz
    adr x0, t_s_ubfx_op
    b .bf_emit_x
.bf_ubfiz:
    adr x0, t_s_ubfiz_op
    b .bf_emit_iz
.bf_emit_uxtb:
    adr x0, t_s_uxtb_op
    b .bf_emit_extw
.bf_emit_uxth:
    adr x0, t_s_uxth_op
    b .bf_emit_extw

.bf_emit_lsl:
    adr x0, t_s_lsl_op
    sub x4, x7, x5              // shift = max - imms
    b .bf_emit_sh
.bf_emit_asr:
    adr x0, t_s_asr_op
    b .bf_emit_sh
.bf_emit_lsr:
    adr x0, t_s_lsr_op
.bf_emit_sh:
    str x4, [sp, -16]!
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ret

.bf_emit_x:
    // lsb = immr (x4), width = imms - immr + 1 (x5 - x4 + 1)
    sub x5, x5, x4
    add x5, x5, 1
    b .bf_emit_2imm
.bf_emit_iz:
    // lsb = (width - immr) % width, width = imms + 1
    sub x8, x6, x4
    and x4, x8, x7              // lsb
    add x5, x5, 1               // width
.bf_emit_2imm:
    stp x4, x5, [sp, -16]!
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldp x4, x5, [sp], 16
    str x5, [sp, -16]!
    mov x0, x4
    bl sys.out_dec
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ret

.not_bf:
    // Extract (extr / ror imm)
    movz x4, 0x7fa0, lsl 16
    and x5, x19, x4
    movz x6, 0x1380, lsl 16
    cmp x5, x6
    b.ne .not_ext
    // Architectural N == sf and o0 == 0 check
    lsr x4, x19, 22
    and x4, x4, 1
    cmp x4, x24
    b.ne .unknown
    lsr x25, x19, 10
    and x25, x25, 0x3f          // imms
    cbnz x24, .ext_ok
    cmp x25, 32
    b.ge .unknown
.ext_ok:
    cmp x22, x23
    b.ne .ext_full
    adr x0, t_s_ror_op
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x25
    bl sys.out_dec
    b .ret
.ext_full:
    adr x0, t_s_extr_op
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x25
    bl sys.out_dec
    b .ret

.not_ext:
    // Logical shifted register
    movz x4, 0x1f00, lsl 16
    and x5, x19, x4
    movz x6, 0x0a00, lsl 16
    cmp x5, x6
    b.ne .not_logr
    lsr x25, x19, 29
    and x25, x25, 3
    lsr x4, x19, 21
    and x4, x4, 1
    orr x25, x4, x25, lsl 1
    lsr x26, x19, 10
    and x26, x26, 0x3f // amt
    cbnz x24, .lr_amt_ok
    cmp x26, 32
    b.hs .unknown               // 32-bit logical shifted reg with imm6>=32 is unallocated
.lr_amt_ok:
    lsr x4, x19, 22
    and x4, x4, 3       // sh
    // mov reg alias: orr (idx=2), rn=31, sh=0, amt=0
    cmp x25, 2
    b.ne .lr_nm
    cmp x22, 31
    b.ne .lr_nm
    cbnz x4, .lr_nm
    cbnz x26, .lr_nm
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret
.lr_nm:
    // tst alias: ands (idx==6) with Rd==31
    cmp x25, 6
    b.ne .lr_chk_mvn
    cmp x21, 31
    b.ne .lr_3op
    str x4, [sp, -16]!
    adr x0, t_s_tst_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .lr_sh_tail
.lr_chk_mvn:
    // mvn alias: orn (idx==3) with Rn==31
    cmp x25, 3
    b.ne .lr_3op
    cmp x22, 31
    b.ne .lr_3op
    str x4, [sp, -16]!
    adr x0, t_s_mvn_sp
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .lr_sh_tail
.lr_3op:
    str x4, [sp, -16]!
    adr x5, t_lr_names
    ldr x0, [x5, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
.lr_sh_tail:
    ldr x4, [sp], 16
    orr x5, x4, x26
    cbz x5, .ret
    str x4, [sp, -16]!
    bl out_comma
    ldr x4, [sp], 16
    adr x5, t_sh_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_dec
    b .ret

.not_logr:
    // Add/Sub shifted or extended register
    movz x6, 0x0b00, lsl 16
    cmp x5, x6
    b.ne .not_asr
    lsr x25, x19, 29
    and x25, x25, 3
    tst x19, 1 << 21
    b.ne .d_as_ext
    lsr x26, x19, 10
    and x26, x26, 0x3f
    lsr x4, x19, 22
    and x4, x4, 3
    cmp x4, 3
    b.eq .unknown
    cbnz x24, .as_sh_ok
    cmp x26, 32
    b.hs .unknown
.as_sh_ok:
    str x4, [sp, -16]!
    // cmp/cmn alias: S==1 (x25 & 1) and Rd==31
    tst x25, 1
    b.eq .as_sh_chk_neg
    cmp x21, 31
    b.ne .as_sh_chk_neg
    adr x0, t_s_cmn_sp
    adr x1, t_s_cmp_sp
    tst x25, 2
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .as_sh_tail
.as_sh_chk_neg:
    // neg/negs alias: op==1 (x25 & 2) and Rn==31
    tst x25, 2
    b.eq .as_sh_3op
    cmp x22, 31
    b.ne .as_sh_3op
    adr x0, t_s_neg_sp
    adr x1, t_s_negs_sp
    tst x25, 1
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .as_sh_tail
.as_sh_3op:
    adr x5, t_as_names
    ldr x0, [x5, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
.as_sh_tail:
    ldr x4, [sp], 16
    orr x5, x4, x26
    cbz x5, .ret
    str x4, [sp, -16]!
    bl out_comma
    ldr x4, [sp], 16
    adr x5, t_sh_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_dec
    b .ret
.d_as_ext:
    lsr x4, x19, 22
    and x4, x4, 3
    cbnz x4, .unknown
    lsr x26, x19, 13
    and x26, x26, 7
    lsr x4, x19, 10
    and x4, x4, 7
    cmp x4, 4
    b.hi .unknown
    str x4, [sp, -16]!
    // cmp/cmn alias: S==1 (x25 & 1) and Rd==31
    tst x25, 1
    b.eq .ae_3op
    cmp x21, 31
    b.ne .ae_3op
    adr x0, t_s_cmn_sp
    adr x1, t_s_cmp_sp
    tst x25, 2
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 1
    bl out_reg
    b .ae_rm_part
.ae_3op:
    adr x5, t_as_names
    ldr x0, [x5, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    eor x2, x25, 1
    and x2, x2, 1
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 1
    bl out_reg
.ae_rm_part:
    bl out_comma
    mov x1, 0
    cmp x26, 3
    b.eq .ae_rm64
    cmp x26, 7
    b.ne .ae_rmw
.ae_rm64: mov x1, x24
.ae_rmw:
    mov x0, x23
    mov x2, 0
    bl out_reg
    // Preferred LSL / omitted extend when SP/WSP is involved and option == (sf ? 3 : 2)
    add x5, x24, 2              // uxtx(3) if sf==1 else uxtw(2)
    cmp x26, x5
    b.ne .ae_emit_ext
    // Is SP/WSP involved? Rn==31, or (S==0 && Rd==31)
    cmp x22, 31
    b.eq .ae_is_sp
    tst x25, 1
    b.ne .ae_emit_ext
    cmp x21, 31
    b.ne .ae_emit_ext
.ae_is_sp:
    ldr x4, [sp], 16
    cbz x4, .ret                // omit uxtx/uxtw when imm3==0
    str x4, [sp, -16]!
    adr x0, t_s_lsl_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ret
.ae_emit_ext:
    bl out_comma
    adr x5, t_ext_names
    ldr x0, [x5, x26, lsl 3]
    bl sys.out_cstr
    ldr x4, [sp], 16
    cbz x4, .ret
    mov w0, ' '
    str x4, [sp, -16]!
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ret

.not_asr:
    // ADC / SBC / NGC / NGCS
    movz x4, 0xfc00
    movk x4, 0x1fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x1a00, lsl 16
    cmp x5, x6
    b.ne .not_adc
    lsr x25, x19, 29
    and x25, x25, 3
    // ngc/ngcs alias: op==1 (x25 & 2) and Rn==31
    tst x25, 2
    b.eq .adc_3op
    cmp x22, 31
    b.ne .adc_3op
    adr x0, t_s_ngc_sp
    adr x1, t_s_ngcs_sp
    tst x25, 1
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret
.adc_3op:
    adr x4, t_adc_names
    ldr x0, [x4, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret

.not_adc:
    // CSEL / CSINC / CSINV / CSNEG + CSET / CSETM / CINC / CINV / CNEG aliases
    movz x4, 0x0800
    movk x4, 0x3fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x1a80, lsl 16
    cmp x5, x6
    b.ne .not_csel
    lsr x25, x19, 30
    and x25, x25, 1
    lsr x26, x19, 10
    and x26, x26, 1
    orr x25, x26, x25, lsl 1    // 0=csel, 1=csinc, 2=csinv, 3=csneg
    lsr x4, x19, 12
    and x4, x4, 15              // cond
    // Preferred aliases require x25 != 0, cond < 14, and Rn == Rm
    cbz x25, .csel_raw
    cmp x4, 14
    b.hs .csel_raw
    cmp x22, x23
    b.ne .csel_raw
    cmp x22, 31
    b.ne .csel_cinc
    // Rn == Rm == 31: cset (1) or csetm (2)
    cmp x25, 3
    b.eq .csel_raw
    adr x0, t_s_cset_sp
    adr x1, t_s_csetm_sp
    cmp x25, 2
    csel x0, x1, x0, eq
    str x4, [sp, -16]!
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldr x0, [sp], 16
    eor x0, x0, 1
    bl out_cond
    b .ret
.csel_cinc:
    // Rn == Rm != 31: cinc (1), cinv (2), cneg (3)
    adr x0, t_s_cinc_sp
    cmp x25, 1
    b.eq .csel_cinc_go
    adr x0, t_s_cinv_sp
    cmp x25, 2
    b.eq .csel_cinc_go
    adr x0, t_s_cneg_sp
.csel_cinc_go:
    str x4, [sp, -16]!
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    ldr x0, [sp], 16
    eor x0, x0, 1
    bl out_cond
    b .ret
.csel_raw:
    adr x4, t_csel_names
    ldr x0, [x4, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 12
    and x0, x0, 15
    bl out_cond
    b .ret

.not_csel:
    // Conditional compare (ccmn / ccmp, reg & imm)
    // Mask: 0x3fe00410 == 0x3a400000
    movz x4, 0x0410
    movk x4, 0x3fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x3a40, lsl 16
    cmp x5, x6
    b.ne .not_ccmp
    adr x0, t_s_ccmn_op
    adr x1, t_s_ccmp_op
    tst x19, 1 << 30
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    tst x19, 1 << 11
    b.ne .ccmp_dimm
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ccmp_tail
.ccmp_dimm:
    mov x0, x23
    bl sys.out_hex
.ccmp_tail:
    bl out_comma
    and x0, x19, 15
    bl sys.out_hex
    bl out_comma
    lsr x0, x19, 12
    and x0, x0, 15
    bl out_cond
    b .ret

.not_ccmp:
    // RMIF: (w & 0xffe07c10) == 0xba000400
    movz x4, 0x7c10
    movk x4, 0xffe0, lsl 16
    and x5, x19, x4
    movz x6, 0x0400
    movk x6, 0xba00, lsl 16
    cmp x5, x6
    b.ne .not_rmif
    adr x0, t_s_rmif_op
    bl sys.out_cstr
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 15
    and x0, x0, 0x3f
    bl sys.out_dec
    bl out_comma
    and x0, x19, 15
    bl sys.out_hex
    b .ret
.not_rmif:
    // SETF8 / SETF16: (w & 0xffffbc1f) == 0x3a00080d
    movz x4, 0xbc1f
    movk x4, 0xffff, lsl 16
    and x5, x19, x4
    movz x6, 0x080d
    movk x6, 0x3a00, lsl 16
    cmp x5, x6
    b.ne .not_setf
    adr x0, t_s_setf8_op
    adr x1, t_s_setf16_op
    tst x19, 1 << 14
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x22
    mov x1, 0
    mov x2, 0
    bl out_reg
    b .ret
.not_setf:
    // Data proc 2-source (udiv/sdiv/lsl/lsr/asr/ror)
    movz x4, 0x7fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x1ac0, lsl 16
    cmp x5, x6
    b.ne .not_dp2
    lsr x25, x19, 10
    and x25, x25, 0x3f
    adr x0, t_s_udiv_op
    cmp x25, 2
    b.eq .dp2_go
    adr x0, t_s_sdiv_op
    cmp x25, 3
    b.eq .dp2_go
    adr x0, t_s_lsl_op
    cmp x25, 8
    b.eq .dp2_go
    adr x0, t_s_lsr_op
    cmp x25, 9
    b.eq .dp2_go
    adr x0, t_s_asr_op
    cmp x25, 10
    b.eq .dp2_go
    adr x0, t_s_ror_op
    cmp x25, 11
    b.eq .dp2_go
    // pacga (opcode==12, sf==1)
    cmp x25, 12
    b.ne .dp2_chk_crc
    cbz x24, .unknown
    adr x0, t_s_pacga_op
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 1                   // Rm allows SP
    bl out_reg
    b .ret
.dp2_chk_crc:
    // crc32[c]{b,h,w,x}: opcode 16..23
    cmp x25, 16
    b.lt .unknown
    cmp x25, 23
    b.gt .unknown
    and x4, x25, 3              // sz
    cmp x4, 3
    cset x5, eq
    cmp x5, x24                 // sf must be 1 iff sz==3
    b.ne .unknown
    sub x4, x25, 16
    adr x5, t_crc_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, 0                   // Rd always W
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 0                   // Rn always W
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24                 // Rm is X for crc32[c]x, W otherwise
    mov x2, 0
    bl out_reg
    b .ret
.dp2_go:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret

.not_dp2:
    // Data proc 1-source: PAuth (0xdac1xxxx)
    lsr x4, x19, 16
    movz x5, 0xdac1
    cmp x4, x5
    b.ne .chk_dp1_std
    lsr x25, x19, 10
    and x25, x25, 0x3f          // opcode
    cmp x25, 8
    b.lt .dp1_pa2
    cmp x25, 18
    b.ge .unknown
    // 1-op PAuth (paciza..autdzb, xpaci, xpacd): require Rn == 31
    cmp x22, 31
    b.ne .unknown
    sub x4, x25, 8
    adr x5, t_pa1_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret
.dp1_pa2:
    // 2-op PAuth (pacia..autdb): Xd, Xn|sp
    adr x5, t_pa2_names
    ldr x0, [x5, x25, lsl 3]
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 1                   // Rn allows SP
    bl out_reg
    b .ret
.chk_dp1_std:
    // Data proc 1-source
    and x5, x19, 0x7fff0000
    movz x6, 0x5ac0, lsl 16
    cmp x5, x6
    b.ne .not_dp1
    lsr x25, x19, 10
    and x25, x25, 0x3f
    adr x0, t_s_rbit_op
    cmp x25, 0
    b.eq .dp1_go
    adr x0, t_s_rev16_op
    cmp x25, 1
    b.eq .dp1_go
    adr x0, t_s_clz_op
    cmp x25, 4
    b.eq .dp1_go
    adr x0, t_s_cls_op
    cmp x25, 5
    b.eq .dp1_go
    cmp x25, 3
    b.eq .dp1_rev
    cmp x25, 2
    b.ne .unknown
    adr x0, t_s_rev_op
    adr x1, t_s_rev32_op
    cmp x24, 0
    csel x0, x1, x0, ne
    b .dp1_go
.dp1_rev:
    cbz x24, .unknown
    adr x0, t_s_rev_op
.dp1_go:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret

.not_dp1:
    // Multiply 3-source (mul/mneg/madd/msub)
    movz x4, 0x7fe0, lsl 16
    and x5, x19, x4
    movz x6, 0x1b00, lsl 16
    cmp x5, x6
    b.ne .not_mul
    lsr x25, x19, 10
    and x25, x25, 31  // ra
    tst x19, 1 << 15
    b.ne .d_msub
    adr x0, t_s_madd_op
    adr x1, t_s_mul_op
    cmp x25, 31
    csel x0, x1, x0, eq
    b .mul_go
.d_msub:
    adr x0, t_s_msub_op
    adr x1, t_s_mneg_op
    cmp x25, 31
    csel x0, x1, x0, eq
.mul_go:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    cmp x25, 31
    b.eq .ret
    bl out_comma
    mov x0, x25
    mov x1, x24
    mov x2, 0
    bl out_reg
    b .ret

.not_mul:
    // Widening multiply: smull/umull/smnegl/umnegl/smaddl/umaddl/smsubl/umsubl
    // sf=1(31), op54=00(30:29), 11011(28:24), U(23), 01(22:21)
    movz x4, 0xff60, lsl 16
    and x5, x19, x4
    movz x6, 0x9b20, lsl 16
    cmp x5, x6
    b.ne .not_mull
    lsr x25, x19, 10
    and x25, x25, 31            // ra
    tst x19, 1 << 23
    cset x4, ne                 // U (0=signed, 1=unsigned)
    tst x19, 1 << 15
    cset x5, ne                 // o0 (0=add, 1=sub)
    orr x6, x5, x4, lsl 1       // idx 0..3: smaddl, smsubl, umaddl, umsubl
    cmp x25, 31
    b.eq .mull_short
    adr x7, t_maddl_names
    ldr x0, [x7, x6, lsl 3]
    b .mull_go
.mull_short:
    adr x7, t_mull_names
    ldr x0, [x7, x6, lsl 3]
.mull_go:
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 0
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, 0
    mov x2, 0
    bl out_reg
    cmp x25, 31
    b.eq .ret
    bl out_comma
    mov x0, x25
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret

.not_mull:
    // UMULH / SMULH
    movz x4, 0xfc00
    movk x4, 0xff60, lsl 16
    and x5, x19, x4
    movz x6, 0x7c00
    movk x6, 0x9b40, lsl 16
    cmp x5, x6
    b.ne .not_mulh
    adr x0, t_s_smulh_op
    adr x1, t_s_umulh_op
    tst x19, 1 << 23
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x22
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x23
    mov x1, 1
    mov x2, 0
    bl out_reg
    b .ret

.not_mulh:
    // Try FP & NEON (AdvSIMD) before integer loads/stores
    mov w0, w19
    mov x1, x20
    bl a64_simd.disasm_fp_simd
    cbnz x0, .ret

    // ---- 5. Loads & Stores ----
    // Literal LDR
    movz x4, 0x3f00, lsl 16
    and x5, x19, x4
    movz x6, 0x1800, lsl 16
    cmp x5, x6
    b.ne .not_lit
    lsr x25, x19, 30
    cmp x25, 3
    b.eq .lit_prfm
    adr x0, t_s_ldr_op
    adr x1, t_s_ldrsw_op
    cmp x25, 2
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov x0, x21
    cmp x25, 0
    cset x1, ne
    mov x2, 0
    bl out_reg
    b .lit_off
.lit_prfm:
    adr x0, t_s_prfm_op
    bl sys.out_cstr
    cmp x21, 24
    b.eq .lit_prfm_hex          // 'ir' (24) is only named on prfm (immediate), not literal
    mov x0, x21
    bl out_prfop
    b .lit_off
.lit_prfm_hex:
    mov x0, x21
    bl sys.out_hex
.lit_off:
    bl out_comma
    lsr x0, x19, 5
    and x0, x0, 0x7ffff
    mov x1, 19
    bl sign_ext
    add x0, x20, x0, lsl 2
    bl sys.out_hex
    b .ret

.not_lit:
    // Load/Store Pair
    movz x4, 0x3e00, lsl 16
    and x5, x19, x4
    movz x6, 0x2800, lsl 16
    cmp x5, x6
    b.ne .not_pair
    lsr x25, x19, 30            // opc
    lsr x26, x19, 23
    and x26, x26, 3 // mode
    tst x19, 1 << 22
    cset x4, ne                 // is_load
    cmp x25, 3
    b.eq .unknown
    cmp x25, 1
    b.ne .pr_mn
    cbz x4, .unknown
    cbz x26, .unknown
    adr x0, t_s_ldpsw_op
    b .pr_out_mn
.pr_mn:
    cbnz x26, .pr_norm
    adr x0, t_s_stnp_op
    adr x1, t_s_ldnp_op
    cmp x4, 0
    csel x0, x1, x0, ne
    b .pr_out_mn
.pr_norm:
    adr x0, t_s_stp_op
    adr x1, t_s_ldp_op
    cmp x4, 0
    csel x0, x1, x0, ne
.pr_out_mn:
    // Reject architecturally unpredictable load-pair (Rt == Rt2) and writeback (Rt/Rt2 == Rn && Rn != 31)
    lsr x5, x19, 10
    and x5, x5, 31              // Rt2
    cbz x4, .pr_chk_wb
    cmp x5, x21
    b.eq .unknown
.pr_chk_wb:
    cmp x26, 1
    b.eq .pr_wb_rn
    cmp x26, 3
    b.ne .pr_out_go
.pr_wb_rn:
    cmp x22, 31
    b.eq .pr_out_go
    cmp x21, x22
    b.eq .unknown
    cmp x5, x22
    b.eq .unknown
.pr_out_go:
    bl sys.out_cstr
    cmp x25, 0
    cset x24, ne                // r64
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    lsr x0, x19, 10
    and x0, x0, 31
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    lsr x0, x19, 15
    and x0, x0, 0x7f
    mov x1, 7
    bl sign_ext
    mov x4, 4
    mov x5, 8
    cmp x25, 2
    csel x4, x5, x4, eq
    mul x25, x0, x4             // signed offset
    cmp x26, 1
    b.eq .pr_post
    cbnz x25, .pr_emit_off
    cmp x26, 3
    b.ne .pr_nooff              // pre-index always prints ", 0"
.pr_emit_off:
    bl out_comma
    mov x0, x25
    bl sys.out_dec
.pr_nooff:
    mov w0, ']'
    bl sys.out_push_byte
    cmp x26, 3
    b.ne .ret
    mov w0, '!'
    bl sys.out_push_byte
    b .ret
.pr_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl out_comma
    mov x0, x25
    bl sys.out_dec
    b .ret

.not_pair:
    // LDAPR / LDAPRB / LDAPRH: (w & 0x3ffffc00) == 0x38bfc000
    mov x4, 0x3ffffc00
    and x6, x19, x4
    movz x7, 0xc000
    movk x7, 0x38bf, lsl 16
    cmp x6, x7
    b.ne .not_ldapr
    lsr x25, x19, 30
    cmp x25, 3
    cset x24, eq
    adr x0, t_s_ldapr_base
    bl sys.out_cstr
    cbnz x25, .ldapr_chk_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .ldapr_sp
.ldapr_chk_h:
    cmp x25, 1
    b.ne .ldapr_sp
    mov w0, 'h'
    bl sys.out_push_byte
.ldapr_sp:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.not_ldapr:
    // Single-register Load/Store (+ LDRAA/LDRAB + LSE LD<op>/ST<op>/SWP)
    movz x6, 0x3800, lsl 16
    cmp x5, x6
    b.ne .not_ls
    // Check LDRAA / LDRAB: (w & 0xff200400) == 0xf8200400
    movz x4, 0x0400
    movk x4, 0xff20, lsl 16
    and x6, x19, x4
    movz x7, 0x0400
    movk x7, 0xf820, lsl 16
    cmp x6, x7
    b.ne .chk_lse_mem
    // Check unpredictable writeback Rt == Rn && Rn != 31? (GNU objdump decodes it, let's decode!)
    adr x0, t_s_ldraa_op
    adr x1, t_s_ldrab_op
    tst x19, 1 << 23
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, 1
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    // simm10 = SignExtend(S:imm9, 10) * 8
    lsr x4, x19, 12
    and x4, x4, 0x1ff
    lsr x5, x19, 22
    and x5, x5, 1
    orr x0, x4, x5, lsl 9
    mov x1, 10
    bl sign_ext
    lsl x25, x0, 3
    cbnz x25, .ldra_emit_off
    tst x19, 1 << 11
    b.eq .ldra_nooff            // pre-index always prints ", 0"
.ldra_emit_off:
    bl out_comma
    mov x0, x25
    bl sys.out_dec
.ldra_nooff:
    mov w0, ']'
    bl sys.out_push_byte
    tst x19, 1 << 11
    b.eq .ret
    mov w0, '!'
    bl sys.out_push_byte
    b .ret

.chk_lse_mem:
    // LSE LD<op> / ST<op> / SWP: (w & 0x3b200c00) == 0x38200000
    movz x4, 0x0c00
    movk x4, 0x3b20, lsl 16
    and x6, x19, x4
    movz x7, 0x3820, lsl 16
    cmp x6, x7
    b.ne .chk_ls_std
    lsr x25, x19, 30            // size 0..3
    cmp x25, 3
    cset x24, eq                // r64
    tst x19, 1 << 23
    cset x4, ne                 // A
    tst x19, 1 << 22
    cset x5, ne                 // R
    tst x19, 1 << 15
    b.ne .d_lse_swp
    // LD<op> / ST<op>: opc = bits 14:12
    lsr x6, x19, 12
    and x6, x6, 7
    // Preferred ST<op> alias: A==0 && Rt==31
    cbnz x4, .d_lse_ldop
    cmp x21, 31
    b.ne .d_lse_ldop
    // ST<op>[l][b|h] Rs, [Rn]
    stp x4, x5, [sp, -16]!
    adr x7, t_stop_names
    ldr x0, [x7, x6, lsl 3]
    bl sys.out_cstr
    ldp x4, x5, [sp], 16
    cbz x5, .d_lse_st_sz
    mov w0, 'l'
    bl sys.out_push_byte
.d_lse_st_sz:
    cbnz x25, .d_lse_st_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .d_lse_st_ops
.d_lse_st_h:
    cmp x25, 1
    b.ne .d_lse_st_ops
    mov w0, 'h'
    bl sys.out_push_byte
.d_lse_st_ops:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret
.d_lse_swp:
    lsr x6, x19, 12
    and x6, x6, 7
    cbnz x6, .unknown           // swp requires bits 14:12 == 0
    stp x4, x5, [sp, -16]!
    adr x0, t_s_swp_base
    bl sys.out_cstr
    b .d_lse_ld_suf
.d_lse_ldop:
    stp x4, x5, [sp, -16]!
    adr x7, t_ldop_names
    ldr x0, [x7, x6, lsl 3]
    bl sys.out_cstr
.d_lse_ld_suf:
    ldp x4, x5, [sp], 16
    cbz x4, .d_lse_ld_l
    str x5, [sp, -16]!
    mov w0, 'a'
    bl sys.out_push_byte
    ldr x5, [sp], 16
.d_lse_ld_l:
    cbz x5, .d_lse_ld_sz
    mov w0, 'l'
    bl sys.out_push_byte
.d_lse_ld_sz:
    cbnz x25, .d_lse_ld_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .d_lse_ld_ops
.d_lse_ld_h:
    cmp x25, 1
    b.ne .d_lse_ld_ops
    mov w0, 'h'
    bl sys.out_push_byte
.d_lse_ld_ops:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.chk_ls_std:
    lsr x25, x19, 30            // sz
    lsr x26, x19, 22
    and x26, x26, 3 // opc
    // Select mnemonic + rt64
    mov x24, 0                  // rt64
    cbz x25, .ls0
    cmp x25, 1
    b.eq .ls1
    cmp x25, 2
    b.eq .ls2
    mov x24, 1
    adr x0, t_s_str_op
    cbz x26, .ls_mn
    adr x0, t_s_ldr_op
    cmp x26, 1
    b.eq .ls_mn
    cmp x26, 2
    b.ne .unknown
    // PRFM / PRFUM (size=3, opc=2)
    tst x19, 1 << 24
    b.ne .ls_prfm_uoff
    // PRFUM: bit21==0 && bits[11:10]==00
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    cbnz x5, .ls_prfm_chk_roff
    adr x0, t_s_prfum_op
    bl sys.out_cstr
    cmp x21, 24
    b.eq .prfum_hex
    mov x0, x21
    bl out_prfop
    b .prfum_mem
.prfum_hex:
    mov x0, x21
    bl sys.out_hex
.prfum_mem:
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    lsr x0, x19, 12
    and x0, x0, 0x1ff
    mov x1, 9
    bl sign_ext
    cbz x0, .ls_uend
    str x0, [sp, -16]!
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ls_uend
.ls_prfm_chk_roff:
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.ne .unknown
    // PRFM reg offset
    lsr x26, x19, 13
    and x26, x26, 7
    and x4, x26, 3
    cmp x4, 2
    b.lo .unknown
    adr x0, t_s_prfm_op
    bl sys.out_cstr
    mov x0, x21
    bl out_prfop
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x1, 0
    cmp x26, 3
    b.eq .lr_64
    cmp x26, 7
    b.ne .lr_w
    b .lr_64
.ls_prfm_uoff:
    adr x0, t_s_prfm_op
    bl sys.out_cstr
    mov x0, x21
    bl out_prfop
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    lsr x4, x19, 10
    and x4, x4, 0xfff
    lsl x4, x4, 3
    cbz x4, .ls_uend
    str x4, [sp, -16]!
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
    b .ls_uend
.ls0:
    adr x0, t_s_strb_op
    cbz x26, .ls_mn
    adr x0, t_s_ldrb_op
    cmp x26, 1
    b.eq .ls_mn
    adr x0, t_s_ldrsb_op
    cmp x26, 2
    cset x24, eq
    b .ls_mn
.ls1:
    adr x0, t_s_strh_op
    cbz x26, .ls_mn
    adr x0, t_s_ldrh_op
    cmp x26, 1
    b.eq .ls_mn
    adr x0, t_s_ldrsh_op
    cmp x26, 2
    cset x24, eq
    b .ls_mn
.ls2:
    adr x0, t_s_str_op
    cbz x26, .ls_mn
    adr x0, t_s_ldr_op
    cmp x26, 1
    b.eq .ls_mn
    cmp x26, 2
    b.ne .unknown
    mov x24, 1
    adr x0, t_s_ldrsw_op
.ls_mn:
    tst x19, 1 << 24
    b.ne .ls_uoff
    // Reg offset?
    movz x4, 0x0c00
    movk x4, 0x0020, lsl 16
    and x5, x19, x4
    movz x6, 0x0800
    movk x6, 0x0020, lsl 16
    cmp x5, x6
    b.eq .ls_roff
    // Unscaled (0) / post (1) / unprivileged ldtr/sttr (2) / pre (3)
    tst x19, 1 << 21
    b.ne .unknown
    lsr x26, x19, 10
    and x26, x26, 3
    cbz x26, .ls_mn_ur
    cmp x26, 2
    b.ne .ls_mn_go
    // Unprivileged (mode == 2): emit m[0], m[1], "tr", m[3..] (e.g. "ldrh " -> "ldtrh ")
    str x0, [sp, -16]!
    ldrb w0, [x0, 0]
    bl sys.out_push_byte
    ldr x1, [sp]
    ldrb w0, [x1, 1]
    bl sys.out_push_byte
    mov w0, 't'
    bl sys.out_push_byte
    mov w0, 'r'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    add x0, x0, 3
    b .ls_mn_go
.ls_mn_ur:
    // Unscaled (mode == 0): emit m[0], m[1], "ur", m[3..] (e.g. "ldrh " -> "ldurh ")
    str x0, [sp, -16]!
    ldrb w0, [x0, 0]
    bl sys.out_push_byte
    ldr x1, [sp]
    ldrb w0, [x1, 1]
    bl sys.out_push_byte
    mov w0, 'u'
    bl sys.out_push_byte
    mov w0, 'r'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    add x0, x0, 3
.ls_mn_go:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    lsr x0, x19, 12
    and x0, x0, 0x1ff
    mov x1, 9
    bl sign_ext
    mov x25, x0
    cmp x26, 1
    b.eq .ls_post
    cbnz x25, .ls_emit_off
    cmp x26, 3
    b.ne .ls_cl                 // pre-index always prints ", 0"
.ls_emit_off:
    bl out_comma
    mov x0, x25
    bl sys.out_dec
.ls_cl:
    mov w0, ']'
    bl sys.out_push_byte
    cmp x26, 3
    b.ne .ret
    mov w0, '!'
    bl sys.out_push_byte
    b .ret
.ls_post:
    mov w0, ']'
    bl sys.out_push_byte
    bl out_comma
    mov x0, x25
    bl sys.out_dec
    b .ret

.ls_uoff:
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    lsr x4, x19, 10
    and x4, x4, 0xfff
    lsl x4, x4, x25
    cbz x4, .ls_uend
    str x4, [sp, -16]!
    bl out_comma
    ldr x0, [sp], 16
    bl sys.out_hex
.ls_uend:
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.ls_roff:
    // ARMv8 register-offset option ([15:13]) must be 010(uxtw), 011(lsl), 110(sxtw), or 111(sxtx)
    lsr x26, x19, 13
    and x26, x26, 7
    and x4, x26, 3
    cmp x4, 2
    b.lo .unknown
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    bl out_comma
    mov x1, 0
    cmp x26, 3
    b.eq .lr_64
    cmp x26, 7
    b.ne .lr_w
.lr_64: mov x1, 1
.lr_w:
    mov x0, x23
    mov x2, 0
    bl out_reg
    tst x19, 1 << 12
    cset x4, ne                 // S
    cmp x26, 3
    b.ne .lr_ext
    cbz x4, .lr_end
    adr x0, t_s_lsl_sp
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_dec
    b .lr_end
.lr_ext:
    str x4, [sp, -16]!
    bl out_comma
    adr x5, t_ext_names
    ldr x0, [x5, x26, lsl 3]
    bl sys.out_cstr
    ldr x4, [sp], 16
    cbz x4, .lr_end
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x25
    bl sys.out_dec
.lr_end:
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.not_ls:
    // Exclusive / Load-Acquire / Store-Release (byte/half/word/dword + pair)
    movz x4, 0x3f00, lsl 16
    and x5, x19, x4
    movz x6, 0x0800, lsl 16
    cmp x5, x6
    b.ne .unknown
    lsr x25, x19, 30            // size: 0=b, 1=h, 2=w, 3=x
    cmp x25, 3
    cset x24, eq                // rt64
    tst x19, 1 << 23
    cset x4, ne                 // o2
    tst x19, 1 << 22
    cset x5, ne                 // L
    tst x19, 1 << 15
    cset x6, ne                 // o0
    tst x19, 1 << 21
    b.ne .ex_pair
    // Single-register exclusive/acquire/release requires Rt2 ([14:10]) == 31
    lsr x7, x19, 10
    and x7, x7, 31
    cmp x7, 31
    b.ne .unknown
    cbz x4, .ex_xr
    // ldar/stlr require o0 == 1 and Rs ([20:16] == x23) == 31
    cbz x6, .unknown
    cmp x23, 31
    b.ne .unknown
    adr x0, t_s_stlr_base
    adr x1, t_s_ldar_base
    cmp x5, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ex_suf_1r
.ex_xr:
    cbz x5, .ex_st
    // ldxr/ldaxr require Rs ([20:16] == x23) == 31
    cmp x23, 31
    b.ne .unknown
    adr x0, t_s_ldxr_base
    adr x1, t_s_ldaxr_base
    cmp x6, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
.ex_suf_1r:
    cmp x25, 0
    b.ne .ex_s1_chk_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .ex_s1_sp
.ex_s1_chk_h:
    cmp x25, 1
    b.ne .ex_s1_sp
    mov w0, 'h'
    bl sys.out_push_byte
.ex_s1_sp:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret
.ex_st:
    adr x0, t_s_stxr_base
    adr x1, t_s_stlxr_base
    cmp x6, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    cmp x25, 0
    b.ne .ex_st_chk_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .ex_st_sp
.ex_st_chk_h:
    cmp x25, 1
    b.ne .ex_st_sp
    mov w0, 'h'
    bl sys.out_push_byte
.ex_st_sp:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x23
    mov x1, 0
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.ex_pair:
    // o1 == 1: CAS (o2==1), CASP (o2==0 && size<2), or LDXP/STXP (o2==0 && size>=2)
    cbnz x4, .d_cas
    cmp x25, 2
    b.lt .d_casp
    lsr x26, x19, 10
    and x26, x26, 31            // Rt2
    cbz x5, .ex_stxp
    // ldxp / ldaxp require Rs == 31
    cmp x23, 31
    b.ne .unknown
    adr x0, t_s_ldxp_op
    adr x1, t_s_ldaxp_op
    cmp x6, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x26
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret
.d_cas:
    // CAS[A][L][B|H] Rs, Rt, [Rn]: Rt2([14:10]) must be 31
    lsr x7, x19, 10
    and x7, x7, 31
    cmp x7, 31
    b.ne .unknown
    stp x5, x6, [sp, -16]!
    adr x0, t_s_cas_base
    bl sys.out_cstr
    ldp x5, x6, [sp], 16
    cbz x5, .d_cas_l
    str x6, [sp, -16]!
    mov w0, 'a'
    bl sys.out_push_byte
    ldr x6, [sp], 16
.d_cas_l:
    cbz x6, .d_cas_sz
    mov w0, 'l'
    bl sys.out_push_byte
.d_cas_sz:
    cbnz x25, .d_cas_h
    mov w0, 'b'
    bl sys.out_push_byte
    b .d_cas_ops
.d_cas_h:
    cmp x25, 1
    b.ne .d_cas_ops
    mov w0, 'h'
    bl sys.out_push_byte
.d_cas_ops:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret
.d_casp:
    // CASP[A][L] Rs, Rs+1, Rt, Rt+1, [Rn]: Rt2==31, Rs even, Rt even
    lsr x7, x19, 10
    and x7, x7, 31
    cmp x7, 31
    b.ne .unknown
    tst x23, 1
    b.ne .unknown
    tst x21, 1
    b.ne .unknown
    cmp x25, 1
    cset x24, eq                // r64 = (size == 1)
    stp x5, x6, [sp, -16]!
    adr x0, t_s_casp_base
    bl sys.out_cstr
    ldp x5, x6, [sp], 16
    cbz x5, .d_casp_l
    str x6, [sp, -16]!
    mov w0, 'a'
    bl sys.out_push_byte
    ldr x6, [sp], 16
.d_casp_l:
    cbz x6, .d_casp_ops
    mov w0, 'l'
    bl sys.out_push_byte
.d_casp_ops:
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x23
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    add x0, x23, 1
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    add x0, x21, 1
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret
.ex_stxp:
    adr x0, t_s_stxp_op
    adr x1, t_s_stlxp_op
    cmp x6, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x23
    mov x1, 0
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x21
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov x0, x26
    mov x1, x24
    mov x2, 0
    bl out_reg
    bl out_comma
    mov w0, '['
    bl sys.out_push_byte
    mov x0, x22
    mov x1, 1
    mov x2, 1
    bl out_reg
    mov w0, ']'
    bl sys.out_push_byte
    b .ret

.unknown:
    adr x0, t_s_dword_sp
    bl sys.out_cstr
    mov x0, x19
    mov x1, 8
    bl sys.out_hex_pad
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// out_sysreg(x0=enc15, x1=is_msr)
out_sysreg:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    and x19, x0, 0x7fff
    mov x20, x1
    // Special case: 0x1828 is dbgdtrrx_el0 (mrs) / dbgdtrtx_el0 (msr)
    movz x4, 0x1828
    cmp x19, x4
    b.ne .tbl_search
    adr x0, .s_dtrrx
    adr x1, .s_dtrtx
    cmp x20, 0
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ret
.tbl_search:
    adr x20, a64_enc.a64_sys_tbl
.loop:
    ldr x1, [x20]
    cbz x1, .chk_dbg
    ldr x2, [x20, 8]
    cmp x2, x19
    b.eq .found
    add x20, x20, 16
    b .loop
.found:
    mov x0, x1
    bl sys.out_cstr
    b .ret

.chk_dbg:
    // Indexed debug regs: op0=2, op1=0, crn=0, op2 in 4..7 -> enc15 in 0x0004..0x007f with bit2=1
    tst x19, 0x7f80
    b.ne .chk_pmu
    tst x19, 4
    b.eq .raw
    and x4, x19, 3
    adr x5, .dbg_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    lsr x0, x19, 3
    and x0, x0, 15
    bl sys.out_dec
    adr x0, .s_el1
    bl sys.out_cstr
    b .ret

.chk_pmu:
    // Indexed PMU regs: pmevcntr0..30 (0x5f40..0x5f5e), pmevtyper0..30 (0x5f60..0x5f7e)
    movz x4, 0x5f40
    cmp x19, x4
    b.lt .raw
    movz x5, 0x5f5e
    cmp x19, x5
    b.gt .chk_pmt
    sub x20, x19, x4
    adr x0, .s_pmevcntr
    bl sys.out_cstr
    mov x0, x20
    bl sys.out_dec
    adr x0, .s_el0
    bl sys.out_cstr
    b .ret
.chk_pmt:
    movz x4, 0x5f60
    cmp x19, x4
    b.lt .raw
    movz x5, 0x5f7e
    cmp x19, x5
    b.gt .raw
    sub x20, x19, x4
    adr x0, .s_pmevtyper
    bl sys.out_cstr
    mov x0, x20
    bl sys.out_dec
    adr x0, .s_el0
    bl sys.out_cstr
    b .ret

.raw:
    // Generic s<op0>_<op1>_c<crn>_c<crm>_<op2>
    mov w0, 's'
    bl sys.out_push_byte
    lsr x0, x19, 14
    and x0, x0, 1
    add x0, x0, 2
    bl sys.out_dec
    mov w0, '_'
    bl sys.out_push_byte
    lsr x0, x19, 11
    and x0, x0, 7
    bl sys.out_dec
    adr x0, .s_uc
    bl sys.out_cstr
    lsr x0, x19, 7
    and x0, x0, 15
    bl sys.out_dec
    adr x0, .s_uc
    bl sys.out_cstr
    lsr x0, x19, 3
    and x0, x0, 15
    bl sys.out_dec
    mov w0, '_'
    bl sys.out_push_byte
    and x0, x19, 7
    bl sys.out_dec
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.s_dtrrx:     byte "dbgdtrrx_el0", 0
.s_dtrtx:     byte "dbgdtrtx_el0", 0
.s_dbgbvr:    byte "dbgbvr", 0
.s_dbgbcr:    byte "dbgbcr", 0
.s_dbgwvr:    byte "dbgwvr", 0
.s_dbgwcr:    byte "dbgwcr", 0
.s_pmevcntr:  byte "pmevcntr", 0
.s_pmevtyper: byte "pmevtyper", 0
.s_el1:       byte "_el1", 0
.s_el0:       byte "_el0", 0
.s_uc:        byte "_c", 0
align 8
.dbg_names:
    qword .s_dbgbvr, .s_dbgbcr, .s_dbgwvr, .s_dbgwcr

align 4
// is_movwide(x0=val, x1=sf) -> x0=1 if val is encodable as a single MOVZ or MOVN
is_movwide:
    mov x2, 0xffff
    cbnz x1, .mw64
    // 32-bit: check val and (~val & 0xffffffff)
    and x0, x0, 0xffffffff
    bic x3, x0, x2
    cbz x3, .yes
    bic x3, x0, x2, lsl 16
    cbz x3, .yes
    mvn w4, w0
    bic x3, x4, x2
    cbz x3, .yes
    bic x3, x4, x2, lsl 16
    cbz x3, .yes
    mov x0, 0
    ret
.mw64:
    bic x3, x0, x2
    cbz x3, .yes
    bic x3, x0, x2, lsl 16
    cbz x3, .yes
    bic x3, x0, x2, lsl 32
    cbz x3, .yes
    bic x3, x0, x2, lsl 48
    cbz x3, .yes
    mvn x4, x0
    bic x3, x4, x2
    cbz x3, .yes
    bic x3, x4, x2, lsl 16
    cbz x3, .yes
    bic x3, x4, x2, lsl 32
    cbz x3, .yes
    bic x3, x4, x2, lsl 48
    cbz x3, .yes
    mov x0, 0
    ret
.yes:
    mov x0, 1
    ret

align 4
// out_prfop(x0=op 0..31)
out_prfop:
    stp x29, x30, [sp, -16]!
    and x0, x0, 31
    adr x1, t_prfop_names
    ldr x2, [x1, x0, lsl 3]
    cbz x2, .prf_hex
    mov x0, x2
    bl sys.out_cstr
    ldp x29, x30, [sp], 16
    ret
.prf_hex:
    bl sys.out_hex
    ldp x29, x30, [sp], 16
    ret

align 4
// disasm_buffer(x0=code, x1=len)
disasm_buffer:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]

    mov x19, x0                 // code
    mov x20, x1                 // len
    ldr x21, [x28, sapphire.ST_ORG]
    ldr x22, [x28, sapphire.ST_DIS_SRC]

    cbz x22, .loop_start
    adr x0, t_s_hdr64
    bl sys.out_cstr
    cbz x21, .hdr_nl
    adr x0, t_s_org_sp
    bl sys.out_cstr
    mov x0, x21
    bl sys.out_hex
    mov w0, 10
    bl sys.out_push_byte
.hdr_nl:
    mov w0, 10
    bl sys.out_push_byte

.loop_start:
    mov x23, 0                  // off
.loop:
    add x4, x23, 4
    cmp x4, x20
    b.gt .tail
    ldr w24, [x19, x23]
    cbnz x22, .src_line
    add x0, x21, x23
    mov x1, 8
    bl sys.out_hex_pad
    adr x0, t_s_col2
    bl sys.out_cstr
    mov x0, x24
    mov x1, 8
    bl sys.out_hex_pad
    adr x0, t_s_sp3
    bl sys.out_cstr
    b .dec_one
.src_line:
    mov w0, 9
    bl sys.out_push_byte
.dec_one:
    mov w0, w24
    add x1, x21, x23
    bl disasm_one
    mov w0, 10
    bl sys.out_push_byte
    add x23, x23, 4
    b .loop

.tail:
    cmp x23, x20
    b.ge .done
    ldrb w24, [x19, x23]
    cbnz x22, .tsrc
    add x0, x21, x23
    mov x1, 8
    bl sys.out_hex_pad
    adr x0, t_s_col2
    bl sys.out_cstr
    mov x0, x24
    mov x1, 2
    bl sys.out_hex_pad
    adr x0, t_s_sp9
    bl sys.out_cstr
    b .tbyte
.tsrc:
    mov w0, 9
    bl sys.out_push_byte
.tbyte:
    adr x0, t_s_byte_sp
    bl sys.out_cstr
    mov x0, x24
    bl sys.out_hex
    mov w0, 10
    bl sys.out_push_byte
    add x23, x23, 1
    b .tail

.done:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

t_s_hdr64:   byte "bits 64\n", 0
t_s_org_sp:  byte "org ", 0
t_s_col2:    byte ":  ", 0
t_s_sp3:     byte "   ", 0
t_s_sp9:     byte "         ", 0
t_s_byte_sp: byte "byte ", 0
t_s_dword_sp: byte "dword 0x", 0
t_s_nop:     byte "nop", 0
t_s_yield:   byte "yield", 0
t_s_wfe:     byte "wfe", 0
t_s_wfi:     byte "wfi", 0
t_s_sev:     byte "sev", 0
t_s_sevl:    byte "sevl", 0
t_s_ret:     byte "ret", 0
t_s_eret:    byte "eret", 0
t_s_drps:    byte "drps", 0
t_s_isb:     byte "isb", 0
t_s_isb_sp:  byte "isb ", 0
t_s_clrex:   byte "clrex", 0
t_s_dmb_sp:  byte "dmb ", 0
t_s_dsb_sp:  byte "dsb ", 0
t_s_mrs_sp:  byte "mrs ", 0
t_s_msr_sp:  byte "msr ", 0
t_s_msr_spsel: byte "msr spsel, ", 0
t_s_msr_dset:  byte "msr daifset, ", 0
t_s_msr_dclr:  byte "msr daifclr, ", 0
t_s_svc_sp:  byte "svc ", 0
t_s_hvc_sp:  byte "hvc ", 0
t_s_smc_sp:  byte "smc ", 0
t_s_brk_sp:  byte "brk ", 0
t_s_hlt_sp:  byte "hlt ", 0
t_s_dcps1:   byte "dcps1", 0
t_s_dcps2:   byte "dcps2", 0
t_s_dcps3:   byte "dcps3", 0
t_bn_oshld:  byte "oshld", 0
t_bn_oshst:  byte "oshst", 0
t_bn_osh:    byte "osh", 0
t_bn_nshld:  byte "nshld", 0
t_bn_nshst:  byte "nshst", 0
t_bn_nsh:    byte "nsh", 0
t_bn_ishld:  byte "ishld", 0
t_bn_ishst:  byte "ishst", 0
t_bn_ish:    byte "ish", 0
t_bn_ld:     byte "ld", 0
t_bn_st:     byte "st", 0
t_bn_sy:     byte "sy", 0
align 8
t_bar_names:
    qword 0, t_bn_oshld, t_bn_oshst, t_bn_osh
    qword 0, t_bn_nshld, t_bn_nshst, t_bn_nsh
    qword 0, t_bn_ishld, t_bn_ishst, t_bn_ish
    qword 0, t_bn_ld, t_bn_st, t_bn_sy
t_s_br_sp:   byte "br ", 0
t_s_blr_sp:  byte "blr ", 0
t_s_ret_sp:  byte "ret ", 0
t_s_b_sp:    byte "b ", 0
t_s_bl_sp:   byte "bl ", 0
t_s_bdot:    byte "b.", 0
t_s_cbz_sp:  byte "cbz ", 0
t_s_cbnz_sp: byte "cbnz ", 0
t_s_tbz_sp:  byte "tbz ", 0
t_s_tbnz_sp: byte "tbnz ", 0
t_s_adr_sp:  byte "adr ", 0
t_s_adrp_sp: byte "adrp ", 0
t_s_mov_sp:  byte "mov ", 0
t_s_cmp_sp:  byte "cmp ", 0
t_s_cmn_sp:  byte "cmn ", 0
t_s_lsl_sp:  byte ", lsl ", 0
t_s_lsl_op:  byte "lsl ", 0
t_s_lsr_op:  byte "lsr ", 0
t_s_asr_op:  byte "asr ", 0
t_s_ror_op:  byte "ror ", 0
t_s_udiv_op: byte "udiv ", 0
t_s_sdiv_op: byte "sdiv ", 0
t_s_rbit_op: byte "rbit ", 0
t_s_rev16_op: byte "rev16 ", 0
t_s_rev32_op: byte "rev32 ", 0
t_s_rev_op:  byte "rev ", 0
t_s_clz_op:  byte "clz ", 0
t_s_cls_op:  byte "cls ", 0
t_s_mul_op:  byte "mul ", 0
t_s_mneg_op: byte "mneg ", 0
t_s_madd_op: byte "madd ", 0
t_s_msub_op: byte "msub ", 0
t_s_smulh_op: byte "smulh ", 0
t_s_umulh_op: byte "umulh ", 0
t_s_ldr_op:  byte "ldr ", 0
t_s_str_op:  byte "str ", 0
t_s_ldrb_op: byte "ldrb ", 0
t_s_strb_op: byte "strb ", 0
t_s_ldrh_op: byte "ldrh ", 0
t_s_strh_op: byte "strh ", 0
t_s_ldrsb_op: byte "ldrsb ", 0
t_s_ldrsh_op: byte "ldrsh ", 0
t_s_ldrsw_op: byte "ldrsw ", 0
t_s_ldp_op:  byte "ldp ", 0
t_s_stp_op:  byte "stp ", 0
t_s_ldnp_op: byte "ldnp ", 0
t_s_stnp_op: byte "stnp ", 0
t_s_ldpsw_op: byte "ldpsw ", 0
t_s_ldxr_op: byte "ldxr ", 0
t_s_ldaxr_op: byte "ldaxr ", 0
t_s_stxr_op: byte "stxr ", 0
t_s_stlxr_op: byte "stlxr ", 0
t_s_ldar_op: byte "ldar ", 0
t_s_stlr_op: byte "stlr ", 0

t_an0: byte "add ", 0
t_an1: byte "adds ", 0
t_an2: byte "sub ", 0
t_an3: byte "subs ", 0
align 8
t_as_names: qword t_an0, t_an1, t_an2, t_an3

t_li0: byte "and ", 0
t_li1: byte "orr ", 0
t_li2: byte "eor ", 0
t_li3: byte "ands ", 0
align 8
t_li_names: qword t_li0, t_li1, t_li2, t_li3

t_mw0: byte "movn ", 0
t_mw1: byte "movz ", 0
t_mw2: byte "movk ", 0
align 8
t_mw_names: qword t_mw0, t_mw0, t_mw1, t_mw2

t_lr0: byte "and ", 0
t_lr1: byte "bic ", 0
t_lr2: byte "orr ", 0
t_lr3: byte "orn ", 0
t_lr4: byte "eor ", 0
t_lr5: byte "eon ", 0
t_lr6: byte "ands ", 0
t_lr7: byte "bics ", 0
align 8
t_lr_names: qword t_lr0, t_lr1, t_lr2, t_lr3, t_lr4, t_lr5, t_lr6, t_lr7

t_ad0: byte "adc ", 0
t_ad1: byte "adcs ", 0
t_ad2: byte "sbc ", 0
t_ad3: byte "sbcs ", 0
align 8
t_adc_names: qword t_ad0, t_ad1, t_ad2, t_ad3

t_cs0: byte "csel ", 0
t_cs1: byte "csinc ", 0
t_cs2: byte "csinv ", 0
t_cs3: byte "csneg ", 0
align 8
t_csel_names: qword t_cs0, t_cs1, t_cs2, t_cs3

t_s_udf_sp:    byte "udf ", 0
t_s_ssbb:      byte "ssbb", 0
t_s_pssbb:     byte "pssbb", 0
t_s_tst_sp:    byte "tst ", 0
t_s_mvn_sp:    byte "mvn ", 0
t_s_neg_sp:    byte "neg ", 0
t_s_negs_sp:   byte "negs ", 0
t_s_ngc_sp:    byte "ngc ", 0
t_s_ngcs_sp:   byte "ngcs ", 0
t_s_cset_sp:   byte "cset ", 0
t_s_csetm_sp:  byte "csetm ", 0
t_s_cinc_sp:   byte "cinc ", 0
t_s_cinv_sp:   byte "cinv ", 0
t_s_cneg_sp:   byte "cneg ", 0
t_s_hint_sp:   byte "hint ", 0
t_s_clrex_sp:  byte "clrex ", 0
t_s_sys_sp:    byte "sys ", 0
t_s_sysl_sp:   byte "sysl ", 0
t_s_extr_op:   byte "extr ", 0
t_s_sbfx_op:   byte "sbfx ", 0
t_s_ubfx_op:   byte "ubfx ", 0
t_s_sbfiz_op:  byte "sbfiz ", 0
t_s_ubfiz_op:  byte "ubfiz ", 0
t_s_bfi_op:    byte "bfi ", 0
t_s_bfxil_op:  byte "bfxil ", 0
t_s_sxtb_op:   byte "sxtb ", 0
t_s_sxth_op:   byte "sxth ", 0
t_s_sxtw_op:   byte "sxtw ", 0
t_s_uxtb_op:   byte "uxtb ", 0
t_s_uxth_op:   byte "uxth ", 0
t_s_ccmn_op:   byte "ccmn ", 0
t_s_ccmp_op:   byte "ccmp ", 0
t_s_prfm_op:   byte "prfm ", 0
t_s_prfum_op:  byte "prfum ", 0
t_s_wfet_op:   byte "wfet ", 0
t_s_wfit_op:   byte "wfit ", 0
t_s_rmif_op:   byte "rmif ", 0
t_s_setf8_op:  byte "setf8 ", 0
t_s_setf16_op: byte "setf16 ", 0
t_s_ldxr_base:  byte "ldxr", 0
t_s_ldaxr_base: byte "ldaxr", 0
t_s_stxr_base:  byte "stxr", 0
t_s_stlxr_base: byte "stlxr", 0
t_s_ldar_base:  byte "ldar", 0
t_s_stlr_base:  byte "stlr", 0
t_s_ldxp_op:   byte "ldxp ", 0
t_s_ldaxp_op:  byte "ldaxp ", 0
t_s_stxp_op:   byte "stxp ", 0
t_s_stlxp_op:  byte "stlxp ", 0

t_mull0: byte "smull ", 0
t_mull1: byte "smnegl ", 0
t_mull2: byte "umull ", 0
t_mull3: byte "umnegl ", 0
align 8
t_mull_names: qword t_mull0, t_mull1, t_mull2, t_mull3

t_maddl0: byte "smaddl ", 0
t_maddl1: byte "smsubl ", 0
t_maddl2: byte "umaddl ", 0
t_maddl3: byte "umsubl ", 0
align 8
t_maddl_names: qword t_maddl0, t_maddl1, t_maddl2, t_maddl3

t_pf0:  byte "pldl1keep", 0
t_pf1:  byte "pldl1strm", 0
t_pf2:  byte "pldl2keep", 0
t_pf3:  byte "pldl2strm", 0
t_pf4:  byte "pldl3keep", 0
t_pf5:  byte "pldl3strm", 0
t_pf6:  byte "pldslckeep", 0
t_pf7:  byte "pldslcstrm", 0
t_pf8:  byte "plil1keep", 0
t_pf9:  byte "plil1strm", 0
t_pf10: byte "plil2keep", 0
t_pf11: byte "plil2strm", 0
t_pf12: byte "plil3keep", 0
t_pf13: byte "plil3strm", 0
t_pf14: byte "plislckeep", 0
t_pf15: byte "plislcstrm", 0
t_pf16: byte "pstl1keep", 0
t_pf17: byte "pstl1strm", 0
t_pf18: byte "pstl2keep", 0
t_pf19: byte "pstl2strm", 0
t_pf20: byte "pstl3keep", 0
t_pf21: byte "pstl3strm", 0
t_pf22: byte "pstslckeep", 0
t_pf23: byte "pstslcstrm", 0
t_pf24: byte "ir", 0
align 8
t_prfop_names:
    qword t_pf0, t_pf1, t_pf2, t_pf3, t_pf4, t_pf5, t_pf6, t_pf7
    qword t_pf8, t_pf9, t_pf10, t_pf11, t_pf12, t_pf13, t_pf14, t_pf15
    qword t_pf16, t_pf17, t_pf18, t_pf19, t_pf20, t_pf21, t_pf22, t_pf23
    qword t_pf24, 0, 0, 0, 0, 0, 0, 0

t_s_bfc_op:     byte "bfc ", 0
t_s_pacga_op:   byte "pacga ", 0
t_s_ldapr_base: byte "ldapr", 0
t_s_ldraa_op:   byte "ldraa ", 0
t_s_ldrab_op:   byte "ldrab ", 0
t_s_cas_base:   byte "cas", 0
t_s_casp_base:  byte "casp", 0
t_s_swp_base:   byte "swp", 0

t_ld0: byte "ldadd", 0
t_ld1: byte "ldclr", 0
t_ld2: byte "ldeor", 0
t_ld3: byte "ldset", 0
t_ld4: byte "ldsmax", 0
t_ld5: byte "ldsmin", 0
t_ld6: byte "ldumax", 0
t_ld7: byte "ldumin", 0
align 8
t_ldop_names: qword t_ld0, t_ld1, t_ld2, t_ld3, t_ld4, t_ld5, t_ld6, t_ld7

t_st0: byte "stadd", 0
t_st1: byte "stclr", 0
t_st2: byte "steor", 0
t_st3: byte "stset", 0
t_st4: byte "stsmax", 0
t_st5: byte "stsmin", 0
t_st6: byte "stumax", 0
t_st7: byte "stumin", 0
align 8
t_stop_names: qword t_st0, t_st1, t_st2, t_st3, t_st4, t_st5, t_st6, t_st7

t_crc0: byte "crc32b ", 0
t_crc1: byte "crc32h ", 0
t_crc2: byte "crc32w ", 0
t_crc3: byte "crc32x ", 0
t_crc4: byte "crc32cb ", 0
t_crc5: byte "crc32ch ", 0
t_crc6: byte "crc32cw ", 0
t_crc7: byte "crc32cx ", 0
align 8
t_crc_names: qword t_crc0, t_crc1, t_crc2, t_crc3, t_crc4, t_crc5, t_crc6, t_crc7

t_brz0: byte "braaz ", 0
t_brz1: byte "brabz ", 0
t_brz2: byte "blraaz ", 0
t_brz3: byte "blrabz ", 0
align 8
t_brz_names: qword t_brz0, t_brz1, t_brz2, t_brz3

t_bra0: byte "braa ", 0
t_bra1: byte "brab ", 0
t_bra2: byte "blraa ", 0
t_bra3: byte "blrab ", 0
align 8
t_bra_names: qword t_bra0, t_bra1, t_bra2, t_bra3

t_pa2_0: byte "pacia ", 0
t_pa2_1: byte "pacib ", 0
t_pa2_2: byte "pacda ", 0
t_pa2_3: byte "pacdb ", 0
t_pa2_4: byte "autia ", 0
t_pa2_5: byte "autib ", 0
t_pa2_6: byte "autda ", 0
t_pa2_7: byte "autdb ", 0
align 8
t_pa2_names: qword t_pa2_0, t_pa2_1, t_pa2_2, t_pa2_3, t_pa2_4, t_pa2_5, t_pa2_6, t_pa2_7

t_pa1_0: byte "paciza ", 0
t_pa1_1: byte "pacizb ", 0
t_pa1_2: byte "pacdza ", 0
t_pa1_3: byte "pacdzb ", 0
t_pa1_4: byte "autiza ", 0
t_pa1_5: byte "autizb ", 0
t_pa1_6: byte "autdza ", 0
t_pa1_7: byte "autdzb ", 0
t_pa1_8: byte "xpaci ", 0
t_pa1_9: byte "xpacd ", 0
align 8
t_pa1_names:
    qword t_pa1_0, t_pa1_1, t_pa1_2, t_pa1_3, t_pa1_4
    qword t_pa1_5, t_pa1_6, t_pa1_7, t_pa1_8, t_pa1_9

t_pf_xpaclri:   byte "xpaclri", 0
t_pf_pacia1716: byte "pacia1716", 0
t_pf_pacib1716: byte "pacib1716", 0
t_pf_autia1716: byte "autia1716", 0
t_pf_autib1716: byte "autib1716", 0
t_pf_paciaz:    byte "paciaz", 0
t_pf_paciasp:   byte "paciasp", 0
t_pf_pacibz:    byte "pacibz", 0
t_pf_pacibsp:   byte "pacibsp", 0
t_pf_autiaz:    byte "autiaz", 0
t_pf_autiasp:   byte "autiasp", 0
t_pf_autibz:    byte "autibz", 0
t_pf_autibsp:   byte "autibsp", 0
t_pf_retaa:     byte "retaa", 0
t_pf_retab:     byte "retab", 0
t_pf_eretaa:    byte "eretaa", 0
t_pf_eretab:    byte "eretab", 0
t_pf_bti_r:     byte "bti r", 0
t_pf_bti_c:     byte "bti c", 0
t_pf_bti_j:     byte "bti j", 0
t_pf_bti_jc:    byte "bti jc", 0
t_pf_sb:        byte "sb", 0
t_pf_csdb:      byte "csdb", 0
t_pf_esb:       byte "esb", 0
t_pf_psb:       byte "psb csync", 0
t_pf_tsb:       byte "tsb csync", 0
t_pf_dgh:       byte "dgh", 0
t_pf_cfinv:     byte "cfinv", 0
t_pf_axflag:    byte "axflag", 0
t_pf_xaflag:    byte "xaflag", 0
align 8
t_pauth_fixed_tbl:
    qword 0xd50320ff, t_pf_xpaclri
    qword 0xd503211f, t_pf_pacia1716
    qword 0xd503215f, t_pf_pacib1716
    qword 0xd503219f, t_pf_autia1716
    qword 0xd50321df, t_pf_autib1716
    qword 0xd503231f, t_pf_paciaz
    qword 0xd503233f, t_pf_paciasp
    qword 0xd503235f, t_pf_pacibz
    qword 0xd503237f, t_pf_pacibsp
    qword 0xd503239f, t_pf_autiaz
    qword 0xd50323bf, t_pf_autiasp
    qword 0xd50323df, t_pf_autibz
    qword 0xd50323ff, t_pf_autibsp
    qword 0xd65f0bff, t_pf_retaa
    qword 0xd65f0fff, t_pf_retab
    qword 0xd69f0bff, t_pf_eretaa
    qword 0xd69f0fff, t_pf_eretab
    qword 0xd503241f, t_pf_bti_r
    qword 0xd503245f, t_pf_bti_c
    qword 0xd503249f, t_pf_bti_j
    qword 0xd50324df, t_pf_bti_jc
    qword 0xd50330ff, t_pf_sb
    qword 0xd503229f, t_pf_csdb
    qword 0xd503221f, t_pf_esb
    qword 0xd503223f, t_pf_psb
    qword 0xd503225f, t_pf_tsb
    qword 0xd50320df, t_pf_dgh
    qword 0xd500401f, t_pf_cfinv
    qword 0xd500405f, t_pf_axflag
    qword 0xd500403f, t_pf_xaflag
    qword 0, 0
