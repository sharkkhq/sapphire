// AArch64 (ARMv8-A A64) Assembler Backend (written in AArch64 assembly)

// Register classes
RCLS_NONE = 0
RCLS_X    = 1
RCLS_W    = 2
RCLS_SP   = 3
RCLS_WSP  = 4
RCLS_SYS  = 5
RCLS_B    = 6
RCLS_H    = 7
RCLS_S    = 8
RCLS_D    = 9
RCLS_Q    = 10
RCLS_V    = 11

// Vector arrangements
ARR_NONE = 0
ARR_8B   = 1
ARR_16B  = 2
ARR_4H   = 3
ARR_8H   = 4
ARR_2S   = 5
ARR_4S   = 6
ARR_1D   = 7
ARR_2D   = 8
ARR_2H   = 9
ARR_1Q   = 10

// Operand kinds
AOP_NONE    = 0
AOP_REG     = 1
AOP_IMM     = 2
AOP_MEM     = 3
AOP_MOD     = 4
AOP_COND    = 5
AOP_BARRIER = 6
AOP_FIMM    = 7
AOP_VLIST   = 8

// Mem modes
AMEM_OFF      = 0
AMEM_PRE      = 1
AMEM_POST     = 2
AMEM_REG      = 3
AMEM_POST_REG = 4

// Shift/extend mod kinds
AMOD_NONE = 0
AMOD_LSL  = 1
AMOD_LSR  = 2
AMOD_ASR  = 3
AMOD_ROR  = 4
AMOD_UXTB = 5
AMOD_UXTH = 6
AMOD_UXTW = 7
AMOD_UXTX = 8
AMOD_SXTB = 9
AMOD_SXTH = 10
AMOD_SXTW = 11
AMOD_SXTX = 12
AMOD_MSL  = 13

// A64Op layout (72 bytes)
AO_KIND = 0
AO_LINE = 8
AO_A    = 16
AO_B    = 24
AO_C    = 32
AO_D    = 40
AO_E    = 48
AO_F    = 56
AO_G    = 64
AO_SIZE = 72

// A64Insn layout (392 bytes)
AI_MNEM = 0
AI_FILE = 8
AI_LINE = 16
AI_NOPS = 24
AI_OPS  = 32
AI_SIZE = 392

align 4
// ---- Register & Keyword Helpers ----

// parse_reg(x0=name) -> x0=cls (0 if not reg), x1=num
parse_reg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0

    adr x1, .r_sp
    bl sys.strcaseeq
    cbnz x0, .ret_sp
    mov x0, x19
    adr x1, .r_wsp
    bl sys.strcaseeq
    cbnz x0, .ret_wsp
    mov x0, x19
    adr x1, .r_xzr
    bl sys.strcaseeq
    cbnz x0, .ret_xzr
    mov x0, x19
    adr x1, .r_wzr
    bl sys.strcaseeq
    cbnz x0, .ret_wzr
    mov x0, x19
    adr x1, .r_lr
    bl sys.strcaseeq
    cbnz x0, .ret_lr
    mov x0, x19
    adr x1, .r_fp
    bl sys.strcaseeq
    cbnz x0, .ret_fp

    ldrb w2, [x19]
    orr w2, w2, 32
    cmp w2, 'x'
    b.eq .is_xw
    cmp w2, 'w'
    b.eq .is_xw
    // Check FP/NEON register prefix: b/h/s/d/q/v (0..31)
    mov x7, RCLS_B
    cmp w2, 'b'
    b.eq .is_fpv
    mov x7, RCLS_H
    cmp w2, 'h'
    b.eq .is_fpv
    mov x7, RCLS_S
    cmp w2, 's'
    b.eq .is_fpv
    mov x7, RCLS_D
    cmp w2, 'd'
    b.eq .is_fpv
    mov x7, RCLS_Q
    cmp w2, 'q'
    b.eq .is_fpv
    mov x7, RCLS_V
    cmp w2, 'v'
    b.ne .none
.is_fpv:
    ldrb w3, [x19, 1]
    cmp w3, '0'
    b.lt .none
    cmp w3, '9'
    b.gt .none
    cmp w3, '0'
    b.ne .fpv_num
    ldrb w4, [x19, 2]
    cbnz w4, .none
.fpv_num:
    mov x4, 0
    add x5, x19, 1
.fpv_lp:
    ldrb w3, [x5], 1
    cbz w3, .fpv_done
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .none
    mov x6, 10
    madd x4, x4, x6, x3
    cmp x4, 31
    b.gt .none
    b .fpv_lp
.fpv_done:
    mov x0, x7
    mov x1, x4
    b .ret
.is_xw:
    ldrb w3, [x19, 1]
    cmp w3, '0'
    b.lt .none
    cmp w3, '9'
    b.gt .none
    cmp w3, '0'
    b.ne .parse_num
    ldrb w4, [x19, 2]
    cbnz w4, .none
.parse_num:
    mov x4, 0                   // val
    add x5, x19, 1
.nloop:
    ldrb w3, [x5], 1
    cbz w3, .ndone
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .none
    mov x6, 10
    madd x4, x4, x6, x3
    cmp x4, 30
    b.gt .none
    b .nloop
.ndone:
    cmp w2, 'x'
    mov x0, RCLS_X
    mov x6, RCLS_W
    csel x0, x0, x6, eq
    mov x1, x4
    b .ret

.ret_sp:  mov x0, RCLS_SP
    mov x1, 31
    b .ret
.ret_wsp: mov x0, RCLS_WSP
    mov x1, 31
    b .ret
.ret_xzr: mov x0, RCLS_X
    mov x1, 31
    b .ret
.ret_wzr: mov x0, RCLS_W
    mov x1, 31
    b .ret
.ret_lr:  mov x0, RCLS_X
    mov x1, 30
    b .ret
.ret_fp:  mov x0, RCLS_X
    mov x1, 29
    b .ret
.none:    mov x0, 0
    mov x1, 0
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.r_sp:  byte "sp", 0
.r_wsp: byte "wsp", 0
.r_xzr: byte "xzr", 0
.r_wzr: byte "wzr", 0
.r_lr:  byte "lr", 0
.r_fp:  byte "fp", 0

align 4
// is_reg(x0=name) -> x0=1/0
is_reg:
    stp x29, x30, [sp, -16]!
    bl parse_reg
    cmp x0, 0
    cset x0, ne
    ldp x29, x30, [sp], 16
    ret

// parse_cond(x0=s) -> x0=0..15 or -1
parse_cond:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, .cond_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.strcaseeq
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

.c_eq: byte "eq", 0
.c_ne: byte "ne", 0
.c_cs: byte "cs", 0
.c_hs: byte "hs", 0
.c_cc: byte "cc", 0
.c_lo: byte "lo", 0
.c_mi: byte "mi", 0
.c_pl: byte "pl", 0
.c_vs: byte "vs", 0
.c_vc: byte "vc", 0
.c_hi: byte "hi", 0
.c_ls: byte "ls", 0
.c_ge: byte "ge", 0
.c_lt: byte "lt", 0
.c_gt: byte "gt", 0
.c_le: byte "le", 0
.c_al: byte "al", 0
.c_nv: byte "nv", 0
align 8
.cond_tbl:
    qword .c_eq, 0, .c_ne, 1, .c_cs, 2, .c_hs, 2, .c_cc, 3, .c_lo, 3
    qword .c_mi, 4, .c_pl, 5, .c_vs, 6, .c_vc, 7, .c_hi, 8, .c_ls, 9
    qword .c_ge, 10, .c_lt, 11, .c_gt, 12, .c_le, 13, .c_al, 14, .c_nv, 15, 0, 0

align 4
// parse_mod(x0=s) -> x0=AMOD_*
parse_mod:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do native
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, .mod_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.strcaseeq
                if res ~= 0 then
                    ldr x0, [x20, 8]
                    goto .ret
                end
                tbl = tbl + 16
                entry = mem64[tbl]
            until entry == 0
        end
        mov x0, 0
    .ret:
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.m_lsl:  byte "lsl", 0
.m_lsr:  byte "lsr", 0
.m_asr:  byte "asr", 0
.m_ror:  byte "ror", 0
.m_uxtb: byte "uxtb", 0
.m_uxth: byte "uxth", 0
.m_uxtw: byte "uxtw", 0
.m_uxtx: byte "uxtx", 0
.m_sxtb: byte "sxtb", 0
.m_sxth: byte "sxth", 0
.m_sxtw: byte "sxtw", 0
.m_sxtx: byte "sxtx", 0
.m_msl:  byte "msl", 0
align 8
.mod_tbl:
    qword .m_lsl, AMOD_LSL, .m_lsr, AMOD_LSR, .m_asr, AMOD_ASR, .m_ror, AMOD_ROR
    qword .m_uxtb, AMOD_UXTB, .m_uxth, AMOD_UXTH, .m_uxtw, AMOD_UXTW, .m_uxtx, AMOD_UXTX
    qword .m_sxtb, AMOD_SXTB, .m_sxth, AMOD_SXTH, .m_sxtw, AMOD_SXTW, .m_sxtx, AMOD_SXTX
    qword .m_msl, AMOD_MSL, 0, 0

align 4
// parse_u_dec(x0=p, x1=max_val) -> x0=val or -1, x1=end_ptr (parses 1-2 decimal digits, no leading zero if >0)
parse_u_dec:
    ldrb w2, [x0]
    sub w3, w2, '0'
    cmp w3, 9
    b.hi .bad
    mov x4, x3
    add x5, x0, 1
    ldrb w6, [x5]
    sub w7, w6, '0'
    cmp w7, 9
    b.hi .one
    // Reject leading zero like "01"
    cbz x4, .bad
    mov x8, 10
    madd x4, x4, x8, x7
    add x5, x5, 1
.one:
    cmp x4, x1
    b.hi .bad
    mov x0, x4
    mov x1, x5
    ret
.bad:
    mov x0, -1
    mov x1, x0
    ret

align 4
// match_prefix_ci(x0=s, x1=prefix_lower) -> x0=ptr_after_prefix or 0
match_prefix_ci:
    ldrb w2, [x1]
    cbz w2, .ok
    ldrb w3, [x0]
    cmp w3, 'A'
    b.lt .cmp
    cmp w3, 'Z'
    b.gt .cmp
    add w3, w3, 32
.cmp:
    cmp w3, w2
    b.ne .no
    add x0, x0, 1
    add x1, x1, 1
    b match_prefix_ci
.ok:
    ret
.no:
    mov x0, 0
    ret

align 4
// parse_sysreg(x0=s) -> x0=ok(1/0), x1=enc15
parse_sysreg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    adr x20, a64_sys_tbl
.loop:
    ldr x1, [x20]
    cbz x1, .try_indexed
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .found
    add x20, x20, 16
    b .loop
.found:
    mov x0, 1
    ldr x1, [x20, 8]
    b .ret

.try_indexed:
    // Indexed debug regs: dbgbvr<n>_el1, dbgbcr<n>_el1, dbgwvr<n>_el1, dbgwcr<n>_el1 (n=0..15)
    adr x20, .dbg_pfx_tbl
.dbg_loop:
    ldr x1, [x20]
    cbz x1, .try_pmu
    mov x0, x19
    bl match_prefix_ci
    cbz x0, .dbg_next
    mov x1, 15
    bl parse_u_dec
    cmp x0, 0
    b.lt .dbg_next
    mov x21, x0                 // n (0..15)
    mov x0, x1
    adr x1, .sfx_el1
    bl sys.strcaseeq
    cbz x0, .dbg_next
    ldr x2, [x20, 8]            // op2 (4..7)
    orr x1, x2, x21, lsl 3      // op0=2, op1=0, crn=0, crm=n, op2
    mov x0, 1
    b .ret
.dbg_next:
    add x20, x20, 16
    b .dbg_loop

.try_pmu:
    // Indexed PMU regs: pmevcntr<n>_el0 (0..30), pmevtyper<n>_el0 (0..30)
    mov x0, x19
    adr x1, .pfx_pmevcntr
    bl match_prefix_ci
    cbz x0, .try_pmtyper
    mov x1, 30
    bl parse_u_dec
    cmp x0, 0
    b.lt .try_generic
    mov x21, x0
    mov x0, x1
    adr x1, .sfx_el0
    bl sys.strcaseeq
    cbz x0, .try_generic
    movz x1, 0x5f40
    add x1, x1, x21
    mov x0, 1
    b .ret
.try_pmtyper:
    mov x0, x19
    adr x1, .pfx_pmevtyper
    bl match_prefix_ci
    cbz x0, .try_generic
    mov x1, 30
    bl parse_u_dec
    cmp x0, 0
    b.lt .try_generic
    mov x21, x0
    mov x0, x1
    adr x1, .sfx_el0
    bl sys.strcaseeq
    cbz x0, .try_generic
    movz x1, 0x5f60
    add x1, x1, x21
    mov x0, 1
    b .ret

.try_generic:
    // Generic S<op0>_<op1>_C<n>_C<m>_<op2> (op0 in 2..3, op1 in 0..7, crn/crm in 0..15, op2 in 0..7)
    ldrb w2, [x19]
    orr w2, w2, 0x20
    cmp w2, 's'
    b.ne .none
    ldrb w2, [x19, 1]
    sub w2, w2, '2'
    cmp w2, 1
    b.hi .none
    mov x20, x2                 // op0 - 2 (0..1)
    ldrb w2, [x19, 2]
    cmp w2, '_'
    b.ne .none
    ldrb w2, [x19, 3]
    sub w2, w2, '0'
    cmp w2, 7
    b.hi .none
    mov x21, x2                 // op1 (0..7)
    ldrb w2, [x19, 4]
    cmp w2, '_'
    b.ne .none
    ldrb w2, [x19, 5]
    orr w2, w2, 0x20
    cmp w2, 'c'
    b.ne .none
    add x0, x19, 6
    mov x1, 15
    bl parse_u_dec
    cmp x0, 0
    b.lt .none
    lsl x20, x20, 14
    orr x20, x20, x21, lsl 11
    orr x20, x20, x0, lsl 7     // crn
    mov x22, x1                 // ptr after crn
    ldrb w2, [x22]
    cmp w2, '_'
    b.ne .none
    ldrb w2, [x22, 1]
    orr w2, w2, 0x20
    cmp w2, 'c'
    b.ne .none
    add x0, x22, 2
    mov x1, 15
    bl parse_u_dec
    cmp x0, 0
    b.lt .none
    orr x20, x20, x0, lsl 3     // crm
    mov x22, x1                 // ptr after crm
    ldrb w2, [x22]
    cmp w2, '_'
    b.ne .none
    ldrb w2, [x22, 1]
    sub w2, w2, '0'
    cmp w2, 7
    b.hi .none
    ldrb w3, [x22, 2]
    cbnz w3, .none
    orr x1, x20, x2             // op2
    mov x0, 1
    b .ret

.none:
    mov x0, 0
    mov x1, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

.pfx_dbgbvr:    byte "dbgbvr", 0
.pfx_dbgbcr:    byte "dbgbcr", 0
.pfx_dbgwvr:    byte "dbgwvr", 0
.pfx_dbgwcr:    byte "dbgwcr", 0
.pfx_pmevcntr:  byte "pmevcntr", 0
.pfx_pmevtyper: byte "pmevtyper", 0
.sfx_el1:       byte "_el1", 0
.sfx_el0:       byte "_el0", 0
align 8
.dbg_pfx_tbl:
    qword .pfx_dbgbvr, 4
    qword .pfx_dbgbcr, 5
    qword .pfx_dbgwvr, 6
    qword .pfx_dbgwcr, 7
    qword 0, 0

align 8
a64_sys_tbl:
    qword .sr_nzcv,         0x5a10
    qword .sr_daif,         0x5a11
    qword .sr_cur,          0x4212
    qword .sr_spsel,        0x4210
    qword .sr_fpcr,         0x5a20
    qword .sr_fpsr,         0x5a21
    qword .sr_elr1,         0x4201
    qword .sr_elr2,         0x6201
    qword .sr_elr3,         0x7201
    qword .sr_spsr1,        0x4200
    qword .sr_spsr2,        0x6200
    qword .sr_spsr3,        0x7200
    qword .sr_sp0,          0x4208
    qword .sr_sp1,          0x6208
    qword .sr_sp2,          0x7208
    qword .sr_sctlr1,       0x4080
    qword .sr_sctlr2,       0x6080
    qword .sr_sctlr3,       0x7080
    qword .sr_ttbr0,        0x4100
    qword .sr_ttbr1,        0x4101
    qword .sr_ttbr0_2,      0x6100
    qword .sr_ttbr1_2,      0x6101
    qword .sr_ttbr0_3,      0x7100
    qword .sr_tcr1,         0x4102
    qword .sr_tcr2,         0x6102
    qword .sr_tcr3,         0x7102
    qword .sr_mair1,        0x4510
    qword .sr_mair2,        0x6510
    qword .sr_mair3,        0x7510
    qword .sr_esr1,         0x4290
    qword .sr_esr2,         0x6290
    qword .sr_esr3,         0x7290
    qword .sr_far1,         0x4300
    qword .sr_far2,         0x6300
    qword .sr_far3,         0x7300
    qword .sr_vbar1,        0x4600
    qword .sr_vbar2,        0x6600
    qword .sr_vbar3,        0x7600
    qword .sr_hcr2,         0x6088
    qword .sr_mdcr2,        0x6089
    qword .sr_mdcr3,        0x7099
    qword .sr_scr3,         0x7088
    qword .sr_midr1,        0x4000
    qword .sr_mpidr1,       0x4005
    qword .sr_revidr1,      0x4006
    qword .sr_ctr0,         0x5801
    qword .sr_tpidr0,       0x5e82
    qword .sr_tpidr1,       0x4684
    qword .sr_tpidr2,       0x6682
    qword .sr_tpidr3,       0x7682
    qword .sr_tpidrro0,     0x5e83
    qword .sr_cntfrq,       0x5f00
    qword .sr_cntpct,       0x5f01
    qword .sr_cntvct,       0x5f02
    qword .sr_mdscr1,       0x0012
    qword .sr_oslar1,       0x0084
    qword .sr_oslsr1,       0x008c
    qword .sr_osdlr1,       0x009c
    qword .sr_mdccsr0,      0x1808
    qword .sr_dbgdtr0,      0x1820
    qword .sr_dbgdtrrx0,    0x1828
    qword .sr_dbgdtrtx0,    0x1828
    qword .sr_dbgprcr1,     0x00a4
    qword .sr_dbgclaimset1, 0x03c6
    qword .sr_dbgclaimclr1, 0x03ce
    qword .sr_dbgauthstat1, 0x03f6
    qword .sr_id_dfr0,      0x4028
    qword .sr_id_dfr1,      0x4029
    qword .sr_id_pfr0,      0x4020
    qword .sr_id_pfr1,      0x4021
    qword .sr_id_isar0,     0x4030
    qword .sr_id_isar1,     0x4031
    qword .sr_id_isar2,     0x4032
    qword .sr_id_mmfr0,     0x4038
    qword .sr_id_mmfr1,     0x4039
    qword .sr_id_mmfr2,     0x403a
    qword .sr_pmcr0,        0x5ce0
    qword .sr_pmcntenset0,  0x5ce1
    qword .sr_pmcntenclr0,  0x5ce2
    qword .sr_pmccntr0,     0x5ce8
    qword .sr_pmselr0,      0x5ce5
    qword .sr_pmxevcntr0,   0x5cea
    qword .sr_pmxevtyper0,  0x5ce9
    qword .sr_pmuserenr0,   0x5cf0
    qword .sr_pmovsclr0,    0x5ce3
    qword .sr_pmovsset0,    0x5cf3
    qword 0, 0
.sr_nzcv:          byte "nzcv", 0
.sr_daif:          byte "daif", 0
.sr_cur:           byte "currentel", 0
.sr_spsel:         byte "spsel", 0
.sr_fpcr:          byte "fpcr", 0
.sr_fpsr:          byte "fpsr", 0
.sr_elr1:          byte "elr_el1", 0
.sr_elr2:          byte "elr_el2", 0
.sr_elr3:          byte "elr_el3", 0
.sr_spsr1:         byte "spsr_el1", 0
.sr_spsr2:         byte "spsr_el2", 0
.sr_spsr3:         byte "spsr_el3", 0
.sr_sp0:           byte "sp_el0", 0
.sr_sp1:           byte "sp_el1", 0
.sr_sp2:           byte "sp_el2", 0
.sr_sctlr1:        byte "sctlr_el1", 0
.sr_sctlr2:        byte "sctlr_el2", 0
.sr_sctlr3:        byte "sctlr_el3", 0
.sr_ttbr0:         byte "ttbr0_el1", 0
.sr_ttbr1:         byte "ttbr1_el1", 0
.sr_ttbr0_2:       byte "ttbr0_el2", 0
.sr_ttbr1_2:       byte "ttbr1_el2", 0
.sr_ttbr0_3:       byte "ttbr0_el3", 0
.sr_tcr1:          byte "tcr_el1", 0
.sr_tcr2:          byte "tcr_el2", 0
.sr_tcr3:          byte "tcr_el3", 0
.sr_mair1:         byte "mair_el1", 0
.sr_mair2:         byte "mair_el2", 0
.sr_mair3:         byte "mair_el3", 0
.sr_esr1:          byte "esr_el1", 0
.sr_esr2:          byte "esr_el2", 0
.sr_esr3:          byte "esr_el3", 0
.sr_far1:          byte "far_el1", 0
.sr_far2:          byte "far_el2", 0
.sr_far3:          byte "far_el3", 0
.sr_vbar1:         byte "vbar_el1", 0
.sr_vbar2:         byte "vbar_el2", 0
.sr_vbar3:         byte "vbar_el3", 0
.sr_hcr2:          byte "hcr_el2", 0
.sr_mdcr2:         byte "mdcr_el2", 0
.sr_mdcr3:         byte "mdcr_el3", 0
.sr_scr3:          byte "scr_el3", 0
.sr_midr1:         byte "midr_el1", 0
.sr_mpidr1:        byte "mpidr_el1", 0
.sr_revidr1:       byte "revidr_el1", 0
.sr_ctr0:          byte "ctr_el0", 0
.sr_tpidr0:        byte "tpidr_el0", 0
.sr_tpidr1:        byte "tpidr_el1", 0
.sr_tpidr2:        byte "tpidr_el2", 0
.sr_tpidr3:        byte "tpidr_el3", 0
.sr_tpidrro0:      byte "tpidrro_el0", 0
.sr_cntfrq:        byte "cntfrq_el0", 0
.sr_cntpct:        byte "cntpct_el0", 0
.sr_cntvct:        byte "cntvct_el0", 0
.sr_mdscr1:        byte "mdscr_el1", 0
.sr_oslar1:        byte "oslar_el1", 0
.sr_oslsr1:        byte "oslsr_el1", 0
.sr_osdlr1:        byte "osdlr_el1", 0
.sr_mdccsr0:       byte "mdccsr_el0", 0
.sr_dbgdtr0:       byte "dbgdtr_el0", 0
.sr_dbgdtrrx0:     byte "dbgdtrrx_el0", 0
.sr_dbgdtrtx0:     byte "dbgdtrtx_el0", 0
.sr_dbgprcr1:      byte "dbgprcr_el1", 0
.sr_dbgclaimset1:  byte "dbgclaimset_el1", 0
.sr_dbgclaimclr1:  byte "dbgclaimclr_el1", 0
.sr_dbgauthstat1:  byte "dbgauthstatus_el1", 0
.sr_id_dfr0:       byte "id_aa64dfr0_el1", 0
.sr_id_dfr1:       byte "id_aa64dfr1_el1", 0
.sr_id_pfr0:       byte "id_aa64pfr0_el1", 0
.sr_id_pfr1:       byte "id_aa64pfr1_el1", 0
.sr_id_isar0:      byte "id_aa64isar0_el1", 0
.sr_id_isar1:      byte "id_aa64isar1_el1", 0
.sr_id_isar2:      byte "id_aa64isar2_el1", 0
.sr_id_mmfr0:      byte "id_aa64mmfr0_el1", 0
.sr_id_mmfr1:      byte "id_aa64mmfr1_el1", 0
.sr_id_mmfr2:      byte "id_aa64mmfr2_el1", 0
.sr_pmcr0:         byte "pmcr_el0", 0
.sr_pmcntenset0:   byte "pmcntenset_el0", 0
.sr_pmcntenclr0:   byte "pmcntenclr_el0", 0
.sr_pmccntr0:      byte "pmccntr_el0", 0
.sr_pmselr0:       byte "pmselr_el0", 0
.sr_pmxevcntr0:    byte "pmxevcntr_el0", 0
.sr_pmxevtyper0:   byte "pmxevtyper_el0", 0
.sr_pmuserenr0:    byte "pmuserenr_el0", 0
.sr_pmovsclr0:     byte "pmovsclr_el0", 0
.sr_pmovsset0:     byte "pmovsset_el0", 0

align 4
// parse_barrier(x0=s) -> x0=0..15 or -1
parse_barrier:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, .bar_tbl
.loop:
    ldr x1, [x20]
    cbz x1, .none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .found
    add x20, x20, 16
    b .loop
.found:
    ldr x0, [x20, 8]
    b .ret
.none:
    mov x0, -1
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.b_oshld: byte "oshld", 0
.b_oshst: byte "oshst", 0
.b_osh:   byte "osh", 0
.b_nshld: byte "nshld", 0
.b_nshst: byte "nshst", 0
.b_nsh:   byte "nsh", 0
.b_ishld: byte "ishld", 0
.b_ishst: byte "ishst", 0
.b_ish:   byte "ish", 0
.b_ld:    byte "ld", 0
.b_st:    byte "st", 0
.b_sy:    byte "sy", 0
align 8
.bar_tbl:
    qword .b_oshld, 1, .b_oshst, 2, .b_osh, 3
    qword .b_nshld, 5, .b_nshst, 6, .b_nsh, 7
    qword .b_ishld, 9, .b_ishst, 10, .b_ish, 11
    qword .b_ld, 13, .b_st, 14, .b_sy, 15, 0, 0

align 4
// parse_prfop(x0=name) -> x0=0..31 or -1
parse_prfop:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, .prf_tbl
.loop:
    ldr x1, [x20]
    cbz x1, .none
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .found
    add x20, x20, 16
    b .loop
.found:
    ldr x0, [x20, 8]
    b .ret
.none:
    mov x0, -1
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.pf_0:  byte "pldl1keep", 0
.pf_1:  byte "pldl1strm", 0
.pf_2:  byte "pldl2keep", 0
.pf_3:  byte "pldl2strm", 0
.pf_4:  byte "pldl3keep", 0
.pf_5:  byte "pldl3strm", 0
.pf_6:  byte "pldslckeep", 0
.pf_7:  byte "pldslcstrm", 0
.pf_8:  byte "plil1keep", 0
.pf_9:  byte "plil1strm", 0
.pf_10: byte "plil2keep", 0
.pf_11: byte "plil2strm", 0
.pf_12: byte "plil3keep", 0
.pf_13: byte "plil3strm", 0
.pf_14: byte "plislckeep", 0
.pf_15: byte "plislcstrm", 0
.pf_16: byte "pstl1keep", 0
.pf_17: byte "pstl1strm", 0
.pf_18: byte "pstl2keep", 0
.pf_19: byte "pstl2strm", 0
.pf_20: byte "pstl3keep", 0
.pf_21: byte "pstl3strm", 0
.pf_22: byte "pstslckeep", 0
.pf_23: byte "pstslcstrm", 0
.pf_24: byte "ir", 0
align 8
.prf_tbl:
    qword .pf_0, 0, .pf_1, 1, .pf_2, 2, .pf_3, 3, .pf_4, 4, .pf_5, 5, .pf_6, 6, .pf_7, 7
    qword .pf_8, 8, .pf_9, 9, .pf_10, 10, .pf_11, 11, .pf_12, 12, .pf_13, 13, .pf_14, 14, .pf_15, 15
    qword .pf_16, 16, .pf_17, 17, .pf_18, 18, .pf_19, 19, .pf_20, 20, .pf_21, 21, .pf_22, 22, .pf_23, 23
    qword .pf_24, 24
    qword 0, 0

align 4
// parse_creg(x0=name) -> x0=0..15 (for c0..c15 / C0..C15) or -1
parse_creg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldrb w1, [x19]
    orr w1, w1, 32
    cmp w1, 'c'
    b.ne .bad
    add x0, x19, 1
    bl parse_u_dec
    cbz x1, .bad
    ldrb w2, [x1]
    cbnz w2, .bad
    cmp x0, 15
    b.hi .bad
    b .ret
.bad:
    mov x0, -1
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
// parse_lse_mnem(x0=mnem) -> x0=kind(0=none,1=cas,2=casp,3=ldop,4=stop,5=swp),
//                            x1=opc(0..7), x2=A(0/1), x3=R(0/1), x4=sz(0=b,1=h,9=reg)
parse_lse_mnem:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // mnem
    adr x20, .lse_pfx_tbl
.lp:
    ldr x1, [x20]
    cbz x1, .none
    // Check prefix match (exact lowercase)
    mov x0, x19
    mov x2, x1
.cmp_lp:
    ldrb w3, [x2]
    cbz w3, .pfx_hit
    ldrb w4, [x0]
    cmp w3, w4
    b.ne .next
    add x0, x0, 1
    add x2, x2, 1
    b .cmp_lp
.next:
    add x20, x20, 24
    b .lp
.pfx_hit:
    // x0 = suffix ptr, [x20+8] = kind, [x20+16] = opc
    ldr x21, [x20, 8]           // kind
    ldr x22, [x20, 16]          // opc
    mov x2, 0                   // A
    mov x3, 0                   // R
    mov x4, 9                   // sz
    // Optional 'a' (not allowed on st<op> kind==4)
    cmp x21, 4
    b.eq .chk_l
    ldrb w5, [x0]
    cmp w5, 'a'
    b.ne .chk_l
    mov x2, 1
    add x0, x0, 1
.chk_l:
    ldrb w5, [x0]
    cmp w5, 'l'
    b.ne .chk_bh
    mov x3, 1
    add x0, x0, 1
.chk_bh:
    cmp x21, 2                  // casp has no b/h suffix
    b.eq .chk_end
    ldrb w5, [x0]
    cmp w5, 'b'
    b.ne .chk_h
    mov x4, 0
    add x0, x0, 1
    b .chk_end
.chk_h:
    cmp w5, 'h'
    b.ne .chk_end
    mov x4, 1
    add x0, x0, 1
.chk_end:
    ldrb w5, [x0]
    cbnz w5, .none
    mov x0, x21
    mov x1, x22
    b .ret
.none:
    mov x0, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

.lp_casp:   byte "casp", 0
.lp_cas:    byte "cas", 0
.lp_swp:    byte "swp", 0
.lp_ldadd:  byte "ldadd", 0
.lp_ldclr:  byte "ldclr", 0
.lp_ldeor:  byte "ldeor", 0
.lp_ldset:  byte "ldset", 0
.lp_ldsmax: byte "ldsmax", 0
.lp_ldsmin: byte "ldsmin", 0
.lp_ldumax: byte "ldumax", 0
.lp_ldumin: byte "ldumin", 0
.lp_stadd:  byte "stadd", 0
.lp_stclr:  byte "stclr", 0
.lp_steor:  byte "steor", 0
.lp_stset:  byte "stset", 0
.lp_stsmax: byte "stsmax", 0
.lp_stsmin: byte "stsmin", 0
.lp_stumax: byte "stumax", 0
.lp_stumin: byte "stumin", 0
align 8
.lse_pfx_tbl:
    qword .lp_casp,   2, 0
    qword .lp_cas,    1, 0
    qword .lp_swp,    5, 0
    qword .lp_ldadd,  3, 0
    qword .lp_ldclr,  3, 1
    qword .lp_ldeor,  3, 2
    qword .lp_ldset,  3, 3
    qword .lp_ldsmax, 3, 4
    qword .lp_ldsmin, 3, 5
    qword .lp_ldumax, 3, 6
    qword .lp_ldumin, 3, 7
    qword .lp_stadd,  4, 0
    qword .lp_stclr,  4, 1
    qword .lp_steor,  4, 2
    qword .lp_stset,  4, 3
    qword .lp_stsmax, 4, 4
    qword .lp_stsmin, 4, 5
    qword .lp_stumax, 4, 6
    qword .lp_stumin, 4, 7
    qword 0, 0, 0

align 4
// ---- Bitmask Immediate Encoder & Decoder ----
// rotr_n(x0=val, x1=r, x2=width) -> x0
rotr_n:
    udiv x3, x1, x2
    msub x1, x3, x2, x1         // r %= width
    cbz x1, .ret
    cmp x2, 64
    b.eq .w64
    mov x4, 1
    lsl x4, x4, x2
    sub x4, x4, 1               // mask
    and x0, x0, x4
    lsr x5, x0, x1
    sub x6, x2, x1
    lsl x6, x0, x6
    orr x0, x5, x6
    and x0, x0, x4
    ret
.w64:
    ror x0, x0, x1
.ret:
    ret

// encode_bitmask(x0=val, x1=reg_bits[32|64]) -> x0=ok(1/0), x1=N, x2=immr, x3=imms
encode_bitmask:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]

    mov x19, x1                 // reg_bits
    mov x20, -1
    cmp x19, 64
    b.eq .m64
    mov x20, 0xffffffff
.m64:
    and x21, x0, x20            // val &= full_mask
    cbz x21, .fail
    cmp x21, x20
    b.eq .fail

    // Find smallest repeating element size e in {2,4,8,16,32,64} <= reg_bits
    mov x22, 2                  // size
.sz_loop:
    cmp x22, x19
    b.gt .sz_done
    mov x4, -1
    cmp x22, 64
    b.eq .em64
    mov x4, 1
    lsl x4, x4, x22
    sub x4, x4, 1
.em64:
    and x5, x21, x4             // pat
    mov x6, 0                   // rep
    mov x7, 0                   // sh
.rep_loop:
    cmp x7, x19
    b.ge .rep_chk
    lsl x8, x5, x7
    orr x6, x6, x8
    add x7, x7, x22
    b .rep_loop
.rep_chk:
    and x6, x6, x20
    cmp x6, x21
    b.eq .sz_found
    lsl x22, x22, 1
    b .sz_loop
.sz_done:
    mov x22, x19
.sz_found:
    // elem = val & emask
    mov x4, -1
    cmp x22, 64
    b.eq .ef64
    mov x4, 1
    lsl x4, x4, x22
    sub x4, x4, 1
.ef64:
    and x23, x21, x4            // elem
    // Count 1-bits in elem
    mov x24, 0                  // ones
    mov x5, 0
.cnt_loop:
    cmp x5, x22
    b.ge .cnt_done
    lsr x6, x23, x5
    and x6, x6, 1
    add x24, x24, x6
    add x5, x5, 1
    b .cnt_loop
.cnt_done:
    cbz x24, .fail
    cmp x24, x22
    b.eq .fail
    // canon = (1 << ones) - 1
    mov x5, 1
    lsl x5, x5, x24
    sub x5, x5, 1
    mov x20, x5                 // canon
    mov x21, 0                  // r = 0..e-1
.rot_loop:
    cmp x21, x22
    b.ge .fail
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl rotr_n
    cmp x0, x23
    b.eq .rot_ok
    add x21, x21, 1
    b .rot_loop
.rot_ok:
    cmp x22, 64
    b.eq .enc64
    mov x1, 0                   // N = 0
    mov x2, x21                 // immr = r
    lsl x3, x22, 1
    sub x3, x3, 1
    mvn x3, x3
    and x3, x3, 0x3f
    sub x4, x24, 1
    orr x3, x3, x4              // imms
    mov x0, 1
    b .ret
.enc64:
    mov x1, 1                   // N = 1
    mov x2, x21                 // immr = r
    sub x3, x24, 1              // imms = ones - 1
    mov x0, 1
    b .ret
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// decode_bitmask(x0=N, x1=immr, x2=imms, x3=reg_bits) -> x0=ok(1/0), x1=val
decode_bitmask:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    cmp x3, 32
    b.ne .ok32
    cbnz x0, .fail
.ok32:
    mov x19, x1                 // immr
    mov x20, x2                 // imms
    mov x21, x3                 // reg_bits
    and x0, x0, 1
    lsl x0, x0, 6
    mvn x4, x20
    and x4, x4, 0x3f
    orr x4, x0, x4              // combined
    mov x5, 6
.find_len:
    cmp x5, 0
    b.lt .fail
    lsr x6, x4, x5
    tbnz x6, 0, .got_len
    sub x5, x5, 1
    b .find_len
.got_len:
    cmp x5, 1
    b.lt .fail
    mov x22, 1
    lsl x22, x22, x5            // esize
    cmp x22, x21
    b.gt .fail
    sub x6, x22, 1              // levels
    and x7, x20, x6             // s
    and x8, x19, x6             // r
    cmp x7, x6
    b.eq .fail
    add x7, x7, 1
    mov x0, 1
    lsl x0, x0, x7
    sub x0, x0, 1               // welem
    mov x1, x8
    mov x2, x22
    bl rotr_n                   // x0 = elem
    mov x1, 0                   // res
    mov x4, 0                   // sh
.repl:
    cmp x4, x21
    b.ge .done
    lsl x5, x0, x4
    orr x1, x1, x5
    add x4, x4, x22
    b .repl
.done:
    mov x0, 1
    b .ret
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// ---- AArch64 Instruction Parser ----

// is_cond_mnem(x0=mnem) -> x0=1/0
is_cond_mnem:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    adr x20, .cm_tbl
.loop:
    ldr x1, [x20], 8
    cbz x1, .no
    mov x0, x19
    bl sys.streq
    cbnz x0, .yes
    b .loop
.yes: mov x0, 1
    b .ret
.no:  mov x0, 0
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.cm_csel:  byte "csel", 0
.cm_csinc: byte "csinc", 0
.cm_csinv: byte "csinv", 0
.cm_csneg: byte "csneg", 0
.cm_cset:  byte "cset", 0
.cm_csetm: byte "csetm", 0
.cm_cinc:  byte "cinc", 0
.cm_cinv:  byte "cinv", 0
.cm_cneg:  byte "cneg", 0
.cm_ccmp:  byte "ccmp", 0
.cm_ccmn:  byte "ccmn", 0
.cm_fcsel: byte "fcsel", 0
.cm_fccmp: byte "fccmp", 0
.cm_fccmpe: byte "fccmpe", 0
align 8
.cm_tbl:
    qword .cm_csel, .cm_csinc, .cm_csinv, .cm_csneg, .cm_cset, .cm_csetm
    qword .cm_cinc, .cm_cinv, .cm_cneg, .cm_ccmp, .cm_ccmn, .cm_fcsel
    qword .cm_fccmp, .cm_fccmpe, 0

align 4
// parse_mem(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=A64Op*) -> x0=ok(1/0)
parse_mem:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // op*

    mov x5, AOP_MEM
    str x5, [x23, AO_KIND]
    str xzr, [x23, AO_A]        // AMEM_OFF

    // Consume '['
    ldr x24, [x21]
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x25, [x0, sapphire.TK_LINE]
    str x25, [x23, AO_LINE]
    add x24, x24, 1
    str x24, [x21]

    // Expect base register (X0..X30 or SP)
    cmp x24, x20
    b.ge .err_base
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .err_base
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_reg
    cmp x0, RCLS_SP
    b.eq .base_ok
    cmp x0, RCLS_X
    b.ne .err_base
    cmp x1, 31
    b.eq .err_base              // xzr cannot be base
.base_ok:
    str x1, [x23, AO_B]         // base num
    add x24, x24, 1
    str x24, [x21]

    // Optional ', offset' or ', idx {, mod amt}'
    cmp x24, x20
    b.ge .err_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COMMA
    b.ne .expect_rbr
    add x24, x24, 1
    str x24, [x21]

    // Check if index register
    cmp x24, x20
    b.ge .err_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .mem_imm
    // Make sure not qualified mod.sym
    add x6, x24, 1
    cmp x6, x20
    b.ge .chk_idx_reg
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    ldr x0, [sp], 16
    cmp x7, sapphire.TOK_DOT
    b.eq .mem_imm
.chk_idx_reg:
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_reg
    cmp x0, RCLS_X
    b.eq .is_reg_off
    cmp x0, RCLS_W
    b.ne .mem_imm
.is_reg_off:
    mov x5, AMEM_REG
    str x5, [x23, AO_A]
    str x0, [x23, AO_C]         // idx cls
    str x1, [x23, AO_D]         // idx num
    add x24, x24, 1
    str x24, [x21]
    // Optional ', mod {#amt}'
    cmp x24, x20
    b.ge .expect_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COMMA
    b.ne .expect_rbr
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .err_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .err_rbr
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_mod
    cbz x0, .err_rbr
    str x0, [x23, AO_F]         // mem_mod_kind
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .expect_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RBRACKET
    b.eq .expect_rbr
    cmp x5, sapphire.TOK_HASH
    b.ne .parse_mamt
    add x24, x24, 1
    str x24, [x21]
.parse_mamt:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    str x0, [x23, AO_G]         // mem_mod_amt
    b .expect_rbr

.mem_imm:
    ldr x24, [x21]
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_HASH
    b.ne .mem_imm_ex
    add x24, x24, 1
    str x24, [x21]
.mem_imm_ex:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    str x0, [x23, AO_E]         // offset Expr*

.expect_rbr:
    ldr x24, [x21]
    cmp x24, x20
    b.ge .err_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_RBRACKET
    b.ne .err_rbr
    add x24, x24, 1
    str x24, [x21]

    // Check '!' (pre-index) or ', imm' (post-index if offset==0 and mode==OFF)
    cmp x24, x20
    b.ge .ok
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_BANG
    b.eq .is_pre
    cmp x5, sapphire.TOK_COMMA
    b.ne .ok
    ldr x6, [x23, AO_A]
    cbnz x6, .ok
    ldr x6, [x23, AO_E]
    cbnz x6, .ok
    // Post-index: [Xn], #imm or [Xn], Xm (for ld1/st1)
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .err_rbr
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_IDENT
    b.ne .post_chk_hash
    // Check if X0..X30 register (and not followed by '.')
    add x6, x24, 1
    cmp x6, x20
    b.ge .post_try_reg
    str x0, [sp, -16]!
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    ldr x0, [sp], 16
    cmp x7, sapphire.TOK_DOT
    b.eq .post_ex
.post_try_reg:
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_reg
    cmp x0, RCLS_X
    b.ne .post_ex
    cmp x1, 31
    b.ge .post_ex
    mov x5, AMEM_POST_REG
    str x5, [x23, AO_A]
    str x0, [x23, AO_D]
    str x1, [x23, AO_E]
    add x24, x24, 1
    str x24, [x21]
    b .ok
.post_chk_hash:
    cmp x5, sapphire.TOK_HASH
    b.ne .post_ex
    add x24, x24, 1
    str x24, [x21]
.post_ex:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    str x0, [x23, AO_E]
    mov x5, AMEM_POST
    str x5, [x23, AO_A]
    b .ok

.is_pre:
    ldr x6, [x23, AO_A]
    cbnz x6, .err_rbr
    mov x5, AMEM_PRE
    str x5, [x23, AO_A]
    add x24, x24, 1
    str x24, [x21]
.ok:
    mov x0, 1
    b .ret
.err_base:
    mov x0, x22
    mov x1, x25
    adr x2, .m_base
    bl sys.diag_err
    b .fail
.err_rbr:
    mov x0, x22
    mov x1, x25
    adr x2, .m_rbr
    bl sys.diag_err
.fail:
    mov x0, 0
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_base: byte "expected 64-bit base register after '['", 0
.m_rbr:  byte "malformed AArch64 memory operand", 0

align 4
// parse_insn(x0=toks, x1=ntoks, x2=pos_ptr, x3=file) -> x0=A64Insn* (0 on err)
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

    mov x0, AI_SIZE
    bl sys.alloc
    mov x23, x0                 // insn*
    str x22, [x23, AI_FILE]

    ldr x24, [x21]
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    mov x25, x0                 // mnem tok
    ldr x5, [x25, sapphire.TK_LINE]
    str x5, [x23, AI_LINE]

    // Copy lowercased mnemonic; check optional '.cond' (e.g. b.eq)
    ldr x0, [x25, sapphire.TK_TEXT]
    bl sys.strdup_lower
    mov x26, x0
    add x24, x24, 1
    str x24, [x21]

    add x6, x24, 1
    cmp x6, x20
    b.ge .mnem_set
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_DOT
    b.ne .mnem_set
    mov x0, x19
    add x1, x24, 1
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_IDENT
    b.ne .mnem_set
    ldr x0, [x0, sapphire.TK_TEXT]
    bl sys.strdup_lower
    mov x27, x0                 // suffix
    add x24, x24, 2
    str x24, [x21]
    // Concat x26 + "." + x27
    mov x0, x26
    bl sys.strlen
    mov x8, x0
    mov x0, x27
    str x8, [sp, -16]!
    bl sys.strlen
    ldr x8, [sp], 16
    mov x9, x0
    add x0, x8, x9
    add x0, x0, 2
    stp x8, x9, [sp, -16]!
    bl sys.alloc
    ldp x8, x9, [sp], 16
    mov x10, 0
.mc1:
    cmp x10, x8
    b.ge .mcd
    ldrb w11, [x26, x10]
    strb w11, [x0, x10]
    add x10, x10, 1
    b .mc1
.mcd:
    mov w11, '.'
    strb w11, [x0, x8]
    add x12, x8, 1
    mov x10, 0
.mc2:
    cmp x10, x9
    b.ge .mcn
    ldrb w11, [x27, x10]
    add x13, x12, x10
    strb w11, [x0, x13]
    add x10, x10, 1
    b .mc2
.mcn:
    add x13, x12, x9
    strb wzr, [x0, x13]
    mov x26, x0

.mnem_set:
    str x26, [x23, AI_MNEM]

    // Parse comma-separated operands
    mov x27, 0                  // op_idx
.op_loop:
    ldr x24, [x21]
    cmp x24, x20
    cmp x24, x20
    b.ge .ops_eof_chk
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    mov x25, x0                 // cur tok
    ldr x4, [x25, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_NEWLINE
    b.eq .ops_eof_chk
    cmp x4, sapphire.TOK_EOF
    b.ne .ops_have_tok
.ops_eof_chk:
    cbnz x27, .err_too_many     // trailing comma without following operand!
    b .ops_done
.ops_have_tok:

    cmp x27, 5
    b.ge .err_too_many
    mov x5, AO_SIZE
    mul x5, x27, x5
    add x5, x5, AI_OPS
    add x26, x23, x5            // &insn->ops[op_idx]
    ldr x6, [x25, sapphire.TK_LINE]
    str x6, [x26, AO_LINE]

    // '[' -> memory operand
    cmp x4, sapphire.TOK_LBRACKET
    b.eq .op_mem

    // '{' -> vector register list
    cmp x4, sapphire.TOK_LBRACE
    b.eq .op_vlist

    // '#' -> immediate or float immediate
    cmp x4, sapphire.TOK_HASH
    b.eq .op_hash_imm

    // Direct float immediate or [+-]float
    cmp x4, sapphire.TOK_FLOAT
    b.eq .op_fimm
    cmp x4, sapphire.TOK_MINUS
    b.eq .op_chk_sfimm
    cmp x4, sapphire.TOK_PLUS
    b.eq .op_chk_sfimm

    // Identifier (check vN.<arr|lane> if followed by '.')
    cmp x4, sapphire.TOK_IDENT
    b.ne .op_imm
    add x6, x24, 1
    cmp x6, x20
    b.ge .op_ident
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_DOT
    b.ne .op_ident
    // Check if v0..v31 followed by '.'
    ldr x0, [x25, sapphire.TK_TEXT]
    bl parse_reg
    cmp x0, RCLS_V
    b.ne .op_imm
    mov x5, AOP_REG
    str x5, [x26, AO_KIND]
    str x0, [x26, AO_A]
    str x1, [x26, AO_B]
    add x24, x24, 1
    str x24, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x26
    bl a64_simd.parse_vreg_suffix
    cbz x0, .fail
    b .op_next

.op_ident:
    ldr x9, [x25, sapphire.TK_TEXT]
    // 1. Shift/extend modifier?
    mov x0, x9
    str x9, [sp, -16]!
    bl parse_mod
    ldr x9, [sp], 16
    cbnz x0, .is_mod

    // 2. Condition code on cond mnemonic (op_idx >= 1)?
    cbz x27, .chk_bar
    ldr x0, [x23, AI_MNEM]
    str x9, [sp, -16]!
    bl is_cond_mnem
    ldr x9, [sp], 16
    cbz x0, .chk_bar
    mov x0, x9
    str x9, [sp, -16]!
    bl parse_cond
    ldr x9, [sp], 16
    cmp x0, 0
    b.lt .chk_bar
    mov x5, AOP_COND
    str x5, [x26, AO_KIND]
    str x0, [x26, AO_A]
    add x24, x24, 1
    str x24, [x21]
    b .op_next

.chk_bar:
    // 3. Barrier option on dmb/dsb/isb, sysop name on ic/dc/tlbi/at/prfm (op_idx == 0),
    //    or cN/cM register names on sys (op_idx 1,2) / sysl (op_idx 2,3)?
    cbnz x27, .chk_sys_creg
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_dmb
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_dsb
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_isb
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_ic
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_dc
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_tlbi
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_at
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_prfm
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_prfum
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_bti
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_psb
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_tsb
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    b .chk_sys
.chk_sys_creg:
    cmp x27, 1
    b.eq .chk_sys_op
    cmp x27, 2
    b.eq .chk_sys_or_sysl
    cmp x27, 3
    b.ne .chk_sys
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_sysl
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    b .chk_sys
.chk_sys_or_sysl:
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_sysl
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
.chk_sys_op:
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_sys
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    b .chk_sys
.is_bar:
    mov x5, AOP_BARRIER
    str x5, [x26, AO_KIND]
    str x9, [x26, AO_B]
    add x24, x24, 1
    str x24, [x21]
    b .op_next

.chk_sys:
    // 4. System reg or pstate on mrs/msr?
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_mrs
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbz x0, .chk_msr
    cmp x27, 1
    b.ne .chk_gpr
    b .try_sys
.chk_msr:
    ldr x0, [x23, AI_MNEM]
    adr x1, .s_msr
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbz x0, .chk_gpr
    cbnz x27, .chk_gpr
    // daifset / daifclr -> barrier/pstate ident
    mov x0, x9
    adr x1, .s_daifset
    str x9, [sp, -16]!
    bl sys.strcaseeq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
    mov x0, x9
    adr x1, .s_daifclr
    str x9, [sp, -16]!
    bl sys.strcaseeq
    ldr x9, [sp], 16
    cbnz x0, .is_bar
.try_sys:
    mov x0, x9
    str x9, [sp, -16]!
    bl parse_sysreg
    ldr x9, [sp], 16
    cbz x0, .chk_gpr
    mov x5, AOP_REG
    str x5, [x26, AO_KIND]
    mov x5, RCLS_SYS
    str x5, [x26, AO_A]
    str x1, [x26, AO_B]
    str x9, [x26, AO_C]
    add x24, x24, 1
    str x24, [x21]
    b .op_next

.chk_gpr:
    mov x0, x9
    bl parse_reg
    cbz x0, .op_imm
    mov x5, AOP_REG
    str x5, [x26, AO_KIND]
    str x0, [x26, AO_A]
    str x1, [x26, AO_B]
    add x24, x24, 1
    str x24, [x21]
    b .op_next

.is_mod:
    mov x5, AOP_MOD
    str x5, [x26, AO_KIND]
    str x0, [x26, AO_A]
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .op_next
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COMMA
    b.eq .op_next
    cmp x5, sapphire.TOK_NEWLINE
    b.eq .op_next
    cbz x5, .op_next            // TOK_EOF == 0
    cmp x5, sapphire.TOK_HASH
    b.ne .mod_ex
    add x24, x24, 1
    str x24, [x21]
.mod_ex:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    str x0, [x26, AO_B]
    b .op_next

.op_mem:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x26
    bl parse_mem
    cbz x0, .fail
    b .op_next

.op_vlist:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x26
    bl a64_simd.parse_vlist
    cbz x0, .fail
    b .op_next

.op_fimm:
    mov x5, AOP_FIMM
    str x5, [x26, AO_KIND]
    ldr x6, [x25, sapphire.TK_LO]
    str x6, [x26, AO_A]
    add x24, x24, 1
    str x24, [x21]
    b .op_next

.op_chk_sfimm:
    add x6, x24, 1
    cmp x6, x20
    b.ge .op_imm
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, sapphire.TK_KIND]
    cmp x7, sapphire.TOK_FLOAT
    b.ne .op_imm
    ldr x8, [x0, sapphire.TK_LO]
    cmp x4, sapphire.TOK_MINUS
    b.ne .op_sf_pos
    eor x8, x8, 1 << 63
.op_sf_pos:
    mov x5, AOP_FIMM
    str x5, [x26, AO_KIND]
    str x8, [x26, AO_A]
    add x24, x24, 2
    str x24, [x21]
    b .op_next

.op_hash_imm:
    add x24, x24, 1
    str x24, [x21]
    cmp x24, x20
    b.ge .op_imm
    mov x0, x19
    mov x1, x24
    bl lexer.tok_ptr
    mov x25, x0
    ldr x4, [x25, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_FLOAT
    b.eq .op_fimm
    cmp x4, sapphire.TOK_MINUS
    b.eq .op_chk_sfimm
    cmp x4, sapphire.TOK_PLUS
    b.eq .op_chk_sfimm
.op_imm:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail
    mov x5, AOP_IMM
    str x5, [x26, AO_KIND]
    str x0, [x26, AO_E]

.op_next:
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
    str x27, [x23, AI_NOPS]
    mov x0, x23
    b .ret

.err_too_many:
    mov x0, x22
    ldr x1, [x23, AI_LINE]
    adr x2, .m_many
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

.s_dmb:     byte "dmb", 0
.s_dsb:     byte "dsb", 0
.s_isb:     byte "isb", 0
.s_ic:      byte "ic", 0
.s_dc:      byte "dc", 0
.s_tlbi:    byte "tlbi", 0
.s_at:      byte "at", 0
.s_prfm:    byte "prfm", 0
.s_prfum:   byte "prfum", 0
.s_bti:     byte "bti", 0
.s_psb:     byte "psb", 0
.s_tsb:     byte "tsb", 0
.s_sys:     byte "sys", 0
.s_sysl:    byte "sysl", 0
.s_mrs:     byte "mrs", 0
.s_msr:     byte "msr", 0
.s_daifset: byte "daifset", 0
.s_daifclr: byte "daifclr", 0
.m_many:    byte "too many operands for AArch64 instruction", 0

align 4
// ---- Encoding Helpers ----

// op_ptr(x0=insn, x1=idx) -> x0=&insn->ops[idx]
op_ptr:
    mov x2, AO_SIZE
    mul x1, x1, x2
    add x0, x0, AI_OPS
    add x0, x0, x1
    ret

// is_r64(x0=cls) -> x0=1/0
is_r64:
    cmp x0, RCLS_X
    b.eq .y
    cmp x0, RCLS_SP
    cset x0, eq
    ret
.y: mov x0, 1
    ret

// is_zr_gp(x0=cls) -> x0=1/0
is_zr_gp:
    cmp x0, RCLS_X
    b.eq .y
    cmp x0, RCLS_W
    cset x0, eq
    ret
.y: mov x0, 1
    ret

// is_sp_gp(x0=cls) -> x0=1/0
is_sp_gp:
    cmp x0, RCLS_SP
    b.eq .y
    cmp x0, RCLS_WSP
    cset x0, eq
    ret
.y: mov x0, 1
    ret

// mod_to_shift(x0=AMOD_*) -> x0=0..3 or -1
mod_to_shift:
    cmp x0, AMOD_LSL
    b.lt .bad
    cmp x0, AMOD_ROR
    b.gt .bad
    sub x0, x0, AMOD_LSL
    ret
.bad:
    mov x0, -1
    ret

// mod_to_ext(x0=AMOD_*) -> x0=0..7 or -1
mod_to_ext:
    cmp x0, AMOD_UXTB
    b.lt .bad
    cmp x0, AMOD_SXTX
    b.gt .bad
    sub x0, x0, AMOD_UXTB
    ret
.bad:
    mov x0, -1
    ret

// enc_branch_rel(x0=Expr*, x1=imm_bits, x2=file, x3=line, x4=r_type) -> x0=scaled_i64, x1=ok(1/0)
enc_branch_rel:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x1                 // imm_bits
    mov x20, x2                 // file
    mov x21, x3                 // line
    mov x22, x4                 // r_type
    bl expr.eval
    cbz x3, .fail
    // Reject explicit reloc ops on branch targets
    ldr x5, [x28, sapphire.ST_EV_ROP]
    cbnz x5, .err_rng
    // Check if ELF64 object relocation is needed
    ldr x5, [x28, sapphire.ST_EV_RSYM]
    stp x0, x1, [sp, -16]!
    mov x0, x5
    mov x1, 1                   // is_pc_rel = true
    bl core.symbol_needs_reloc
    mov x6, x0
    ldp x0, x1, [sp], 16
    cbz x6, .br_local
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    mov x1, x22
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    mov x1, 1
    b .ret
.br_local:
    // delta = tgt - pc (128-bit)
    ldr x4, [x28, sapphire.ST_CUR_DOLLAR]
    subs x0, x0, x4
    sbc x1, x1, xzr
    tst x0, 3
    b.ne .err_align
    // arithmetic shift right by 2 (128-bit)
    lsr x0, x0, 2
    lsl x5, x1, 62
    orr x0, x0, x5
    asr x1, x1, 2
    mov x2, x19
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_signed
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .err_rng
    mov x1, 1
    b .ret
.err_align:
    mov x0, x20
    mov x1, x21
    adr x2, .m_align
    bl sys.diag_err
    b .fail
.err_rng:
    mov x0, x20
    mov x1, x21
    adr x2, .m_rng
    bl sys.diag_err
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.m_align: byte "branch target is not 4-byte aligned", 0
.m_rng:   byte "branch target out of range", 0

align 4
// enc_mov_imm(x0=sf, x1=rd, x2=val, x3=file, x4=line) -> x0=word, x1=ok(1/0)
enc_mov_imm:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // sf
    mov x20, x1                 // rd
    mov x21, x2                 // val
    mov x22, x3                 // file
    mov x23, x4                 // line

    mov x5, -1
    cbnz x19, .m64
    mov x5, 0xffffffff
.m64:
    and x21, x21, x5            // val masked
    mvn x24, x21
    and x24, x24, x5            // inv masked

    mov x6, 2
    mov x7, 4
    cmp x19, 0
    csel x6, x6, x7, eq         // max_hw

    // 1. Try MOVZ
    mov x7, 0                   // hw
.mz_loop:
    cmp x7, x6
    b.ge .try_movn
    lsl x8, x7, 4
    mov x9, 0xffff
    lsl x9, x9, x8
    bic x10, x21, x9
    cbnz x10, .mz_nx
    lsr x11, x21, x8
    and x11, x11, 0xffff
    lsl x0, x19, 31
    movz x12, 0x5280, lsl 16
    orr x0, x0, x12
    orr x0, x0, x7, lsl 21
    orr x0, x0, x11, lsl 5
    orr x0, x0, x20
    mov x1, 1
    b .ret
.mz_nx:
    add x7, x7, 1
    b .mz_loop

.try_movn:
    mov x7, 0
.mn_loop:
    cmp x7, x6
    b.ge .try_bm
    lsl x8, x7, 4
    mov x9, 0xffff
    lsl x9, x9, x8
    bic x10, x24, x9
    cbnz x10, .mn_nx
    lsr x11, x24, x8
    and x11, x11, 0xffff
    lsl x0, x19, 31
    movz x12, 0x1280, lsl 16
    orr x0, x0, x12
    orr x0, x0, x7, lsl 21
    orr x0, x0, x11, lsl 5
    orr x0, x0, x20
    mov x1, 1
    b .ret
.mn_nx:
    add x7, x7, 1
    b .mn_loop

.try_bm:
    // ORR (immediate) encodes Rd=31 as SP/WSP, never XZR/WZR!
    cmp x20, 31
    b.eq .err
    mov x0, x21
    mov x1, 32
    mov x2, 64
    cmp x19, 0
    csel x1, x1, x2, eq
    bl encode_bitmask
    cbz x0, .err
    // ORR Rd, ZR, #bitmask: (sf<<31) | 0x32000000 | (N<<22) | (immr<<16) | (imms<<10) | (31<<5) | rd
    lsl x0, x19, 31
    movz x4, 0x3200, lsl 16
    orr x0, x0, x4
    orr x0, x0, x1, lsl 22
    orr x0, x0, x2, lsl 16
    orr x0, x0, x3, lsl 10
    orr x0, x0, 31 << 5
    orr x0, x0, x20
    mov x1, 1
    b .ret

.err:
    mov x0, x22
    mov x1, x23
    adr x2, .m_movimm
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.m_movimm: byte "immediate cannot be encoded in a single 'mov' instruction", 0

align 4
// enc_add_sub(x0=insn, x1=is_sub, x2=set_flags, x3=is_cmp) -> x0=word, x1=ok
enc_add_sub:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // insn
    mov x20, x1                 // is_sub
    mov x21, x2                 // set_flags
    mov x22, x3                 // is_cmp

    mov x4, 1
    sub x4, x4, x22             // base_i = is_cmp ? 0 : 1
    ldr x5, [x19, AI_NOPS]
    add x6, x4, 2
    cmp x5, x6
    b.lt .fail
    add x6, x4, 3
    cmp x5, x6
    b.gt .fail

    // rn = ops[base_i], rd = is_cmp ? ZR : ops[0]
    mov x0, x19
    mov x1, x4
    bl op_ptr
    mov x23, x0                 // rn_op
    ldr x7, [x23, AO_KIND]
    cmp x7, AOP_REG
    b.ne .fail
    ldr x24, [x23, AO_A]        // rn_cls
    ldr x25, [x23, AO_B]        // rn_num

    cbnz x22, .cmp_rd
    mov x0, x19
    mov x1, 0
    bl op_ptr
    ldr x7, [x0, AO_KIND]
    cmp x7, AOP_REG
    b.ne .fail
    ldr x26, [x0, AO_A]         // rd_cls
    ldr x27, [x0, AO_B]         // rd_num
    b .chk_w
.cmp_rd:
    mov x0, x24
    bl is_r64
    mov x26, RCLS_X
    mov x8, RCLS_W
    cmp x0, 0
    csel x26, x8, x26, eq
    mov x27, 31

.chk_w:
    // If set_flags (adds/subs) and not cmp/cmn, Rd cannot be SP/WSP
    cbz x21, .chk_w_sp_ok
    cbnz x22, .chk_w_sp_ok
    cmp x26, RCLS_SP
    b.eq .fail
    cmp x26, RCLS_WSP
    b.eq .fail
.chk_w_sp_ok:
    mov x0, x26
    bl is_r64
    mov x8, x0
    mov x0, x24
    bl is_r64
    cmp x0, x8
    b.ne .fail
    // sf in x8! Save sf on stack alongside src2 and mod
    mov x0, x19
    mov x1, 1
    sub x1, x1, x22
    add x1, x1, 1               // base_i + 1
    str x8, [sp, -16]!
    bl op_ptr
    mov x23, x0                 // src2_op
    ldr x5, [x19, AI_NOPS]
    mov x6, 4
    sub x6, x6, x22             // base_i + 3
    mov x9, 0                   // mod_op = 0
    cmp x5, x6
    b.ne .no_mod
    mov x0, x19
    sub x1, x6, 1
    bl op_ptr
    mov x9, x0
.no_mod:
    ldr x8, [sp], 16            // sf
    // Now x8=sf, x9=mod_op, x23=src2_op, x24=rn_cls, x25=rn_num, x26=rd_cls, x27=rd_num
    ldr x10, [x23, AO_KIND]
    cmp x10, AOP_IMM
    b.eq .as_imm
    cmp x10, AOP_REG
    b.ne .fail

    // Register form (shifted or extended)
    ldr x11, [x23, AO_A]        // rm_cls
    ldr x12, [x23, AO_B]        // rm_num
    stp x8, x9, [sp, -32]!
    stp x11, x12, [sp, 16]
    mov x0, x11
    bl is_zr_gp
    mov x13, x0
    ldp x11, x12, [sp, 16]
    ldp x8, x9, [sp], 32
    cbz x13, .fail

    // Use extended form if rd or rn is SP/WSP, or mod is extend
    mov x14, 0                  // use_ext
    cmp x26, RCLS_SP
    b.eq .set_ext
    cmp x26, RCLS_WSP
    b.eq .set_ext
    cmp x24, RCLS_SP
    b.eq .set_ext
    cmp x24, RCLS_WSP
    b.eq .set_ext
    cbz x9, .do_sh_reg
    ldr x15, [x9, AO_A]
    cmp x15, AMOD_UXTB
    b.lt .do_sh_reg
.set_ext:
    mov x14, 1

.do_ext_reg:
    // Rn=31 must be SP/WSP, never XZR/WZR
    cmp x25, 31
    b.ne .ext_rn_ok
    cmp x24, RCLS_SP
    b.eq .ext_rn_ok
    cmp x24, RCLS_WSP
    b.ne .fail
.ext_rn_ok:
    // If !set_flags, Rd=31 must be SP/WSP, never XZR/WZR
    cbnz x21, .ext_rd_ok
    cmp x27, 31
    b.ne .ext_rd_ok
    cmp x26, RCLS_SP
    b.eq .ext_rd_ok
    cmp x26, RCLS_WSP
    b.ne .fail
.ext_rd_ok:
    // Compute rm64 = is_r64(rm_cls) into x13
    mov x13, 0
    cmp x11, RCLS_X
    b.ne .ext_rm64_done
    mov x13, 1
.ext_rm64_done:
    // opt default = sf ? 3 (uxtx) : 2 (uxtw)
    mov x15, 2
    add x15, x15, x8            // opt
    mov x16, 0                  // imm3
    cbz x9, .ext_nomod
    ldr x0, [x9, AO_KIND]
    cmp x0, AOP_MOD
    b.ne .fail
    ldr x0, [x9, AO_A]
    cmp x0, AMOD_LSL
    b.eq .ext_lsl
    bl mod_to_ext
    cmp x0, 0
    b.lt .fail
    mov x15, x0
    // Validate Rm width against extend option:
    // sf==0 (W): Rm must be W (rm64 == 0)
    // sf==1 (X): uxtx(3)/sxtx(7) require X (rm64 == 1); others require W (rm64 == 0)
    cbz x8, .ext_req_w
    cmp x15, 3
    b.eq .ext_req_x
    cmp x15, 7
    b.eq .ext_req_x
.ext_req_w:
    cbnz x13, .fail
    b .ext_amt
.ext_req_x:
    cbz x13, .fail
    b .ext_amt
.ext_lsl:
    // LSL requires explicit shift amount
    ldr x0, [x9, AO_B]
    cbz x0, .fail
    // sf==0 requires W (opt=2); sf==1 uses opt=3 for X, opt=2 for W
    cbnz x8, .ext_lsl_x
    cbnz x13, .fail
    mov x15, 2
    b .ext_amt
.ext_lsl_x:
    cbz x13, .fail
    mov x15, 3                  // 64-bit LSL requires Xm (uxtx)
    b .ext_amt
.ext_nomod:
    // No modifier: Rm width must match sf
    cmp x13, x8
    b.ne .fail
    b .emit_ext
.ext_amt:
    ldr x0, [x9, AO_B]
    cbz x0, .emit_ext
    stp x8, x9, [sp, -32]!
    stp x11, x12, [sp, 16]
    str x15, [sp, -16]!
    bl expr.eval
    ldr x15, [sp], 16
    ldp x11, x12, [sp, 16]
    ldp x8, x9, [sp], 32
    cbz x3, .fail
    cmp x0, 4
    b.hi .fail
    mov x16, x0
.emit_ext:
    lsl x0, x8, 31
    orr x0, x0, x20, lsl 30
    orr x0, x0, x21, lsl 29
    movz x1, 0x0b20, lsl 16
    orr x0, x0, x1
    orr x0, x0, x12, lsl 16
    orr x0, x0, x15, lsl 13
    orr x0, x0, x16, lsl 10
    orr x0, x0, x25, lsl 5
    orr x0, x0, x27
    mov x1, 1
    b .ret

.do_sh_reg:
    // Shifted register: check rm width == sf
    stp x8, x9, [sp, -32]!
    stp x11, x12, [sp, 16]
    mov x0, x11
    bl is_r64
    mov x13, x0
    ldp x11, x12, [sp, 16]
    ldp x8, x9, [sp], 32
    cmp x13, x8
    b.ne .fail
    mov x15, 0                  // sh
    mov x16, 0                  // amt
    cbz x9, .emit_sh
    ldr x0, [x9, AO_KIND]
    cmp x0, AOP_MOD
    b.ne .fail
    ldr x0, [x9, AO_A]
    bl mod_to_shift
    cmp x0, 0
    b.lt .fail
    cmp x0, 3
    b.eq .fail
    mov x15, x0
    ldr x0, [x9, AO_B]
    cbz x0, .fail
    stp x8, x12, [sp, -32]!
    str x15, [sp, 16]
    bl expr.eval
    ldr x15, [sp, 16]
    ldp x8, x12, [sp], 32
    cbz x3, .fail
    mov x16, x0
    mov x17, 32
    cbz x8, .sh_amt_chk
    mov x17, 64
.sh_amt_chk:
    cmp x16, 0
    b.lt .fail
    cmp x16, x17
    b.ge .fail
.emit_sh:
    lsl x0, x8, 31
    orr x0, x0, x20, lsl 30
    orr x0, x0, x21, lsl 29
    movz x1, 0x0b00, lsl 16
    orr x0, x0, x1
    orr x0, x0, x15, lsl 22
    orr x0, x0, x12, lsl 16
    orr x0, x0, x16, lsl 10
    orr x0, x0, x25, lsl 5
    orr x0, x0, x27
    mov x1, 1
    b .ret

.as_imm:
    // Rn=31 must be SP/WSP, never XZR/WZR
    cmp x25, 31
    b.ne .imm_rn_ok
    cmp x24, RCLS_SP
    b.eq .imm_rn_ok
    cmp x24, RCLS_WSP
    b.ne .fail
.imm_rn_ok:
    // If !set_flags, Rd=31 must be SP/WSP, never XZR/WZR
    cbnz x21, .imm_rd_ok
    cmp x27, 31
    b.ne .imm_rd_ok
    cmp x26, RCLS_SP
    b.eq .imm_rd_ok
    cmp x26, RCLS_WSP
    b.ne .fail
.imm_rd_ok:
    stp x8, x9, [sp, -16]!
    ldr x0, [x23, AO_E]
    bl expr.eval
    ldp x8, x9, [sp], 16
    cbz x3, .fail
    // Check explicit relocation operator: add Xd, Xn, lo12/tprel_hi12/tprel_lo12(sym)
    ldr x14, [x28, sapphire.ST_EV_ROP]
    cbz x14, .as_imm_lit
    ldr x15, [x28, sapphire.ST_OUT_FMT]
    cmp x15, sapphire.FMT_ELF64_OBJ
    b.ne .err_imm
    cbnz x20, .err_imm          // must be ADD (!is_sub)
    cbnz x21, .err_imm          // must not set flags (!set_flags)
    cbnz x9, .err_imm           // no explicit lsl modifier
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    cmp x2, 0
    b.lt .err_imm
    mov x13, 0                  // sh
    mov x1, elf64_obj.R_AARCH64_ADD_ABS_LO12_NC
    cmp x14, sapphire.RELOC_OP_LO12
    b.eq .as_rel_em
    mov x13, 1
    mov x1, elf64_obj.R_AARCH64_TLSLE_ADD_TPREL_HI12
    cmp x14, sapphire.RELOC_OP_TPREL_HI12
    b.eq .as_rel_em
    mov x13, 0
    mov x1, elf64_obj.R_AARCH64_TLSLE_ADD_TPREL_LO12_NC
    cmp x14, sapphire.RELOC_OP_TPREL_LO12
    b.ne .err_imm
.as_rel_em:
    stp x8, x13, [sp, -16]!
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    ldp x8, x13, [sp], 16
    mov x11, 0
    b .emit_imm
.as_imm_lit:
    mov x11, x0                 // imm.lo
    mov x12, x1                 // imm.hi
    mov x13, 0                  // sh = 0
    cbz x9, .imm_auto
    // Explicit lsl #0 or lsl #12
    ldr x0, [x9, AO_KIND]
    cmp x0, AOP_MOD
    b.ne .fail
    ldr x0, [x9, AO_A]
    cmp x0, AMOD_LSL
    b.ne .fail
    ldr x0, [x9, AO_B]
    cbz x0, .fail
    stp x8, x11, [sp, -32]!
    str x12, [sp, 16]
    bl expr.eval
    ldr x12, [sp, 16]
    ldp x8, x11, [sp], 32
    cbz x3, .fail
    cbz x0, .imm_chk12
    cmp x0, 12
    b.ne .fail
    mov x13, 1
.imm_chk12:
    cbz x12, .imm_chk12_pos
    cmn x12, 1
    b.ne .err_imm
    negs x11, x11
    sbc x12, xzr, x12
    cbnz x12, .err_imm
    eor x20, x20, 1
.imm_chk12_pos:
    cmp x11, 4095
    b.hi .err_imm
    b .emit_imm
.imm_auto:
    cbz x12, .imm_pos
    // Negative immediate -k flips add <-> sub (and adds <-> subs, cmp <-> cmn)
    cmn x12, 1
    b.ne .err_imm
    negs x11, x11
    sbc x12, xzr, x12
    cbnz x12, .err_imm
    eor x20, x20, 1
.imm_pos:
    cmp x11, 4095
    b.ls .emit_imm
    tst x11, 0xfff
    b.ne .err_imm
    lsr x14, x11, 12
    cmp x14, 4095
    b.hi .err_imm
    mov x11, x14
    mov x13, 1
.emit_imm:
    lsl x0, x8, 31
    orr x0, x0, x20, lsl 30
    orr x0, x0, x21, lsl 29
    movz x1, 0x1100, lsl 16
    orr x0, x0, x1
    orr x0, x0, x13, lsl 22
    orr x0, x0, x11, lsl 10
    orr x0, x0, x25, lsl 5
    orr x0, x0, x27
    mov x1, 1
    b .ret

.err_imm:
    ldr x0, [x19, AI_FILE]
    ldr x1, [x23, AO_LINE]
    adr x2, .m_imm
    bl sys.diag_err
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.m_imm: byte "immediate out of range for add/sub/cmp (0..4095 or <<12)", 0

align 4
// ---- Main AArch64 Statement Encoder ----
// encode_stmt(x0=Stmt*)
encode_stmt:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x0, [sp, 80]       // stmt at [sp, 88]

    // Set up evaluation environment from Stmt*
    ldr x1, [x0, sapphire.SN_MOD]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x0, sapphire.SN_SCOPE]
    str x1, [x28, sapphire.ST_CUR_SCOPE]
    ldr x1, [x28, sapphire.ST_ORG]
    ldr x2, [x0, sapphire.SN_OFFSET]
    add x1, x1, x2
    str x1, [x28, sapphire.ST_CUR_DOLLAR]

    ldr x19, [x0, sapphire.SN_ARG1] // A64Insn*
    ldr x20, [x19, AI_MNEM]      // mnem
    ldr x21, [x19, AI_NOPS]      // nops

    // Convenience pointers to ops[0..3]
    add x22, x19, AI_OPS         // o0
    add x23, x22, AO_SIZE        // o1
    add x24, x23, AO_SIZE        // o2
    add x25, x24, AO_SIZE        // o3

    // ==== 0. FP & NEON (AdvSIMD) ====
    ldr x0, [sp, 88]             // Stmt*
    mov x1, x19                  // A64Insn*
    bl a64_simd.try_encode
    cbz x0, .not_fp_simd
    cbz x1, .done
    mov x0, x2
    b .emit_w
.not_fp_simd:

    // ==== 1. Zero-operand instructions ====
    cbnz x21, .not_zero
    adr x26, .zero_tbl
.zloop:
    ldr x1, [x26]
    cbz x1, .not_zero
    mov x0, x20
    bl sys.streq
    cbnz x0, .zfound
    add x26, x26, 16
    b .zloop
.zfound:
    ldr x0, [x26, 8]
    b .emit_w

.not_zero:
    // ==== 2. Barriers (dmb/dsb/isb) ====
    cmp x21, 1
    b.ne .not_bar
    mov x0, x20
    adr x1, .k_dmb
    bl sys.streq
    cbnz x0, .bar_dmb
    mov x0, x20
    adr x1, .k_dsb
    bl sys.streq
    cbnz x0, .bar_dsb
    mov x0, x20
    adr x1, .k_isb
    bl sys.streq
    cbz x0, .not_bar
    movz x26, 0x30df
    movk x26, 0xd503, lsl 16
    b .bar_go
.bar_dmb:
    movz x26, 0x30bf
    movk x26, 0xd503, lsl 16
    b .bar_go
.bar_dsb:
    movz x26, 0x309f
    movk x26, 0xd503, lsl 16
.bar_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_BARRIER
    b.ne .bar_imm
    ldr x0, [x22, AO_B]
    bl parse_barrier
    cmp x0, 0
    b.lt .unsup
    orr x0, x26, x0, lsl 8
    b .emit_w
.bar_imm:
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 15
    b.gt .unsup
    orr x0, x26, x0, lsl 8
    b .emit_w

.not_bar:
    // ==== 2b. 1-op hint/sync aliases: bti c|j|jc|r, psb csync, tsb csync ====
    cmp x21, 1
    b.ne .not_exc
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_BARRIER
    b.ne .chk_1imm
    mov x0, x20
    adr x1, .k_bti
    bl sys.streq
    cbnz x0, .do_bti1
    mov x0, x20
    adr x1, .k_psb
    bl sys.streq
    cbnz x0, .do_psb1
    mov x0, x20
    adr x1, .k_tsb
    bl sys.streq
    cbz x0, .not_exc
    ldr x0, [x22, AO_B]
    adr x1, .k_csync
    bl sys.strcaseeq
    cbz x0, .unsup
    movz x0, 0x225f
    movk x0, 0xd503, lsl 16
    b .emit_w
.do_psb1:
    ldr x0, [x22, AO_B]
    adr x1, .k_csync
    bl sys.strcaseeq
    cbz x0, .unsup
    movz x0, 0x223f
    movk x0, 0xd503, lsl 16
    b .emit_w
.do_bti1:
    ldr x0, [x22, AO_B]
    adr x1, .k_bti_r
    bl sys.strcaseeq
    cbnz x0, .bti_r
    ldr x0, [x22, AO_B]
    adr x1, .k_bti_c
    bl sys.strcaseeq
    cbnz x0, .bti_c
    ldr x0, [x22, AO_B]
    adr x1, .k_bti_j
    bl sys.strcaseeq
    cbnz x0, .bti_j
    ldr x0, [x22, AO_B]
    adr x1, .k_bti_jc
    bl sys.strcaseeq
    cbz x0, .unsup
    movz x0, 0x24df
    movk x0, 0xd503, lsl 16
    b .emit_w
.bti_r:
    movz x0, 0x241f
    movk x0, 0xd503, lsl 16
    b .emit_w
.bti_c:
    movz x0, 0x245f
    movk x0, 0xd503, lsl 16
    b .emit_w
.bti_j:
    movz x0, 0x249f
    movk x0, 0xd503, lsl 16
    b .emit_w

.chk_1imm:
    // ==== 3. Exceptions & 1-imm system ops: svc/hvc/smc/brk/hlt/udf/hint/clrex #imm ====
    cmp x4, AOP_IMM
    b.ne .not_exc
    // hint #imm7 (0..127)
    mov x0, x20
    adr x1, .k_hint
    bl sys.streq
    cbz x0, .chk_clrex_imm
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 127
    b.gt .unsup
    movz x1, 0x201f
    movk x1, 0xd503, lsl 16
    orr x0, x1, x0, lsl 5
    b .emit_w
.chk_clrex_imm:
    mov x0, x20
    adr x1, .k_clrex
    bl sys.streq
    cbz x0, .chk_udf_imm
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 15
    b.gt .unsup
    movz x1, 0x305f
    movk x1, 0xd503, lsl 16
    orr x0, x1, x0, lsl 8
    b .emit_w
.chk_udf_imm:
    mov x0, x20
    adr x1, .k_udf
    bl sys.streq
    cbz x0, .chk_exc_tbl
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x2, 16
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_unsigned
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .unsup
    and x0, x0, 0xffff
    b .emit_w
.chk_exc_tbl:
    adr x26, .exc_tbl
.eloop:
    ldr x1, [x26]
    cbz x1, .not_exc
    mov x0, x20
    bl sys.streq
    cbnz x0, .efound
    add x26, x26, 16
    b .eloop
.efound:
    ldr x27, [x26, 8]
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x2, 16
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_unsigned
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .unsup
    orr x0, x27, x0, lsl 5
    b .emit_w

.not_exc:
    // ==== 4. MRS / MSR ====
    cmp x21, 2
    b.ne .not_mrs
    mov x0, x20
    adr x1, .k_mrs
    bl sys.streq
    cbz x0, .chk_msr_e
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_SYS
    b.ne .unsup
    movz x0, 0xd530, lsl 16
    ldr x1, [x23, AO_B]
    ldr x2, [x22, AO_B]
    orr x0, x0, x1, lsl 5
    orr x0, x0, x2
    b .emit_w

.chk_msr_e:
    mov x0, x20
    adr x1, .k_msr
    bl sys.streq
    cbz x0, .not_mrs
    ldr x4, [x22, AO_KIND]
    ldr x5, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .msr_pstate
    cmp x5, AOP_REG
    b.ne .msr_pstate
    ldr x6, [x22, AO_A]
    cmp x6, RCLS_SYS
    b.ne .unsup
    ldr x6, [x23, AO_A]
    cmp x6, RCLS_X
    b.ne .unsup
    movz x0, 0xd510, lsl 16
    ldr x1, [x22, AO_B]
    ldr x2, [x23, AO_B]
    orr x0, x0, x1, lsl 5
    orr x0, x0, x2
    b .emit_w
.msr_pstate:
    cmp x5, AOP_IMM
    b.ne .unsup
    ldr x26, [x22, AO_B]
    cmp x4, AOP_BARRIER
    b.eq .mp_go
    ldr x26, [x22, AO_C]
.mp_go:
    mov x0, x26
    adr x1, .k_spsel
    bl sys.strcaseeq
    cbnz x0, .mp_sp
    mov x0, x26
    adr x1, .k_daifset
    bl sys.strcaseeq
    cbnz x0, .mp_ds
    mov x0, x26
    adr x1, .k_daifclr
    bl sys.strcaseeq
    cbz x0, .unsup
    mov x26, 3
    mov x27, 7
    b .mp_em
.mp_ds:
    mov x26, 3
    mov x27, 6
    b .mp_em
.mp_sp:
    mov x26, 0
    mov x27, 5
.mp_em:
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 15
    b.gt .unsup
    movz x1, 0x401f
    movk x1, 0xd500, lsl 16
    orr x1, x1, x26, lsl 16
    orr x1, x1, x0, lsl 8
    orr x0, x1, x27, lsl 5
    b .emit_w

.not_mrs:
    // ==== 4b. System maintenance ops: ic / dc / tlbi / at ====
    cmp x21, 1
    b.eq .try_sysop
    cmp x21, 2
    b.ne .not_sysop
.try_sysop:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_BARRIER
    b.ne .not_sysop
    adr x26, a64_sysop_tbl
.so_loop:
    ldr x1, [x26]
    cbz x1, .not_sysop
    mov x0, x20
    bl sys.streq
    cbz x0, .so_next
    ldr x0, [x22, AO_B]
    ldr x1, [x26, 8]
    bl sys.strcaseeq
    cbz x0, .so_next
    ldr x4, [x26, 24]           // has_rt (0 or 1)
    cbnz x4, .so_with_rt
    cmp x21, 1
    b.ne .unsup
    ldr x0, [x26, 16]
    b .emit_w
.so_with_rt:
    cmp x21, 2
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x0, [x26, 16]
    ldr x1, [x23, AO_B]
    orr x0, x0, x1
    b .emit_w
.so_next:
    add x26, x26, 32
    b .so_loop

.not_sysop:
    // ==== 4c. Generic SYS / SYSL ====
    // sys #op1, cN, cM, #op2 {, Xt} (4 or 5 ops)
    // sysl Xt, #op1, cN, cM, #op2   (5 ops)
    mov x0, x20
    adr x1, .k_sys
    bl sys.streq
    cbnz x0, .do_sys_gen
    mov x0, x20
    adr x1, .k_sysl
    bl sys.streq
    cbz x0, .not_sys_gen
    // sysl Xt, #op1, cN, cM, #op2
    cmp x21, 5
    b.ne .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x27, [x22, AO_B]        // Rt
    mov x26, 1                  // L=1
    // Shift operand pointers: op1=op[1](x23), cN=op[2](x24), cM=op[3](x25), op2=op[4]
    mov x0, x19
    mov x1, 4
    bl op_ptr
    mov x15, x0                 // op2 ptr
    mov x12, x23                // op1 ptr
    mov x13, x24                // cN ptr
    mov x14, x25                // cM ptr
    b .sys_enc_go
.do_sys_gen:
    cmp x21, 4
    b.eq .sys_no_xt
    cmp x21, 5
    b.ne .unsup
    mov x0, x19
    mov x1, 4
    bl op_ptr
    ldr x4, [x0, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x0, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x27, [x0, AO_B]         // Rt
    b .sys_set_ptrs
.sys_no_xt:
    mov x27, 31                 // default Rt=xzr
.sys_set_ptrs:
    mov x26, 0                  // L=0
    mov x12, x22                // op1 ptr
    mov x13, x23                // cN ptr
    mov x14, x24                // cM ptr
    mov x15, x25                // op2 ptr
.sys_enc_go:
    ldr x4, [x12, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x13, AO_KIND]
    cmp x4, AOP_BARRIER
    b.ne .unsup
    ldr x4, [x14, AO_KIND]
    cmp x4, AOP_BARRIER
    b.ne .unsup
    ldr x4, [x15, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    // Parse cN and cM
    stp x12, x14, [sp, -32]!
    str x15, [sp, 16]
    ldr x0, [x13, AO_B]
    bl parse_creg
    mov x9, x0                  // cN
    ldp x12, x14, [sp]
    cmp x9, 0
    b.lt .sys_bad_pop
    str x9, [sp, 24]
    ldr x0, [x14, AO_B]
    bl parse_creg
    mov x10, x0                 // cM
    ldr x9, [sp, 24]
    ldp x12, x14, [sp]
    ldr x15, [sp, 16]
    add sp, sp, 32
    cmp x10, 0
    b.lt .unsup
    // Eval op1 and op2
    stp x9, x10, [sp, -32]!
    str x15, [sp, 16]
    ldr x0, [x12, AO_E]
    bl expr.eval
    mov x11, x0                 // op1
    ldr x15, [sp, 16]
    ldp x9, x10, [sp], 32
    cbz x3, .done
    cmp x11, 0
    b.lt .unsup
    cmp x11, 7
    b.gt .unsup
    stp x9, x10, [sp, -32]!
    str x11, [sp, 16]
    ldr x0, [x15, AO_E]
    bl expr.eval
    mov x12, x0                 // op2
    ldr x11, [sp, 16]
    ldp x9, x10, [sp], 32
    cbz x3, .done
    cmp x12, 0
    b.lt .unsup
    cmp x12, 7
    b.gt .unsup
    // 0xd5080000 | (L<<21) | (op1<<16) | (cN<<12) | (cM<<8) | (op2<<5) | Rt
    movz x0, 0xd508, lsl 16
    orr x0, x0, x26, lsl 21
    orr x0, x0, x11, lsl 16
    orr x0, x0, x9, lsl 12
    orr x0, x0, x10, lsl 8
    orr x0, x0, x12, lsl 5
    orr x0, x0, x27
    b .emit_w
.sys_bad_pop:
    add sp, sp, 32
    b .unsup

.not_sys_gen:
    // ==== 5. Branches (b, bl, b.cond, cbz, cbnz, tbz, tbnz, br, blr, ret Xn) ====
    cmp x21, 1
    b.ne .not_br1
    // b / bl
    mov x0, x20
    adr x1, .k_b
    bl sys.streq
    cbnz x0, .do_b
    mov x0, x20
    adr x1, .k_bl
    bl sys.streq
    cbnz x0, .do_bl
    // b.cond
    ldrb w4, [x20]
    cmp w4, 'b'
    b.ne .chk_reg_br
    ldrb w4, [x20, 1]
    cmp w4, '.'
    b.ne .chk_reg_br
    add x0, x20, 2
    bl parse_cond
    cmp x0, 0
    b.lt .unsup
    mov x26, x0
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_E]
    mov x1, 19
    ldr x2, [x19, AI_FILE]
    ldr x3, [x22, AO_LINE]
    mov x4, elf64_obj.R_AARCH64_CONDBR19
    bl enc_branch_rel
    cbz x1, .done
    movz x4, 0x5400, lsl 16
    and x0, x0, 0x7ffff
    orr x0, x4, x0, lsl 5
    orr x0, x0, x26
    b .emit_w

.do_b:
    movz x26, 0x1400, lsl 16
    mov x27, elf64_obj.R_AARCH64_JUMP26
    b .do_b_bl
.do_bl:
    movz x26, 0x9400, lsl 16
    mov x27, elf64_obj.R_AARCH64_CALL26
.do_b_bl:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_E]
    mov x1, 26
    ldr x2, [x19, AI_FILE]
    ldr x3, [x22, AO_LINE]
    mov x4, x27
    bl enc_branch_rel
    cbz x1, .done
    and x0, x0, 0x3ffffff
    orr x0, x26, x0
    b .emit_w

.chk_reg_br:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .not_br1
    // setf8 / setf16 Wn (RCLS_W)
    mov x0, x20
    adr x1, .k_setf8
    bl sys.streq
    cbnz x0, .do_setf8
    mov x0, x20
    adr x1, .k_setf16
    bl sys.streq
    cbnz x0, .do_setf16
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .not_br1
    b .chk_reg_br_x
.do_setf8:
    movz x0, 0x080d
    movk x0, 0x3a00, lsl 16
    b .setf_go
.do_setf16:
    movz x0, 0x480d
    movk x0, 0x3a00, lsl 16
.setf_go:
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 5
    b .emit_w
.chk_reg_br_x:
    mov x0, x20
    adr x1, .k_br
    bl sys.streq
    cbnz x0, .do_br
    mov x0, x20
    adr x1, .k_blr
    bl sys.streq
    cbnz x0, .do_blr
    mov x0, x20
    adr x1, .k_ret
    bl sys.streq
    cbnz x0, .do_ret_r
    // 1-op PAuth: braaz/brabz/blraaz/blrabz/paciza..autdzb/xpaci/xpacd
    adr x26, .pauth1_tbl
.pa1_lp:
    ldr x1, [x26]
    cbz x1, .not_br1
    mov x0, x20
    bl sys.streq
    cbnz x0, .pa1_hit
    add x26, x26, 24
    b .pa1_lp
.pa1_hit:
    ldr x0, [x26, 8]            // base_word
    ldr x1, [x26, 16]           // reg_shift (0 or 5)
    ldr x2, [x22, AO_B]
    lsl x2, x2, x1
    orr x0, x0, x2
    b .emit_w
.do_ret_r:
    movz x0, 0xd65f, lsl 16
    b .em_rbr
.do_br:  movz x0, 0xd61f, lsl 16
    b .em_rbr
.do_blr: movz x0, 0xd63f, lsl 16
.em_rbr:
    ldr x1, [x22, AO_B]
    orr x0, x0, x1, lsl 5
    b .emit_w

.not_br1:
    // cbz / cbnz
    cmp x21, 2
    b.ne .not_cbz
    mov x0, x20
    adr x1, .k_cbz
    bl sys.streq
    cbnz x0, .do_cbz
    mov x0, x20
    adr x1, .k_cbnz
    bl sys.streq
    cbz x0, .not_cbz
    mov x26, 1
    b .cbz_go
.do_cbz:
    mov x26, 0
.cbz_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x23, AO_E]
    mov x1, 19
    ldr x2, [x19, AI_FILE]
    ldr x3, [x23, AO_LINE]
    mov x4, elf64_obj.R_AARCH64_CONDBR19
    bl enc_branch_rel
    cbz x1, .done
    mov x27, x0
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    movz x4, 0x3400, lsl 16
    orr x0, x0, x4
    orr x0, x0, x26, lsl 24
    and x27, x27, 0x7ffff
    orr x0, x0, x27, lsl 5
    ldr x6, [x22, AO_B]
    orr x0, x0, x6
    b .emit_w

.not_cbz:
    // tbz / tbnz
    cmp x21, 3
    b.ne .not_tbz
    mov x0, x20
    adr x1, .k_tbz
    bl sys.streq
    cbnz x0, .do_tbz
    mov x0, x20
    adr x1, .k_tbnz
    bl sys.streq
    cbz x0, .not_tbz
    mov x26, 1
    b .tbz_go
.do_tbz:
    mov x26, 0
.tbz_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x27, x0                 // bitnum
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x4, 32
    cbz x0, .tbz_bchk
    mov x4, 64
.tbz_bchk:
    cmp x27, 0
    b.lt .unsup
    cmp x27, x4
    b.ge .unsup
    ldr x0, [x24, AO_E]
    mov x1, 14
    ldr x2, [x19, AI_FILE]
    ldr x3, [x24, AO_LINE]
    mov x4, elf64_obj.R_AARCH64_TSTBR14
    bl enc_branch_rel
    cbz x1, .done
    and x0, x0, 0x3fff
    lsr x4, x27, 5
    and x4, x4, 1               // b5
    and x5, x27, 31             // b40
    lsl x4, x4, 31
    movz x6, 0x3600, lsl 16
    orr x4, x4, x6
    orr x4, x4, x26, lsl 24
    orr x4, x4, x5, lsl 19
    orr x4, x4, x0, lsl 5
    ldr x7, [x22, AO_B]
    orr x0, x4, x7
    b .emit_w

.not_tbz:
    // ==== 6. ADR / ADRP ====
    cmp x21, 2
    b.ne .not_adr
    mov x0, x20
    adr x1, .k_adr
    bl sys.streq
    cbnz x0, .do_adr
    mov x0, x20
    adr x1, .k_adrp
    bl sys.streq
    cbz x0, .not_adr
    mov x26, 1
    b .adr_go
.do_adr:
    mov x26, 0
.adr_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    // Check explicit got(sym) or relocatable symbol on adr/adrp
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .adr_chk_sym
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.ne .unsup
    cbz x26, .unsup             // got() only valid with adrp
    cmp x4, sapphire.RELOC_OP_GOT
    b.ne .unsup
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    cmp x2, 0
    b.lt .unsup
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    mov x1, elf64_obj.R_AARCH64_ADR_GOT_PAGE
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    b .adr_enc
.adr_chk_sym:
    stp x0, x1, [sp, -16]!
    ldr x0, [x28, sapphire.ST_EV_RSYM]
    eor x1, x26, 1              // is_pc_rel = !is_adrp
    bl core.symbol_needs_reloc
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .adr_local
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    mov x1, elf64_obj.R_AARCH64_ADR_PREL_LO21
    mov x5, elf64_obj.R_AARCH64_ADR_PREL_PG_HI21
    cmp x26, 0
    csel x1, x5, x1, ne
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    b .adr_enc
.adr_local:
    ldr x4, [x28, sapphire.ST_CUR_DOLLAR]
    cbnz x26, .adrp_calc
    subs x0, x0, x4
    sbc x1, x1, xzr
    b .adr_chk
.adrp_calc:
    and x0, x0, ~0xfff
    and x4, x4, ~0xfff
    subs x0, x0, x4
    sbc x1, x1, xzr
    lsr x0, x0, 12
    lsl x5, x1, 52
    orr x0, x0, x5
    asr x1, x1, 12
.adr_chk:
    mov x2, 21
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_signed
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .unsup
.adr_enc:
    and x5, x0, 3               // immlo
    lsr x6, x0, 2
    and x6, x6, 0x7ffff         // immhi
    lsl x0, x26, 31
    orr x0, x0, x5, lsl 29
    movz x8, 0x1000, lsl 16
    orr x0, x0, x8
    orr x0, x0, x6, lsl 5
    ldr x9, [x22, AO_B]
    orr x0, x0, x9
    b .emit_w

.not_adr:
    // ==== 7. MOV / MOVZ / MOVN / MOVK / MVN ====
    mov x0, x20
    adr x1, .k_mov
    bl sys.streq
    cbz x0, .not_mov
    cmp x21, 2
    b.ne .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x5, [x23, AO_KIND]
    cmp x5, AOP_REG
    b.eq .mov_reg
    cmp x5, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbnz x0, .mov_imm_zr
    ldr x0, [x22, AO_A]
    bl is_sp_gp
    cbz x0, .unsup
    // mov sp/wsp, #bitmask -> orr sp/wsp, xzr/wzr, #bitmask
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x26, x0                 // sf
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    cbnz x26, .mov_sp_imm64
    // 32-bit W: must fit in signed or unsigned 32-bit
    cbnz x1, .mov_sp_imm32_neg
    lsr x4, x0, 32
    cbnz x4, .unsup
    b .mov_sp_imm_ok
.mov_sp_imm32_neg:
    cmn x1, 1
    b.ne .unsup
    asr x4, x0, 31
    cmn x4, 1
    b.ne .unsup
    b .mov_sp_imm_ok
.mov_sp_imm64:
    cbz x1, .mov_sp_imm_ok
    cmn x1, 1
    b.ne .unsup
.mov_sp_imm_ok:
    mov x1, 32
    mov x2, 64
    cmp x26, 0
    csel x1, x1, x2, eq
    bl encode_bitmask
    cbz x0, .unsup
    lsl x0, x26, 31
    movz x4, 0x3200, lsl 16     // opc=1 (orr)
    orr x0, x0, x4
    orr x0, x0, x1, lsl 22      // N
    orr x0, x0, x2, lsl 16      // immr
    orr x0, x0, x3, lsl 10      // imms
    orr x0, x0, 31 << 5         // Rn = xzr/wzr
    orr x0, x0, 31              // Rd = sp/wsp
    b .emit_w
.mov_imm_zr:
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x26, x0                 // sf
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    cbnz x26, .mov_zr_imm64
    // 32-bit W: must fit in signed or unsigned 32-bit
    cbnz x1, .mov_zr_imm32_neg
    lsr x4, x0, 32
    cbnz x4, .unsup
    b .mov_zr_imm_ok
.mov_zr_imm32_neg:
    cmn x1, 1
    b.ne .unsup
    asr x4, x0, 31
    cmn x4, 1
    b.ne .unsup
    b .mov_zr_imm_ok
.mov_zr_imm64:
    cbz x1, .mov_zr_imm_ok
    cmn x1, 1
    b.ne .unsup
.mov_zr_imm_ok:
    mov x2, x0                  // val
    mov x0, x26
    ldr x1, [x22, AO_B]
    ldr x3, [x19, AI_FILE]
    ldr x4, [x23, AO_LINE]
    bl enc_mov_imm
    cbnz x1, .emit_w
    b .done
.mov_reg:
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x26, x0
    ldr x0, [x23, AO_A]
    bl is_r64
    cmp x0, x26
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, RCLS_SP
    b.eq .mov_sp
    cmp x4, RCLS_WSP
    b.eq .mov_sp
    cmp x5, RCLS_SP
    b.eq .mov_sp
    cmp x5, RCLS_WSP
    b.eq .mov_sp
    // orr Rd, ZR, Rm
    lsl x0, x26, 31
    movz x1, 0x2a00, lsl 16
    orr x0, x0, x1
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.mov_sp:
    // mov sp/wsp <-> xzr/wzr is invalid (rd==31 with RCLS_X/W or rn==31 with RCLS_X/W)
    cmp x4, RCLS_X
    b.eq .mov_sp_chk_d
    cmp x4, RCLS_W
    b.ne .mov_sp_chk_s
.mov_sp_chk_d:
    ldr x2, [x22, AO_B]
    cmp x2, 31
    b.eq .unsup
.mov_sp_chk_s:
    cmp x5, RCLS_X
    b.eq .mov_sp_chk_s2
    cmp x5, RCLS_W
    b.ne .mov_sp_em
.mov_sp_chk_s2:
    ldr x2, [x23, AO_B]
    cmp x2, 31
    b.eq .unsup
.mov_sp_em:
    // add Rd, Rn, #0
    lsl x0, x26, 31
    movz x1, 0x1100, lsl 16
    orr x0, x0, x1
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_mov:
    // movz / movn / movk
    mov x26, -1
    mov x0, x20
    adr x1, .k_movn
    bl sys.streq
    cbnz x0, .mw_n
    mov x0, x20
    adr x1, .k_movz
    bl sys.streq
    cbnz x0, .mw_z
    mov x0, x20
    adr x1, .k_movk
    bl sys.streq
    cbz x0, .not_mw
    mov x26, 3
    b .mw_go
.mw_z: mov x26, 2
    b .mw_go
.mw_n: mov x26, 0
.mw_go:
    cmp x21, 2
    b.lt .unsup
    cmp x21, 3
    b.gt .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x27, x0                 // sf
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0                  // imm16
    cmp x9, 0
    b.lt .unsup
    movz x4, 0xffff
    cmp x9, x4
    b.gt .unsup
    mov x10, 0                  // hw = 0
    cmp x21, 3
    b.ne .mw_em
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_MOD
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cmp x4, AMOD_LSL
    b.ne .unsup
    ldr x0, [x24, AO_B]
    cbz x0, .unsup
    str x9, [sp, -16]!
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    // Shift must be 0 or 16 (W) or 0, 16, 32, 48 (X)
    tst x0, 15
    b.ne .unsup
    cmp x0, 0
    b.lt .unsup
    mov x4, 16
    cbz x27, .mw_shchk
    mov x4, 48
.mw_shchk:
    cmp x0, x4
    b.gt .unsup
    lsr x10, x0, 4
.mw_em:
    lsl x0, x27, 31
    orr x0, x0, x26, lsl 29
    movz x1, 0x1280, lsl 16
    orr x0, x0, x1
    orr x0, x0, x10, lsl 21
    and x9, x9, 0xffff
    orr x0, x0, x9, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_mw:
    // mvn Rd, Rm {, shift}
    mov x0, x20
    adr x1, .k_mvn
    bl sys.streq
    cbz x0, .not_mvn
    cmp x21, 2
    b.lt .unsup
    cmp x21, 3
    b.gt .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x26, x0                 // sf
    mov x27, 0                  // sh
    mov x9, 0                   // amt
    cmp x21, 3
    b.ne .mvn_em
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_MOD
    b.ne .unsup
    ldr x0, [x24, AO_A]
    bl mod_to_shift
    cmp x0, 0
    b.lt .unsup
    mov x27, x0
    ldr x0, [x24, AO_B]
    cbz x0, .unsup
    bl expr.eval
    cbz x3, .done
    mov x9, x0
    mov x10, 32
    cbz x26, .mvn_shchk
    mov x10, 64
.mvn_shchk:
    cmp x9, 0
    b.lt .unsup
    cmp x9, x10
    b.ge .unsup
.mvn_em:
    lsl x0, x26, 31
    movz x1, 0x2a20, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x9, lsl 10
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_mvn:
    // ==== 8. ADD/ADDS/SUB/SUBS/CMP/CMN/NEG/NEGS/ADC/ADCS/SBC/SBCS ====
    mov x0, x20
    adr x1, .k_add
    bl sys.streq
    cbnz x0, .do_add
    mov x0, x20
    adr x1, .k_adds
    bl sys.streq
    cbnz x0, .do_adds
    mov x0, x20
    adr x1, .k_sub
    bl sys.streq
    cbnz x0, .do_sub
    mov x0, x20
    adr x1, .k_subs
    bl sys.streq
    cbnz x0, .do_subs
    mov x0, x20
    adr x1, .k_cmp
    bl sys.streq
    cbnz x0, .do_cmp
    mov x0, x20
    adr x1, .k_cmn
    bl sys.streq
    cbnz x0, .do_cmn
    b .not_addsub
.do_add:  mov x0, x19
    mov x1, 0
    mov x2, 0
    mov x3, 0
    b .do_as_call
.do_adds: mov x0, x19
    mov x1, 0
    mov x2, 1
    mov x3, 0
    b .do_as_call
.do_sub:  mov x0, x19
    mov x1, 1
    mov x2, 0
    mov x3, 0
    b .do_as_call
.do_subs: mov x0, x19
    mov x1, 1
    mov x2, 1
    mov x3, 0
    b .do_as_call
.do_cmp:  mov x0, x19
    mov x1, 1
    mov x2, 1
    mov x3, 1
    b .do_as_call
.do_cmn:  mov x0, x19
    mov x1, 0
    mov x2, 1
    mov x3, 1
.do_as_call:
    ldr x26, [x28, sapphire.ST_ERR_COUNT]
    bl enc_add_sub
    cbnz x1, .emit_w
    ldr x4, [x28, sapphire.ST_ERR_COUNT]
    cmp x4, x26
    b.eq .unsup                 // never silently drop malformed add/sub/cmp!
    b .done

.not_addsub:
    // neg / negs
    mov x0, x20
    adr x1, .k_neg
    bl sys.streq
    cbnz x0, .do_neg
    mov x0, x20
    adr x1, .k_negs
    bl sys.streq
    cbnz x0, .do_negs
    b .not_neg
.do_neg:  mov x26, 0
    b .neg_go
.do_negs: mov x26, 1
.neg_go:
    cmp x21, 2
    b.lt .unsup
    cmp x21, 3
    b.gt .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x9, x0                  // sf
    mov x10, 0                  // shift type
    mov x11, 0                  // shift amt
    cmp x21, 3
    b.ne .neg_em
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_MOD
    b.ne .unsup
    ldr x0, [x24, AO_A]
    str x9, [sp, -16]!
    bl mod_to_shift
    ldr x9, [sp], 16
    cmp x0, 0
    b.lt .unsup
    cmp x0, 2
    b.gt .unsup                 // ror not valid on neg/negs
    mov x10, x0
    ldr x0, [x24, AO_B]
    cbz x0, .unsup
    stp x9, x10, [sp, -16]!
    bl expr.eval
    ldp x9, x10, [sp], 16
    cbz x3, .done
    mov x11, x0
    mov x12, 32
    cbz x9, .neg_shchk
    mov x12, 64
.neg_shchk:
    cmp x11, 0
    b.lt .unsup
    cmp x11, x12
    b.ge .unsup
.neg_em:
    lsl x0, x9, 31
    movz x1, 0x4b00, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 29
    orr x0, x0, x10, lsl 22
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x11, lsl 10
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_neg:
    // ngc / ngcs (2-op alias of sbc/sbcs with Rn=xzr/wzr)
    cmp x21, 2
    b.ne .not_ngc
    mov x0, x20
    adr x1, .k_ngc
    bl sys.streq
    cbnz x0, .a_ngc
    mov x0, x20
    adr x1, .k_ngcs
    bl sys.streq
    cbnz x0, .a_ngcs
    b .not_ngc
.a_ngc:  mov x27, 0
    b .ngc_go
.a_ngcs: mov x27, 1
.ngc_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .ngc_w_ok
    cmp x4, RCLS_W
    b.ne .unsup
.ngc_w_ok:
    mov x0, x4
    bl is_r64
    lsl x0, x0, 31
    movz x1, 0x5a00, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 29
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_ngc:
    // adc/adcs/sbc/sbcs
    cmp x21, 3
    b.ne .not_adc
    mov x0, x20
    adr x1, .k_adc
    bl sys.streq
    cbnz x0, .a_adc
    mov x0, x20
    adr x1, .k_adcs
    bl sys.streq
    cbnz x0, .a_adcs
    mov x0, x20
    adr x1, .k_sbc
    bl sys.streq
    cbnz x0, .a_sbc
    mov x0, x20
    adr x1, .k_sbcs
    bl sys.streq
    cbnz x0, .a_sbcs
    b .not_adc
.a_adc:  mov x26, 0
    mov x27, 0
    b .adc_go
.a_adcs: mov x26, 0
    mov x27, 1
    b .adc_go
.a_sbc:  mov x26, 1
    mov x27, 0
    b .adc_go
.a_sbcs: mov x26, 1
    mov x27, 1
.adc_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    orr x0, x0, x26, lsl 30
    orr x0, x0, x27, lsl 29
    movz x1, 0x1a00, lsl 16
    orr x0, x0, x1
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_adc:
    // ==== 9. Logical: and/bic/orr/orn/eor/eon/ands/bics/tst ====
    adr x26, .log_tbl
.lloop:
    ldr x1, [x26]
    cbz x1, .not_log
    mov x0, x20
    bl sys.streq
    cbnz x0, .lfound
    add x26, x26, 24
    b .lloop
.lfound:
    // [x26+8]=opc (0..3), [x26+16]=flags (bit0=inv, bit1=tst)
    ldr x27, [x26, 8]           // opc
    ldr x26, [x26, 16]          // lflags
    tst x26, 2                  // is_tst?
    b.ne .log_tst
    cmp x21, 3
    b.lt .unsup
    cmp x21, 4
    b.gt .unsup
    mov x9, x22                 // rd_op = o0
    mov x10, x23                // rn_op = o1
    mov x11, x24                // src2_op = o2
    mov x12, 0
    cmp x21, 4
    b.ne .log_go
    mov x12, x25                // mod_op = o3
    b .log_go
.log_tst:
    cmp x21, 2
    b.lt .unsup
    cmp x21, 3
    b.gt .unsup
    mov x9, 0                   // rd = ZR
    mov x10, x22                // rn_op = o0
    mov x11, x23                // src2_op = o1
    mov x12, 0
    cmp x21, 3
    b.ne .log_go
    mov x12, x24                // mod_op = o2
.log_go:
    ldr x4, [x10, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    cbz x9, .log_chk_mod
    ldr x4, [x9, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
.log_chk_mod:
    cbz x12, .log_regs_ok
    ldr x4, [x12, AO_KIND]
    cmp x4, AOP_MOD
    b.ne .unsup
.log_regs_ok:
    // Rn must be X or W (never SP/WSP)
    ldr x4, [x10, AO_A]
    cmp x4, RCLS_X
    b.eq .log_rn_ok
    cmp x4, RCLS_W
    b.ne .unsup
.log_rn_ok:
    stp x9, x10, [sp, -32]!
    stp x11, x12, [sp, 16]
    ldr x0, [x10, AO_A]
    bl is_r64
    mov x8, x0                  // sf
    ldp x11, x12, [sp, 16]
    ldp x9, x10, [sp], 32
    mov x13, 31                 // rd_num default ZR
    cbz x9, .log_got_rd
    // Check Rd width matches sf
    stp x8, x9, [sp, -32]!
    stp x10, x11, [sp, 16]
    ldr x0, [x9, AO_A]
    bl is_r64
    mov x4, x0
    ldp x10, x11, [sp, 16]
    ldp x8, x9, [sp], 32
    cmp x4, x8
    b.ne .unsup
    ldr x13, [x9, AO_B]
.log_got_rd:
    ldr x14, [x10, AO_B]        // rn_num
    ldr x4, [x11, AO_KIND]
    cmp x4, AOP_IMM
    b.eq .log_imm_chk
    cmp x4, AOP_REG
    b.ne .unsup
    // Shifted register: Rd (if present) and Rm must be X/W (never SP/WSP) and match sf
    cbz x9, .log_sh_rdok
    ldr x4, [x9, AO_A]
    cmp x4, RCLS_X
    b.eq .log_sh_rdok
    cmp x4, RCLS_W
    b.ne .unsup
.log_sh_rdok:
    ldr x4, [x11, AO_A]
    cmp x4, RCLS_X
    b.eq .log_rm_clsok
    cmp x4, RCLS_W
    b.ne .unsup
.log_rm_clsok:
    stp x8, x11, [sp, -32]!
    stp x13, x14, [sp, 16]
    mov x0, x4
    bl is_r64
    mov x5, x0
    ldp x13, x14, [sp, 16]
    ldp x8, x11, [sp], 32
    cmp x5, x8
    b.ne .unsup
    // Shifted register
    mov x15, 0                  // sh
    mov x16, 0                  // amt
    cbz x12, .log_sh_em
    stp x8, x11, [sp, -48]!
    stp x13, x14, [sp, 16]
    str x12, [sp, 32]
    ldr x0, [x12, AO_A]
    bl mod_to_shift
    mov x15, x0
    ldr x12, [sp, 32]
    cmp x15, 0
    b.lt .log_sh_bad_pop
    ldr x0, [x12, AO_B]
    cbz x0, .log_sh_bad_pop
    str x15, [sp, 32]
    bl expr.eval
    ldr x15, [sp, 32]
    ldp x13, x14, [sp, 16]
    ldp x8, x11, [sp], 48
    cbz x3, .done
    mov x16, x0
    mov x17, 32
    cbz x8, .log_sh_rng
    mov x17, 64
.log_sh_rng:
    cmp x16, 0
    b.lt .unsup
    cmp x16, x17
    b.ge .unsup
.log_sh_em:
    lsl x0, x8, 31
    orr x0, x0, x27, lsl 29
    movz x1, 0x0a00, lsl 16
    orr x0, x0, x1
    orr x0, x0, x15, lsl 22
    and x2, x26, 1
    orr x0, x0, x2, lsl 21
    ldr x3, [x11, AO_B]
    orr x0, x0, x3, lsl 16
    orr x0, x0, x16, lsl 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x13
    b .emit_w
.log_sh_bad_pop:
    add sp, sp, 48
    b .unsup

.log_imm_chk:
    // No shift modifier allowed on logical immediate
    cbnz x12, .unsup
    // Logical immediate: if ands (opc==3), Rd cannot be SP/WSP;
    // if and/orr/eor (opc!=3), Rd=31 must be SP/WSP, never XZR/WZR!
    cmp x27, 3
    b.ne .log_imm_nonflags
    cbz x9, .log_imm
    ldr x4, [x9, AO_A]
    cmp x4, RCLS_SP
    b.eq .unsup
    cmp x4, RCLS_WSP
    b.eq .unsup
    b .log_imm
.log_imm_nonflags:
    cbz x9, .log_imm
    cmp x13, 31
    b.ne .log_imm
    ldr x4, [x9, AO_A]
    cmp x4, RCLS_SP
    b.eq .log_imm
    cmp x4, RCLS_WSP
    b.ne .unsup
.log_imm:
    tst x26, 1
    b.eq .log_imm_ok
    // Allow bic (opc=0) and bics (opc=3) with inverted bitmask immediate
    cbz x27, .log_imm_ok
    cmp x27, 3
    b.ne .unsup
.log_imm_ok:
    stp x8, x13, [sp, -32]!
    str x14, [sp, 16]
    ldr x0, [x11, AO_E]
    bl expr.eval
    ldr x14, [sp, 16]
    ldp x8, x13, [sp], 32
    cbz x3, .done
    // Check 32-bit / 64-bit immediate width fit
    cbnz x8, .log_imm_w64
    cbnz x1, .log_imm_w32_neg
    lsr x4, x0, 32
    cbnz x4, .unsup
    b .log_imm_wok
.log_imm_w32_neg:
    cmn x1, 1
    b.ne .unsup
    asr x4, x0, 31
    cmn x4, 1
    b.ne .unsup
    b .log_imm_wok
.log_imm_w64:
    cbz x1, .log_imm_wok
    cmn x1, 1
    b.ne .unsup
.log_imm_wok:
    tst x26, 1
    b.eq .log_imm_noinv
    mvn x0, x0
.log_imm_noinv:
    mov x1, 32
    mov x2, 64
    cmp x8, 0
    csel x1, x1, x2, eq
    stp x8, x13, [sp, -32]!
    str x14, [sp, 16]
    bl encode_bitmask
    ldr x14, [sp, 16]
    ldp x8, x13, [sp], 32
    cbz x0, .unsup
    lsl x0, x8, 31
    orr x0, x0, x27, lsl 29
    movz x4, 0x1200, lsl 16
    orr x0, x0, x4
    orr x0, x0, x1, lsl 22
    orr x0, x0, x2, lsl 16
    orr x0, x0, x3, lsl 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x13
    b .emit_w

.not_log:
    // ==== 10. Shifts (lsl/lsr/asr/ror imm or reg) & div/mul/madd/msub/1-src ====
    cmp x21, 3
    b.ne .not_3op
    // lsl / lsr / asr / ror
    mov x26, -1
    mov x0, x20
    adr x1, .k_lsl
    bl sys.streq
    cbnz x0, .sh_0
    mov x0, x20
    adr x1, .k_lsr
    bl sys.streq
    cbnz x0, .sh_1
    mov x0, x20
    adr x1, .k_asr
    bl sys.streq
    cbnz x0, .sh_2
    mov x0, x20
    adr x1, .k_ror
    bl sys.streq
    cbnz x0, .sh_3
    mov x0, x20
    adr x1, .k_lslv
    bl sys.streq
    cbnz x0, .shv_0
    mov x0, x20
    adr x1, .k_lsrv
    bl sys.streq
    cbnz x0, .shv_1
    mov x0, x20
    adr x1, .k_asrv
    bl sys.streq
    cbnz x0, .shv_2
    mov x0, x20
    adr x1, .k_rorv
    bl sys.streq
    cbnz x0, .shv_3
    b .chk_divmul
.shv_0: mov x26, 0
    b .shv_go
.shv_1: mov x26, 1
    b .shv_go
.shv_2: mov x26, 2
    b .shv_go
.shv_3: mov x26, 3
.shv_go:
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x27, x0
    b .sh_reg
.sh_0: mov x26, 0
    b .sh_go
.sh_1: mov x26, 1
    b .sh_go
.sh_2: mov x26, 2
    b .sh_go
.sh_3: mov x26, 3
.sh_go:
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .sh_w_ok
    cmp x4, RCLS_W
    b.ne .unsup
.sh_w_ok:
    mov x0, x4
    bl is_r64
    mov x27, x0                 // sf
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.eq .sh_reg
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x24, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0                  // sh
    mov x10, 32
    mov x11, 64
    cmp x27, 0
    csel x10, x10, x11, eq      // w
    cmp x9, 0
    b.lt .unsup
    cmp x9, x10
    b.ge .unsup
    cmp x26, 3
    b.eq .sh_ror_imm
    cmp x26, 0
    b.eq .sh_lsl_imm
    // lsr (opc=2) / asr (opc=0)
    mov x11, 2
    cmp x26, 2
    csel x11, xzr, x11, eq
    sub x12, x10, 1             // imms = w - 1
    b .sh_bf_em
.sh_lsl_imm:
    mov x11, 2
    sub x12, x10, 1
    sub x12, x12, x9            // imms = w - 1 - sh
    sub x13, x10, x9
    udiv x14, x13, x10
    msub x9, x14, x10, x13      // immr = (w - sh) % w
.sh_bf_em:
    lsl x0, x27, 31
    orr x0, x0, x11, lsl 29
    movz x1, 0x1300, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    orr x0, x0, x9, lsl 16
    orr x0, x0, x12, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.sh_ror_imm:
    lsl x0, x27, 31
    movz x1, 0x1380, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x9, lsl 10
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.sh_reg:
    add x26, x26, 8             // 8=lslv, 9=lsrv, 10=asrv, 11=rorv
    b .dp2_em

.chk_divmul:
    mov x0, x20
    adr x1, .k_udiv
    bl sys.streq
    cbnz x0, .dm_udiv
    mov x0, x20
    adr x1, .k_sdiv
    bl sys.streq
    cbnz x0, .dm_sdiv
    mov x0, x20
    adr x1, .k_mul
    bl sys.streq
    cbnz x0, .dm_mul
    mov x0, x20
    adr x1, .k_mneg
    bl sys.streq
    cbnz x0, .dm_mneg
    mov x0, x20
    adr x1, .k_umulh
    bl sys.streq
    cbnz x0, .dm_umulh
    mov x0, x20
    adr x1, .k_smulh
    bl sys.streq
    cbnz x0, .dm_smulh
    mov x0, x20
    adr x1, .k_smull
    bl sys.streq
    cbnz x0, .dm_smull
    mov x0, x20
    adr x1, .k_umull
    bl sys.streq
    cbnz x0, .dm_umull
    mov x0, x20
    adr x1, .k_smnegl
    bl sys.streq
    cbnz x0, .dm_smnegl
    mov x0, x20
    adr x1, .k_umnegl
    bl sys.streq
    cbnz x0, .dm_umnegl
    // bfc Rd, #lsb, #width (3 ops: REG, IMM, IMM)
    mov x0, x20
    adr x1, .k_bfc
    bl sys.streq
    cbnz x0, .do_bfc
    // rmif Xn, #shift, #mask (3 ops: REG(X), IMM(0..63), IMM(0..15))
    mov x0, x20
    adr x1, .k_rmif
    bl sys.streq
    cbnz x0, .do_rmif
    // pacga Xd, Xn, Xm|sp (3 ops: REG, REG, REG)
    mov x0, x20
    adr x1, .k_pacga
    bl sys.streq
    cbnz x0, .do_pacga
    // crc32[c]{b,h,w,x} (3 ops: REG, REG, REG)
    adr x26, .crc_tbl
.crc_lp:
    ldr x1, [x26]
    cbz x1, .not_3op
    mov x0, x20
    bl sys.streq
    cbnz x0, .crc_hit
    add x26, x26, 16
    b .crc_lp
.crc_hit:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x27, [x26, 8]           // base_word (includes sf<<31, C<<12, sz<<10)
    tst x27, 1 << 31
    b.ne .crc_rm_x
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    b .crc_em
.crc_rm_x:
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
.crc_em:
    mov x0, x27
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_pacga:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_SP
    b.eq .pacga_ok
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x24, AO_B]
    cmp x4, 31
    b.eq .unsup
.pacga_ok:
    movz x0, 0x3000
    movk x0, 0x9ac0, lsl 16
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_bfc:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.eq .bfc_w_ok
    cmp x4, RCLS_W
    b.ne .unsup
.bfc_w_ok:
    mov x0, x4
    bl is_r64
    mov x27, x0                 // sf
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0                  // lsb
    str x9, [sp, -16]!
    ldr x0, [x24, AO_E]
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    mov x10, x0                 // width
    mov x11, 32
    cbz x27, .bfc_chk
    mov x11, 64
.bfc_chk:
    cmp x9, 0
    b.lt .unsup
    cmp x10, 1
    b.lt .unsup
    add x12, x9, x10
    cmp x12, x11
    b.gt .unsup
    sub x13, x11, x9
    udiv x14, x13, x11
    msub x9, x14, x11, x13      // immr = (w - lsb) % w
    sub x10, x10, 1             // imms = width - 1
    lsl x0, x27, 31
    movz x1, 0x3300, lsl 16     // opc=1 (bfm)
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    orr x0, x0, x9, lsl 16
    orr x0, x0, x10, lsl 10
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_rmif:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x23, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0                  // shift 0..63
    cmp x9, 0
    b.lt .unsup
    cmp x9, 63
    b.gt .unsup
    str x9, [sp, -16]!
    ldr x0, [x24, AO_E]
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    mov x10, x0                 // mask 0..15
    cmp x10, 0
    b.lt .unsup
    cmp x10, 15
    b.gt .unsup
    movz x0, 0x0400
    movk x0, 0xba00, lsl 16
    orr x0, x0, x9, lsl 15
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 5
    orr x0, x0, x10
    b .emit_w
.dm_smull:  mov x26, 0
    mov x27, 0
    b .mull_em
.dm_smnegl: mov x26, 0
    mov x27, 1
    b .mull_em
.dm_umull:  mov x26, 1
    mov x27, 0
    b .mull_em
.dm_umnegl: mov x26, 1
    mov x27, 1
.mull_em:
    // Xd, Wn, Wm
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    movz x0, 0x9b20, lsl 16
    orr x0, x0, x26, lsl 23
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x27, lsl 15
    orr x0, x0, 31 << 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.dm_udiv: mov x26, 2
    b .dp2_prep
.dm_sdiv: mov x26, 3
.dp2_prep:
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x27, x0
.dp2_em:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    lsl x0, x27, 31
    movz x1, 0x1ac0, lsl 16
    orr x0, x0, x1
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x26, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.dm_mul:  mov x26, 0
    b .mul_em
.dm_mneg: mov x26, 1
.mul_em:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    movz x1, 0x1b00, lsl 16
    orr x0, x0, x1
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x26, lsl 15
    orr x0, x0, 31 << 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.dm_umulh: movz x0, 0x7c00
    movk x0, 0x9bc0, lsl 16
    b .mulh_em
.dm_smulh: movz x0, 0x7c00
    movk x0, 0x9b40, lsl 16
.mulh_em:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_3op:
    // madd / msub / smaddl / smsubl / umaddl / umsubl / extr (4 ops)
    cmp x21, 4
    b.ne .not_madd
    mov x0, x20
    adr x1, .k_extr
    bl sys.streq
    cbnz x0, .do_extr
    mov x0, x20
    adr x1, .k_madd
    bl sys.streq
    cbnz x0, .do_madd
    mov x0, x20
    adr x1, .k_msub
    bl sys.streq
    cbnz x0, .do_msub
    mov x0, x20
    adr x1, .k_smaddl
    bl sys.streq
    cbnz x0, .do_smaddl
    mov x0, x20
    adr x1, .k_smsubl
    bl sys.streq
    cbnz x0, .do_smsubl
    mov x0, x20
    adr x1, .k_umaddl
    bl sys.streq
    cbnz x0, .do_umaddl
    mov x0, x20
    adr x1, .k_umsubl
    bl sys.streq
    cbnz x0, .do_umsubl
    b .not_madd
.do_extr:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x25, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .extr_w_ok
    cmp x4, RCLS_W
    b.ne .unsup
.extr_w_ok:
    mov x0, x4
    bl is_r64
    mov x27, x0
    ldr x0, [x25, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0
    mov x10, 32
    cbz x27, .extr_rng
    mov x10, 64
.extr_rng:
    cmp x9, 0
    b.lt .unsup
    cmp x9, x10
    b.ge .unsup
    lsl x0, x27, 31
    movz x1, 0x1380, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x9, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_smaddl: mov x26, 0
    mov x27, 0
    b .maddl_go
.do_smsubl: mov x26, 0
    mov x27, 1
    b .maddl_go
.do_umaddl: mov x26, 1
    mov x27, 0
    b .maddl_go
.do_umsubl: mov x26, 1
    mov x27, 1
.maddl_go:
    // Xd, Wn, Wm, Xa
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    ldr x4, [x25, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    movz x0, 0x9b20, lsl 16
    orr x0, x0, x26, lsl 23
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x27, lsl 15
    ldr x2, [x25, AO_B]
    orr x0, x0, x2, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_madd: mov x26, 0
    b .madd_go
.do_msub: mov x26, 1
.madd_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x25, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x25, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    movz x1, 0x1b00, lsl 16
    orr x0, x0, x1
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x26, lsl 15
    ldr x2, [x25, AO_B]
    orr x0, x0, x2, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_madd:
    // 1-source: rbit/rev16/rev32/rev/clz/cls & sxtb/sxth/sxtw/uxtb/uxth (2 ops)
    cmp x21, 2
    b.ne .not_1src
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .not_1src
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .not_1src
    mov x0, x20
    adr x1, .k_rbit
    bl sys.streq
    cbnz x0, .o1_0
    mov x0, x20
    adr x1, .k_rev16
    bl sys.streq
    cbnz x0, .o1_1
    mov x0, x20
    adr x1, .k_rev32
    bl sys.streq
    cbnz x0, .o1_2
    mov x0, x20
    adr x1, .k_rev
    bl sys.streq
    cbnz x0, .o1_rev
    mov x0, x20
    adr x1, .k_clz
    bl sys.streq
    cbnz x0, .o1_4
    mov x0, x20
    adr x1, .k_cls
    bl sys.streq
    cbnz x0, .o1_5
    mov x0, x20
    adr x1, .k_sxtb
    bl sys.streq
    cbnz x0, .ext_sb
    mov x0, x20
    adr x1, .k_sxth
    bl sys.streq
    cbnz x0, .ext_sh
    mov x0, x20
    adr x1, .k_sxtw
    bl sys.streq
    cbnz x0, .ext_sw
    mov x0, x20
    adr x1, .k_uxtb
    bl sys.streq
    cbnz x0, .ext_ub
    mov x0, x20
    adr x1, .k_uxth
    bl sys.streq
    cbnz x0, .ext_uh
    // 2-op PAuth: pacia..autdb (Xd, Xn|sp) & braa/brab/blraa/blrab (Xn, Xm|sp)
    adr x26, .pauth2_tbl
.pa2_lp:
    ldr x1, [x26]
    cbz x1, .not_1src
    mov x0, x20
    bl sys.streq
    cbnz x0, .pa2_hit
    add x26, x26, 24
    b .pa2_lp
.pa2_hit:
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_SP
    b.eq .pa2_ok
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x4, [x23, AO_B]
    cmp x4, 31
    b.eq .unsup
.pa2_ok:
    ldr x0, [x26, 8]            // base_word
    ldr x4, [x26, 16]           // flags: 0=op0->Rd(0),op1->Rn(5); 1=op0->Rn(5),op1->Rm(0)
    ldr x1, [x22, AO_B]
    ldr x2, [x23, AO_B]
    cbnz x4, .pa2_br
    orr x0, x0, x2, lsl 5
    orr x0, x0, x1
    b .emit_w
.pa2_br:
    orr x0, x0, x1, lsl 5
    orr x0, x0, x2
    b .emit_w
.o1_0: mov x26, 0
    b .o1_go
.o1_1: mov x26, 1
    b .o1_go
.o1_2:
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup                 // rev32 is 64-bit only
    mov x26, 2
    b .o1_go
.o1_4: mov x26, 4
    b .o1_go
.o1_5: mov x26, 5
    b .o1_go
.o1_rev:
    ldr x0, [x22, AO_A]
    bl is_r64
    add x26, x0, 2
.o1_go:
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    movz x1, 0x5ac0, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.ext_sb: mov x26, 0
    mov x27, 7
    b .ext_go
.ext_sh: mov x26, 0
    mov x27, 15
    b .ext_go
.ext_sw: mov x26, 0
    mov x27, 31
    b .ext_go
.ext_ub: mov x26, 2
    mov x27, 7
    b .ext_go
.ext_uh: mov x26, 2
    mov x27, 15
.ext_go:
    // Source operand must be W (never X/SP/WSP)
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup
    // Destination must be X or W (never SP/WSP)
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    // sxtw requires X destination
    cmp x27, 31
    b.ne .ext_chk_u
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
.ext_chk_u:
    // uxtb/uxth (x26 == 2) always encode as 32-bit ubfm (sf=0, N=0) even for Xd
    mov x9, 0
    cmp x26, 2
    b.eq .ext_em
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x9, x0
.ext_em:
    lsl x0, x9, 31
    orr x0, x0, x26, lsl 29
    movz x1, 0x1300, lsl 16
    orr x0, x0, x1
    orr x0, x0, x9, lsl 22
    orr x0, x0, x27, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_1src:
    // ==== 10b. Bitfield (sbfm/bfm/ubfm/sbfx/ubfx/sbfiz/ubfiz/bfi/bfxil) ====
    cmp x21, 4
    b.ne .not_bf
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .not_bf
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .not_bf
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .not_bf
    ldr x4, [x25, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .not_bf
    // Lookup in .bf_tbl: {name, (mode<<8)|opc}, mode: 0=raw, 1=x(extract), 2=iz(insert)
    adr x26, .bf_tbl
.bf_lp:
    ldr x1, [x26]
    cbz x1, .not_bf
    mov x0, x20
    bl sys.streq
    cbnz x0, .bf_hit
    add x26, x26, 16
    b .bf_lp
.bf_hit:
    ldr x26, [x26, 8]           // (mode<<8)|opc
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .bf_w_ok
    cmp x4, RCLS_W
    b.ne .unsup
.bf_w_ok:
    mov x0, x4
    bl is_r64
    mov x27, x0                 // sf
    ldr x0, [x24, AO_E]
    bl expr.eval
    cbz x3, .done
    mov x9, x0                  // a
    str x9, [sp, -16]!
    ldr x0, [x25, AO_E]
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    mov x10, x0                 // b
    mov x11, 32
    mov x12, 64
    cmp x27, 0
    csel x11, x11, x12, eq      // w
    lsr x13, x26, 8             // mode
    and x14, x26, 3             // opc
    cmp x13, 1
    b.eq .bf_m1
    cmp x13, 2
    b.eq .bf_m2
    // mode 0: immr = a, imms = b
    cmp x9, 0
    b.lt .unsup
    cmp x10, 0
    b.lt .unsup
    b .bf_chk
.bf_m1:
    // extract: a >= 0, b >= 1, a + b <= w; immr = a, imms = a + b - 1
    cmp x9, 0
    b.lt .unsup
    cmp x10, 1
    b.lt .unsup
    add x10, x9, x10
    cmp x10, x11
    b.gt .unsup
    sub x10, x10, 1
    b .bf_chk
.bf_m2:
    // insert: a >= 0, b >= 1, a + b <= w; immr = (w - a) % w, imms = b - 1
    cmp x9, 0
    b.lt .unsup
    cmp x10, 1
    b.lt .unsup
    add x15, x9, x10
    cmp x15, x11
    b.gt .unsup
    sub x15, x11, x9
    udiv x16, x15, x11
    msub x9, x16, x11, x15
    sub x10, x10, 1
.bf_chk:
    cmp x9, x11
    b.hs .unsup
    cmp x10, x11
    b.hs .unsup
    lsl x0, x27, 31
    orr x0, x0, x14, lsl 29
    movz x1, 0x1300, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    orr x0, x0, x9, lsl 16
    orr x0, x0, x10, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_bf:
    // ==== 11. Conditional select / cset / ccmp ====
    mov x0, x20
    adr x1, .k_cset
    bl sys.streq
    cbnz x0, .do_cset
    mov x0, x20
    adr x1, .k_csetm
    bl sys.streq
    cbnz x0, .do_csetm
    mov x0, x20
    adr x1, .k_cinc
    bl sys.streq
    cbnz x0, .do_cinc
    mov x0, x20
    adr x1, .k_cinv
    bl sys.streq
    cbnz x0, .do_cinv
    mov x0, x20
    adr x1, .k_cneg
    bl sys.streq
    cbnz x0, .do_cneg
    mov x0, x20
    adr x1, .k_csel
    bl sys.streq
    cbnz x0, .do_csel
    mov x0, x20
    adr x1, .k_csinc
    bl sys.streq
    cbnz x0, .do_csinc
    mov x0, x20
    adr x1, .k_csinv
    bl sys.streq
    cbnz x0, .do_csinv
    mov x0, x20
    adr x1, .k_csneg
    bl sys.streq
    cbnz x0, .do_csneg
    mov x0, x20
    adr x1, .k_ccmp
    bl sys.streq
    cbnz x0, .do_ccmp
    mov x0, x20
    adr x1, .k_ccmn
    bl sys.streq
    cbnz x0, .do_ccmn
    b .not_csel
.do_cset:  mov x26, 0
    mov x27, 1
    b .cset_go
.do_csetm: mov x26, 1
    mov x27, 0
.cset_go:
    cmp x21, 2
    b.ne .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x2, [x23, AO_A]
    cmp x2, 14
    b.ge .unsup                 // al (14) and nv (15) invalid on cset/csetm
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    orr x0, x0, x26, lsl 30
    movz x1, 0x1a80, lsl 16
    orr x0, x0, x1
    orr x0, x0, 31 << 16
    ldr x2, [x23, AO_A]
    eor x2, x2, 1
    orr x0, x0, x2, lsl 12
    orr x0, x0, x27, lsl 10
    orr x0, x0, 31 << 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_cinc:
    mov x26, 0
    mov x27, 1
    b .cinc_go
.do_cinv:
    mov x26, 1
    mov x27, 0
    b .cinc_go
.do_cneg:
    mov x26, 1
    mov x27, 1
.cinc_go:
    cmp x21, 3
    b.ne .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x3, [x24, AO_A]
    cmp x3, 14
    b.ge .unsup                 // al (14) and nv (15) invalid on cinc/cinv/cneg
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    mov x0, x4
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    orr x0, x0, x26, lsl 30
    movz x1, 0x1a80, lsl 16
    orr x0, x0, x1
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x3, [x24, AO_A]
    eor x3, x3, 1
    orr x0, x0, x3, lsl 12
    orr x0, x0, x27, lsl 10
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_csel:  mov x26, 0
    mov x27, 0
    b .csel_go
.do_csinc: mov x26, 0
    mov x27, 1
    b .csel_go
.do_csinv: mov x26, 1
    mov x27, 0
    b .csel_go
.do_csneg: mov x26, 1
    mov x27, 1
.csel_go:
    cmp x21, 4
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .csel_ok
    cmp x4, RCLS_W
    b.ne .unsup
.csel_ok:
    ldr x0, [x22, AO_A]
    bl is_r64
    lsl x0, x0, 31
    orr x0, x0, x26, lsl 30
    movz x1, 0x1a80, lsl 16
    orr x0, x0, x1
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x25, AO_A]
    orr x0, x0, x2, lsl 12
    orr x0, x0, x27, lsl 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_ccmp: mov x26, 1
    b .ccmp_go
.do_ccmn: mov x26, 0
.ccmp_go:
    cmp x21, 4
    b.ne .unsup
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x24, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 15
    b.gt .unsup
    mov x27, x0                 // nzcv
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x9, x0                  // sf
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.eq .ccmp_imm
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    lsl x0, x9, 31
    orr x0, x0, x26, lsl 30
    movz x1, 0x3a40, lsl 16
    orr x0, x0, x1
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 16
    ldr x2, [x25, AO_A]
    orr x0, x0, x2, lsl 12
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 5
    orr x0, x0, x27
    b .emit_w
.ccmp_imm:
    str x9, [sp, -16]!
    ldr x0, [x23, AO_E]
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 31
    b.gt .unsup
    mov x4, x0
    lsl x0, x9, 31
    orr x0, x0, x26, lsl 30
    movz x1, 0x3a40, lsl 16
    orr x0, x0, x1
    orr x0, x0, x4, lsl 16
    ldr x2, [x25, AO_A]
    orr x0, x0, x2, lsl 12
    orr x0, x0, 1 << 11
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 5
    orr x0, x0, x27
    b .emit_w

.not_csel:
    // ==== 12. Loads & Stores ====
    // Pair: ldp/stp/ldpsw/ldnp/stnp
    cmp x21, 3
    b.ne .not_pair
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_MEM
    b.ne .not_pair
    mov x0, x20
    adr x1, .k_ldp
    bl sys.streq
    cbnz x0, .pr_ldp
    mov x0, x20
    adr x1, .k_stp
    bl sys.streq
    cbnz x0, .pr_stp
    mov x0, x20
    adr x1, .k_ldpsw
    bl sys.streq
    cbnz x0, .pr_sw
    mov x0, x20
    adr x1, .k_ldnp
    bl sys.streq
    cbnz x0, .pr_ldnp
    mov x0, x20
    adr x1, .k_stnp
    bl sys.streq
    cbnz x0, .pr_stnp
    b .not_pair
.pr_ldp:  mov x26, 1
    mov x27, 0
    b .pr_go
.pr_stp:  mov x26, 0
    mov x27, 0
    b .pr_go
.pr_sw:   mov x26, 1
    mov x27, 2
    b .pr_go
.pr_ldnp: mov x26, 1
    mov x27, 1
    b .pr_go
.pr_stnp: mov x26, 0
    mov x27, 1
.pr_go:
    // Validate Rt and Rt2 are both X or both W (and X for ldpsw)
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .pr_cls_ok
    cmp x4, RCLS_W
    b.ne .unsup
    cmp x27, 2                  // ldpsw requires X
    b.eq .unsup
.pr_cls_ok:
    mov x0, x4
    bl is_r64
    mov x9, x0                  // r64
    // opc: sw->1, r64->2, else 0
    mov x10, 0
    cmp x27, 2
    b.eq .pr_opc1
    lsl x10, x9, 1
    b .pr_scale
.pr_opc1:
    mov x10, 1
.pr_scale:
    mov x11, 4
    mov x12, 8
    cmp x10, 2
    csel x11, x12, x11, eq      // scale = 4 or 8
    mov x12, 0                  // off = 0
    ldr x0, [x24, AO_E]
    cbz x0, .pr_got_off
    stp x10, x11, [sp, -16]!
    bl expr.eval
    ldp x10, x11, [sp], 16
    cbz x3, .done
    mov x12, x0
.pr_got_off:
    // Check alignment: off % scale == 0
    sub x4, x11, 1
    tst x12, x4
    b.ne .unsup
    sdiv x13, x12, x11
    // Check signed 7-bit range: -64 .. 63
    cmn x13, 64
    b.lt .unsup
    cmp x13, 63
    b.gt .unsup
    and x13, x13, 0x7f          // imm7
    ldr x14, [x24, AO_A]        // mem_mode
    cmp x14, AMEM_REG
    b.eq .unsup
    mov x15, 2                  // signed offset
    cmp x27, 1
    b.eq .pr_nt
    cmp x14, AMEM_POST
    b.eq .pr_post
    cmp x14, AMEM_PRE
    b.eq .pr_pre
    b .pr_chk_unpred
.pr_nt:
    cbnz x14, .unsup            // ldnp/stnp allow offset mode only
    mov x15, 0
    b .pr_chk_unpred
.pr_post: mov x15, 1
    b .pr_chk_unpred
.pr_pre:  mov x15, 3
.pr_chk_unpred:
    // Constrained unpredictable checks:
    // 1. Load pair (ldp/ldpsw/ldnp): Rt == Rt2
    ldr x4, [x22, AO_B]         // Rt
    ldr x5, [x23, AO_B]         // Rt2
    ldr x6, [x24, AO_B]         // Rn
    cbz x26, .pr_chk_wb
    cmp x4, x5
    b.eq .unsup
.pr_chk_wb:
    // 2. Writeback (pre/post): (Rt == Rn || Rt2 == Rn) && Rn != 31
    cmp x15, 1
    b.eq .pr_wb_reg
    cmp x15, 3
    b.ne .pr_em
.pr_wb_reg:
    cmp x6, 31
    b.eq .pr_em
    cmp x4, x6
    b.eq .unsup
    cmp x5, x6
    b.eq .unsup
.pr_em:
    lsl x0, x10, 30
    movz x1, 0x2800, lsl 16
    orr x0, x0, x1
    orr x0, x0, x15, lsl 23
    orr x0, x0, x26, lsl 22
    orr x0, x0, x13, lsl 15
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 10
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_pair:
    // LSE CASP (5 ops: Rs, Rs+1, Rt, Rt+1, [Rn])
    cmp x21, 5
    b.ne .not_casp
    mov x0, x19
    mov x1, 4
    bl op_ptr
    mov x15, x0                 // mem op4
    ldr x4, [x15, AO_KIND]
    cmp x4, AOP_MEM
    b.ne .unsup
    ldr x4, [x15, AO_A]
    cbnz x4, .unsup
    ldr x4, [x15, AO_E]
    cbnz x4, .unsup
    mov x0, x20
    str x15, [sp, -16]!
    bl parse_lse_mnem
    ldr x15, [sp], 16
    cmp x0, 2                   // kind==2 (casp)
    b.ne .unsup
    // x2=L(acq), x3=o0(rel)
    mov x26, x2
    mov x27, x3
    // Validate 4 regs: all X or all W; Rs even & Rs2==Rs+1; Rt even & Rt2==Rt+1
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x25, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    ldr x5, [x25, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .casp_cls_ok
    cmp x4, RCLS_W
    b.ne .unsup
.casp_cls_ok:
    ldr x6, [x22, AO_B]         // Rs
    ldr x7, [x23, AO_B]         // Rs+1
    tst x6, 1
    b.ne .unsup
    add x8, x6, 1
    cmp x7, x8
    b.ne .unsup
    ldr x8, [x24, AO_B]         // Rt
    ldr x9, [x25, AO_B]         // Rt+1
    tst x8, 1
    b.ne .unsup
    add x10, x8, 1
    cmp x9, x10
    b.ne .unsup
    mov x0, x4
    stp x6, x8, [sp, -32]!
    str x15, [sp, 16]
    bl is_r64
    mov x9, x0                  // sz = 0(W) or 1(X)
    ldr x15, [sp, 16]
    ldp x6, x8, [sp], 32
    lsl x0, x9, 30
    movz x1, 0x7c00
    movk x1, 0x0820, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 22
    orr x0, x0, x6, lsl 16
    orr x0, x0, x27, lsl 15
    ldr x2, [x15, AO_B]
    orr x0, x0, x2, lsl 5
    orr x0, x0, x8
    b .emit_w

.not_casp:
    // Exclusive store pair: stxp / stlxp Ws, Rt, Rt2, [Rn] (4 ops)
    cmp x21, 4
    b.ne .not_stxp
    ldr x4, [x25, AO_KIND]
    cmp x4, AOP_MEM
    b.ne .not_stxp
    mov x0, x20
    adr x1, .k_stxp
    bl sys.streq
    cbnz x0, .ex_stxp
    mov x0, x20
    adr x1, .k_stlxp
    bl sys.streq
    cbnz x0, .ex_stlxp
    b .not_stxp
.ex_stxp:  mov x26, 0
    b .stxp_go
.ex_stlxp: mov x26, 1
.stxp_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup                 // status reg must be W
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    ldr x5, [x24, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .stxp_ok
    cmp x4, RCLS_W
    b.ne .unsup
.stxp_ok:
    ldr x6, [x25, AO_A]
    cbnz x6, .unsup             // must be [Rn] or [Rn, #0] (no pre/post/reg)
    ldr x0, [x25, AO_E]
    cbz x0, .stxp_off_ok
    str x4, [sp, -16]!
    bl expr.eval
    ldr x4, [sp], 16
    cbz x3, .done
    orr x0, x0, x1
    cbnz x0, .unsup
.stxp_off_ok:
    // Unpredictable checks: Ws==Rt || Ws==Rt2 || (Ws==Rn && Rn!=31)
    ldr x6, [x22, AO_B]         // Ws
    ldr x7, [x23, AO_B]         // Rt
    ldr x8, [x24, AO_B]         // Rt2
    ldr x10, [x25, AO_B]        // Rn
    cmp x6, 31
    b.eq .stxp_enc
    cmp x6, x7
    b.eq .unsup
    cmp x6, x8
    b.eq .unsup
    cmp x6, x10
    b.eq .unsup
.stxp_enc:
    mov x0, x4
    bl is_r64
    add x9, x0, 2               // sz = 2 or 3
    lsl x0, x9, 30
    movz x1, 0x0820, lsl 16
    orr x0, x0, x1
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x26, lsl 15
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 10
    ldr x2, [x25, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x23, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_stxp:
    // Exclusive load pair: ldxp / ldaxp Rt, Rt2, [Rn] (3 ops)
    // Exclusive store: stxr/stlxr/stxrb/stxrh/stlxrb/stlxrh (3 ops)
    cmp x21, 3
    b.ne .not_stxr
    ldr x4, [x24, AO_KIND]
    cmp x4, AOP_MEM
    b.ne .not_stxr
    mov x0, x20
    adr x1, .k_ldxp
    bl sys.streq
    cbnz x0, .ex_ldxp
    mov x0, x20
    adr x1, .k_ldaxp
    bl sys.streq
    cbnz x0, .ex_ldaxp
    mov x0, x20
    adr x1, .k_stxr
    bl sys.streq
    cbnz x0, .ex_stxr
    mov x0, x20
    adr x1, .k_stlxr
    bl sys.streq
    cbnz x0, .ex_stlxr
    mov x0, x20
    adr x1, .k_stxrb
    bl sys.streq
    cbnz x0, .ex_stxrb
    mov x0, x20
    adr x1, .k_stxrh
    bl sys.streq
    cbnz x0, .ex_stxrh
    mov x0, x20
    adr x1, .k_stlxrb
    bl sys.streq
    cbnz x0, .ex_stlxrb
    mov x0, x20
    adr x1, .k_stlxrh
    bl sys.streq
    cbnz x0, .ex_stlxrh
    // LSE 3-op: cas* / ld<op>* / swp* Rs, Rt, [Rn]
    mov x0, x20
    bl parse_lse_mnem
    cbz x0, .not_stxr
    cmp x0, 1
    b.eq .lse3_go
    cmp x0, 3
    b.eq .lse3_go
    cmp x0, 5
    b.ne .not_stxr
.lse3_go:
    // x0=kind(1=cas,3=ldop,5=swp), x1=opc, x2=A, x3=R, x4=fixed_sz(0,1,9)
    mov x9, x0
    mov x10, x1
    mov x26, x2
    mov x27, x3
    mov x11, x4
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x24, AO_A]
    cbnz x4, .unsup
    ldr x4, [x24, AO_E]
    cbnz x4, .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x11, 9
    b.ne .lse3_bh
    cmp x4, RCLS_X
    b.eq .lse3_szx
    cmp x4, RCLS_W
    b.ne .unsup
    mov x11, 2
    b .lse3_enc
.lse3_szx:
    mov x11, 3
    b .lse3_enc
.lse3_bh:
    cmp x4, RCLS_W
    b.ne .unsup
.lse3_enc:
    cmp x9, 1
    b.eq .lse3_cas
    // ld<op> (kind==3) or swp (kind==5)
    lsl x0, x11, 30
    movz x1, 0x3820, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 23
    orr x0, x0, x27, lsl 22
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 16
    cmp x9, 5
    b.eq .lse3_swp
    orr x0, x0, x10, lsl 12
    b .lse3_tail
.lse3_swp:
    orr x0, x0, 1 << 15
.lse3_tail:
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x23, AO_B]
    orr x0, x0, x2
    b .emit_w
.lse3_cas:
    lsl x0, x11, 30
    movz x1, 0x7c00
    movk x1, 0x08a0, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 22
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x27, lsl 15
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x23, AO_B]
    orr x0, x0, x2
    b .emit_w
.ex_ldxp:  mov x26, 0
    b .ldxp_go
.ex_ldaxp: mov x26, 1
.ldxp_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    ldr x5, [x23, AO_A]
    cmp x4, x5
    b.ne .unsup
    cmp x4, RCLS_X
    b.eq .ldxp_ok
    cmp x4, RCLS_W
    b.ne .unsup
.ldxp_ok:
    ldr x6, [x24, AO_A]
    cbnz x6, .unsup
    ldr x0, [x24, AO_E]
    cbz x0, .ldxp_off_ok
    str x4, [sp, -16]!
    bl expr.eval
    ldr x4, [sp], 16
    cbz x3, .done
    orr x0, x0, x1
    cbnz x0, .unsup
.ldxp_off_ok:
    // Unpredictable: Rt == Rt2
    ldr x6, [x22, AO_B]
    ldr x7, [x23, AO_B]
    cmp x6, x7
    b.eq .unsup
    mov x0, x4
    bl is_r64
    add x9, x0, 2               // sz = 2 or 3
    lsl x0, x9, 30
    movz x1, 0x087f, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 15
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 10
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.ex_stxr:   mov x26, 0
    mov x9, 9
    b .stxr_go
.ex_stlxr:  mov x26, 1
    mov x9, 9
    b .stxr_go
.ex_stxrb:  mov x26, 0
    mov x9, 0
    b .stxr_go
.ex_stxrh:  mov x26, 0
    mov x9, 1
    b .stxr_go
.ex_stlxrb: mov x26, 1
    mov x9, 0
    b .stxr_go
.ex_stlxrh: mov x26, 1
    mov x9, 1
.stxr_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup                 // status reg must be W
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x6, [x24, AO_A]
    cbnz x6, .unsup
    ldr x0, [x24, AO_E]
    cbz x0, .stxr_off_ok
    str x9, [sp, -16]!
    bl expr.eval
    ldr x9, [sp], 16
    cbz x3, .done
    orr x0, x0, x1
    cbnz x0, .unsup
.stxr_off_ok:
    // Unpredictable checks: Ws==Rt || (Ws==Rn && Rn!=31)
    ldr x6, [x22, AO_B]
    ldr x7, [x23, AO_B]
    ldr x8, [x24, AO_B]
    cmp x6, 31
    b.eq .stxr_sz
    cmp x6, x7
    b.eq .unsup
    cmp x6, x8
    b.eq .unsup
.stxr_sz:
    cmp x9, 9
    b.ne .stxr_bh
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_X
    b.eq .stxr_sz_ok
    cmp x4, RCLS_W
    b.ne .unsup
.stxr_sz_ok:
    mov x0, x4
    bl is_r64
    add x9, x0, 2               // sz = 2 or 3
    b .stxr_em
.stxr_bh:
    ldr x4, [x23, AO_A]
    cmp x4, RCLS_W
    b.ne .unsup                 // byte/half store value must be W
.stxr_em:
    lsl x0, x9, 30
    movz x1, 0x0800, lsl 16
    orr x0, x0, x1
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x26, lsl 15
    orr x0, x0, 31 << 10
    ldr x2, [x24, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x23, AO_B]
    orr x0, x0, x2
    b .emit_w

.not_stxr:
    // PRFM / PRFUM (2 ops)
    cmp x21, 2
    b.ne .unsup
    mov x26, 0                  // 0=prfm, 1=prfum
    mov x0, x20
    adr x1, .k_prfm
    bl sys.streq
    cbnz x0, .prfm_parse_op0
    mov x0, x20
    adr x1, .k_prfum
    bl sys.streq
    cbz x0, .not_prfm
    mov x26, 1
.prfm_parse_op0:
    // Parse prfop into x15 (0..31)
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_BARRIER
    b.eq .prfm_named
    cmp x4, AOP_IMM
    b.ne .unsup
    ldr x0, [x22, AO_E]
    bl expr.eval
    cbz x3, .done
    cmp x0, 0
    b.lt .unsup
    cmp x0, 31
    b.gt .unsup
    mov x15, x0
    b .prfm_op2
.prfm_named:
    ldr x0, [x22, AO_B]
    bl parse_prfop
    cmp x0, 0
    b.lt .unsup
    mov x15, x0
.prfm_op2:
    cbnz x26, .prfum_go
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.eq .prfm_lit
    cmp x4, AOP_MEM
    b.ne .unsup
    ldr x13, [x23, AO_A]        // mem_mode
    ldr x14, [x23, AO_B]        // rn
    mov x10, 3                  // size = 3
    mov x11, 2                  // opc = 2
    cmp x13, AMEM_REG
    b.eq .ls_reg
    cbnz x13, .unsup            // pre/post not valid on prfm
    mov x16, 0
    ldr x0, [x23, AO_E]
    cbz x0, .prfm_uoff_em
    stp x14, x15, [sp, -16]!
    bl expr.eval
    ldp x14, x15, [sp], 16
    cbz x3, .done
    mov x16, x0
    cmp x16, 0
    b.lt .prfm_auto_ur
    tst x16, 7
    b.ne .prfm_auto_ur
    lsr x16, x16, 3
    cmp x16, 4095
    b.hi .unsup
.prfm_uoff_em:
    movz x0, 0xf980, lsl 16
    orr x0, x0, x16, lsl 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w
.prfm_auto_ur:
    cmn x16, 256
    b.lt .unsup
    cmp x16, 255
    b.gt .unsup
    b .prfum_em
.prfum_go:
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_MEM
    b.ne .unsup
    ldr x13, [x23, AO_A]
    cbnz x13, .unsup            // prfum allows AMEM_OFF only
    ldr x14, [x23, AO_B]
    mov x16, 0
    ldr x0, [x23, AO_E]
    cbz x0, .prfum_em
    stp x14, x15, [sp, -16]!
    bl expr.eval
    ldp x14, x15, [sp], 16
    cbz x3, .done
    mov x16, x0
    cmn x16, 256
    b.lt .unsup
    cmp x16, 255
    b.gt .unsup
.prfum_em:
    and x16, x16, 0x1ff
    movz x0, 0xf880, lsl 16
    orr x0, x0, x16, lsl 12
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w
.prfm_lit:
    str x15, [sp, -16]!
    ldr x0, [x23, AO_E]
    mov x1, 19
    ldr x2, [x19, AI_FILE]
    ldr x3, [x23, AO_LINE]
    mov x4, elf64_obj.R_AARCH64_LD_PREL_LO19
    bl enc_branch_rel
    ldr x15, [sp], 16
    cbz x1, .done
    and x0, x0, 0x7ffff
    movz x1, 0xd800, lsl 16
    orr x1, x1, x0, lsl 5
    orr x0, x1, x15
    b .emit_w

.not_prfm:
    // Load literal: ldr/ldrsw reg, label (2 ops, o1=IMM)
    ldr x4, [x23, AO_KIND]
    cmp x4, AOP_IMM
    b.ne .chk_ls_mem
    mov x0, x20
    adr x1, .k_ldr
    bl sys.streq
    cbnz x0, .lit_ldr
    mov x0, x20
    adr x1, .k_ldrsw
    bl sys.streq
    cbnz x0, .lit_sw
    b .unsup
.lit_ldr:
    ldr x0, [x22, AO_A]
    bl is_zr_gp
    cbz x0, .unsup
    ldr x0, [x22, AO_A]
    bl is_r64
    mov x26, x0
    b .lit_go
.lit_sw:
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    mov x26, 2
.lit_go:
    ldr x0, [x23, AO_E]
    mov x1, 19
    ldr x2, [x19, AI_FILE]
    ldr x3, [x23, AO_LINE]
    mov x4, elf64_obj.R_AARCH64_LD_PREL_LO19
    bl enc_branch_rel
    cbz x1, .done
    and x0, x0, 0x7ffff
    lsl x1, x26, 30
    movz x2, 0x1800, lsl 16
    orr x1, x1, x2
    orr x1, x1, x0, lsl 5
    ldr x3, [x22, AO_B]
    orr x0, x1, x3
    b .emit_w

.chk_ls_mem:
    cmp x4, AOP_MEM
    b.ne .unsup
    // Exclusive / acquire / release (2 ops: word/dword + byte/half)
    mov x0, x20
    adr x1, .k_ldxr
    bl sys.streq
    cbnz x0, .ex_ldxr
    mov x0, x20
    adr x1, .k_ldaxr
    bl sys.streq
    cbnz x0, .ex_ldaxr
    mov x0, x20
    adr x1, .k_ldar
    bl sys.streq
    cbnz x0, .ex_ldar
    mov x0, x20
    adr x1, .k_stlr
    bl sys.streq
    cbnz x0, .ex_stlr
    mov x0, x20
    adr x1, .k_ldxrb
    bl sys.streq
    cbnz x0, .ex_ldxrb
    mov x0, x20
    adr x1, .k_ldxrh
    bl sys.streq
    cbnz x0, .ex_ldxrh
    mov x0, x20
    adr x1, .k_ldaxrb
    bl sys.streq
    cbnz x0, .ex_ldaxrb
    mov x0, x20
    adr x1, .k_ldaxrh
    bl sys.streq
    cbnz x0, .ex_ldaxrh
    mov x0, x20
    adr x1, .k_ldarb
    bl sys.streq
    cbnz x0, .ex_ldarb
    mov x0, x20
    adr x1, .k_ldarh
    bl sys.streq
    cbnz x0, .ex_ldarh
    mov x0, x20
    adr x1, .k_stlrb
    bl sys.streq
    cbnz x0, .ex_stlrb
    mov x0, x20
    adr x1, .k_stlrh
    bl sys.streq
    cbnz x0, .ex_stlrh
    // LDAPR / LDAPRB / LDAPRH (FEAT_LRCPC)
    mov x0, x20
    adr x1, .k_ldapr
    bl sys.streq
    cbnz x0, .do_ldapr
    mov x0, x20
    adr x1, .k_ldaprb
    bl sys.streq
    cbnz x0, .do_ldaprb
    mov x0, x20
    adr x1, .k_ldaprh
    bl sys.streq
    cbnz x0, .do_ldaprh
    // LDRAA / LDRAB (FEAT_PAuth)
    mov x0, x20
    adr x1, .k_ldraa
    bl sys.streq
    cbnz x0, .do_ldraa
    mov x0, x20
    adr x1, .k_ldrab
    bl sys.streq
    cbnz x0, .do_ldrab
    // LSE 2-op: st<op>[l][b|h] Rs, [Rn]
    mov x0, x20
    bl parse_lse_mnem
    cmp x0, 4
    b.eq .lse2_stop
    b .chk_single_ls
.do_ldapr:  mov x10, 9
    b .ldapr_go
.do_ldaprb: mov x10, 0
    b .ldapr_go
.do_ldaprh: mov x10, 1
.ldapr_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cbnz x4, .unsup
    ldr x0, [x23, AO_E]
    cbz x0, .ldapr_off_ok
    str x10, [sp, -16]!
    bl expr.eval
    ldr x10, [sp], 16
    cbz x3, .done
    orr x0, x0, x1
    cbnz x0, .unsup
.ldapr_off_ok:
    ldr x4, [x22, AO_A]
    cmp x10, 9
    b.ne .ldapr_bh
    cmp x4, RCLS_X
    b.eq .ldapr_szx
    cmp x4, RCLS_W
    b.ne .unsup
    mov x10, 2
    b .ldapr_em
.ldapr_szx:
    mov x10, 3
    b .ldapr_em
.ldapr_bh:
    cmp x4, RCLS_W
    b.ne .unsup
.ldapr_em:
    lsl x0, x10, 30
    movz x1, 0xc000
    movk x1, 0x38bf, lsl 16
    orr x0, x0, x1
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w
.do_ldraa: mov x26, 0
    b .ldra_go
.do_ldrab: mov x26, 1
.ldra_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.ne .unsup
    ldr x13, [x23, AO_A]        // mem_mode: AMEM_OFF(0) or AMEM_PRE(1)
    cmp x13, AMEM_PRE
    b.hi .unsup
    mov x16, 0
    ldr x0, [x23, AO_E]
    cbz x0, .ldra_got_off
    str x13, [sp, -16]!
    bl expr.eval
    ldr x13, [sp], 16
    cbz x3, .done
    mov x16, x0
.ldra_got_off:
    tst x16, 7
    b.ne .unsup                 // must be 8-byte aligned
    asr x16, x16, 3             // simm10: -512..511
    cmn x16, 512
    b.lt .unsup
    cmp x16, 511
    b.gt .unsup
    // Unpredictable check: writeback (AMEM_PRE) with Rt == Rn && Rn != 31
    ldr x14, [x23, AO_B]
    ldr x15, [x22, AO_B]
    cbz x13, .ldra_em
    cmp x14, 31
    b.eq .ldra_em
    cmp x15, x14
    b.eq .unsup
.ldra_em:
    // 0xf8200400 | (M<<23) | (S<<22) | (imm9<<12) | (W<<11) | (Rn<<5) | Rt
    movz x0, 0x0400
    movk x0, 0xf820, lsl 16
    orr x0, x0, x26, lsl 23
    lsr x4, x16, 9
    and x4, x4, 1               // S bit
    orr x0, x0, x4, lsl 22
    and x5, x16, 0x1ff          // imm9
    orr x0, x0, x5, lsl 12
    orr x0, x0, x13, lsl 11     // W bit (AMEM_PRE == 1)
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w
.lse2_stop:
    // x1=opc, x3=R, x4=fixed_sz(0,1,9)
    mov x10, x1
    mov x27, x3
    mov x11, x4
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cbnz x4, .unsup
    ldr x4, [x23, AO_E]
    cbnz x4, .unsup
    ldr x4, [x22, AO_A]
    cmp x11, 9
    b.ne .lse2_bh
    cmp x4, RCLS_X
    b.eq .lse2_szx
    cmp x4, RCLS_W
    b.ne .unsup
    mov x11, 2
    b .lse2_em
.lse2_szx:
    mov x11, 3
    b .lse2_em
.lse2_bh:
    cmp x4, RCLS_W
    b.ne .unsup
.lse2_em:
    lsl x0, x11, 30
    movz x1, 0x3820, lsl 16
    orr x0, x0, x1
    orr x0, x0, x27, lsl 22
    ldr x2, [x22, AO_B]
    orr x0, x0, x2, lsl 16
    orr x0, x0, x10, lsl 12
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    orr x0, x0, 31              // Rt = xzr/wzr
    b .emit_w
.ex_ldxr:   mov x26, 0
    mov x27, 1
    mov x9, 0
    mov x10, 9
    b .ex2_go
.ex_ldaxr:  mov x26, 0
    mov x27, 1
    mov x9, 1
    mov x10, 9
    b .ex2_go
.ex_ldar:   mov x26, 1
    mov x27, 1
    mov x9, 1
    mov x10, 9
    b .ex2_go
.ex_stlr:   mov x26, 1
    mov x27, 0
    mov x9, 1
    mov x10, 9
    b .ex2_go
.ex_ldxrb:  mov x26, 0
    mov x27, 1
    mov x9, 0
    mov x10, 0
    b .ex2_go
.ex_ldxrh:  mov x26, 0
    mov x27, 1
    mov x9, 0
    mov x10, 1
    b .ex2_go
.ex_ldaxrb: mov x26, 0
    mov x27, 1
    mov x9, 1
    mov x10, 0
    b .ex2_go
.ex_ldaxrh: mov x26, 0
    mov x27, 1
    mov x9, 1
    mov x10, 1
    b .ex2_go
.ex_ldarb:  mov x26, 1
    mov x27, 1
    mov x9, 1
    mov x10, 0
    b .ex2_go
.ex_ldarh:  mov x26, 1
    mov x27, 1
    mov x9, 1
    mov x10, 1
    b .ex2_go
.ex_stlrb:  mov x26, 1
    mov x27, 0
    mov x9, 1
    mov x10, 0
    b .ex2_go
.ex_stlrh:  mov x26, 1
    mov x27, 0
    mov x9, 1
    mov x10, 1
.ex2_go:
    ldr x4, [x22, AO_KIND]
    cmp x4, AOP_REG
    b.ne .unsup
    ldr x4, [x23, AO_A]
    cbnz x4, .unsup
    ldr x0, [x23, AO_E]
    cbz x0, .ex2_off_ok
    stp x9, x10, [sp, -16]!
    bl expr.eval
    ldp x9, x10, [sp], 16
    cbz x3, .done
    orr x0, x0, x1
    cbnz x0, .unsup
.ex2_off_ok:
    cmp x10, 9
    b.ne .ex2_bh
    ldr x0, [x22, AO_A]
    cmp x0, RCLS_X
    b.eq .ex2_sz_ok
    cmp x0, RCLS_W
    b.ne .unsup
.ex2_sz_ok:
    str x9, [sp, -16]!
    bl is_r64
    ldr x9, [sp], 16
    add x10, x0, 2
    b .ex2_em
.ex2_bh:
    ldr x0, [x22, AO_A]
    cmp x0, RCLS_W
    b.ne .unsup
.ex2_em:
    lsl x0, x10, 30
    movz x1, 0x0800, lsl 16
    orr x0, x0, x1
    orr x0, x0, x26, lsl 23
    orr x0, x0, x27, lsl 22
    orr x0, x0, 31 << 16
    orr x0, x0, x9, lsl 15
    orr x0, x0, 31 << 10
    ldr x2, [x23, AO_B]
    orr x0, x0, x2, lsl 5
    ldr x2, [x22, AO_B]
    orr x0, x0, x2
    b .emit_w

.chk_single_ls:
    adr x26, .ls_tbl
.lsloop:
    ldr x1, [x26]
    cbz x1, .unsup
    mov x0, x20
    bl sys.streq
    cbnz x0, .lsfound
    add x26, x26, 24
    b .lsloop
.lsfound:
    // [x26+8]=size (9=from Rt), [x26+16]=opc|(unscaled<<8) (opc=9 signed from Rt)
    ldr x4, [x22, AO_A]
    cmp x4, RCLS_X
    b.eq .ls_rt_cls_ok
    cmp x4, RCLS_W
    b.ne .unsup
.ls_rt_cls_ok:
    mov x0, x4
    bl is_r64
    mov x9, x0                  // r64
    ldr x10, [x26, 8]           // sz
    ldr x11, [x26, 16]
    lsr x12, x11, 8             // unscaled_only
    and x11, x11, 255           // opc
    cmp x10, 9
    b.eq .ls_sz_from_rt
    // Fixed size (0=byte, 1=half, 2=ldrsw):
    // opc==9 (ldrsb/ldrsh): both W and X legal.
    // opc==2 (ldrsw/ldursw): X only!
    // opc==0 or 1 (strb/ldrb/strh/ldrh): W only!
    cmp x11, 9
    b.eq .ls_opc_signed
    cmp x11, 2
    b.eq .ls_chk_sw
    cbnz x9, .unsup             // ldrb/strb/ldrh/strh require W
    b .ls_got_opc
.ls_chk_sw:
    cbz x9, .unsup              // ldrsw/ldursw require X
    b .ls_got_opc
.ls_sz_from_rt:
    add x10, x9, 2
    b .ls_got_opc
.ls_opc_signed:
    mov x11, 3
    sub x11, x11, x9            // r64 ? 2 : 3
.ls_got_opc:
    ldr x13, [x23, AO_A]        // mem_mode
    ldr x14, [x23, AO_B]        // rn
    ldr x15, [x22, AO_B]        // rt
    cbz x12, .ls_mode_ok
    cbnz x13, .unsup            // ldur*/stur* and ldtr*/sttr* allow AMEM_OFF only
.ls_mode_ok:
    cmp x13, AMEM_REG
    b.eq .ls_reg

    mov x16, 0                  // off
    ldr x0, [x23, AO_E]
    cbz x0, .ls_got_off
    stp x10, x11, [sp, -48]!
    stp x12, x13, [sp, 16]
    stp x14, x15, [sp, 32]
    bl expr.eval
    ldp x14, x15, [sp, 32]
    ldp x12, x13, [sp, 16]
    ldp x10, x11, [sp], 48
    cbz x3, .done
    mov x16, x0
    // Check explicit lo12(sym) / got_lo12(sym) on scalar ldr/str unsigned offset
    ldr x4, [x28, sapphire.ST_EV_ROP]
    cbz x4, .ls_chk_bare_rel
    ldr x5, [x28, sapphire.ST_OUT_FMT]
    cmp x5, sapphire.FMT_ELF64_OBJ
    b.ne .unsup
    cbnz x13, .unsup            // must be AMEM_OFF (0)
    cbnz x12, .unsup            // must not be unscaled_only
    ldr x2, [x28, sapphire.ST_EV_RSYM]
    cmp x2, 0
    b.lt .unsup
    cmp x4, sapphire.RELOC_OP_LO12
    b.eq .ls_rel_lo12
    cmp x4, sapphire.RELOC_OP_GOT_LO12
    b.ne .unsup
    cmp x10, 3
    b.ne .unsup
    cmp x11, 1
    b.ne .unsup
    mov x1, elf64_obj.R_AARCH64_LD64_GOT_LO12_NC
    b .ls_rel_em
.ls_rel_lo12:
    mov x1, elf64_obj.R_AARCH64_LDST8_ABS_LO12_NC
    cbz x10, .ls_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST16_ABS_LO12_NC
    cmp x10, 1
    b.eq .ls_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST32_ABS_LO12_NC
    cmp x10, 2
    b.eq .ls_rel_em
    mov x1, elf64_obj.R_AARCH64_LDST64_ABS_LO12_NC
.ls_rel_em:
    stp x10, x11, [sp, -32]!
    stp x14, x15, [sp, 16]
    ldr x0, [x28, sapphire.ST_CUR_STMT_OFF]
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    ldp x14, x15, [sp, 16]
    ldp x10, x11, [sp], 32
    mov x8, 0
    lsl x0, x10, 30
    movz x1, 0x3900, lsl 16
    orr x0, x0, x1
    orr x0, x0, x11, lsl 22
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w
.ls_chk_bare_rel:
    ldr x4, [x28, sapphire.ST_EV_RSYM]
    cmp x4, 0
    b.ge .unsup
.ls_got_off:
    cmp x13, AMEM_PRE
    b.eq .ls_prepost
    cmp x13, AMEM_POST
    b.eq .ls_prepost
    // Offset mode: try unsigned scaled if !unscaled_only
    cbnz x12, .ls_unsc
    cmp x16, 0
    b.lt .ls_unsc
    mov x17, 1
    lsl x17, x17, x10           // scale
    sub x8, x17, 1
    tst x16, x8
    b.ne .ls_unsc
    lsr x8, x16, x10            // imm12
    cmp x8, 4095
    b.hi .unsup
    lsl x0, x10, 30
    movz x1, 0x3900, lsl 16
    orr x0, x0, x1
    orr x0, x0, x11, lsl 22
    orr x0, x0, x8, lsl 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w
.ls_unsc:
    mov x17, 0                  // mode = 0 (unscaled)
    cmp x12, 2
    b.ne .ls_9bit
    mov x17, 2                  // mode = 2 (unprivileged ldtr*/sttr*)
    b .ls_9bit
.ls_prepost:
    // Constrained unpredictable: writeback with Rt == Rn (when Rn != 31)
    cmp x14, 31
    b.eq .ls_pp_ok
    cmp x15, x14
    b.eq .unsup
.ls_pp_ok:
    mov x17, 1
    mov x8, 3
    cmp x13, AMEM_PRE
    csel x17, x8, x17, eq
.ls_9bit:
    cmn x16, 256
    b.lt .unsup
    cmp x16, 255
    b.gt .unsup
    and x16, x16, 0x1ff
    lsl x0, x10, 30
    movz x1, 0x3800, lsl 16
    orr x0, x0, x1
    orr x0, x0, x11, lsl 22
    orr x0, x0, x16, lsl 12
    orr x0, x0, x17, lsl 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w

.ls_reg:
    ldr x0, [x23, AO_C]         // idx cls
    stp x10, x11, [sp, -32]!
    stp x14, x15, [sp, 16]
    bl is_r64
    mov x16, x0                 // idx64
    ldp x14, x15, [sp, 16]
    ldp x10, x11, [sp], 32
    add x17, x16, 2             // opt = idx64 ? 3 : 2
    mov x8, 0                   // S = 0
    ldr x0, [x23, AO_F]         // mem_mod_kind
    cbnz x0, .ls_reg_hasmod
    cbz x16, .unsup             // [Xn, Wm] without extend is invalid
    b .ls_reg_em
.ls_reg_hasmod:
    cmp x0, AMOD_LSL
    b.eq .ls_rm_lsl
    stp x10, x11, [sp, -32]!
    stp x14, x15, [sp, 16]
    bl mod_to_ext
    mov x17, x0
    ldp x14, x15, [sp, 16]
    ldp x10, x11, [sp], 32
    cmp x17, 0
    b.lt .unsup
    // Validate extend option: only uxtw(2)/sxtw(6) with W idx, or sxtx(7) with X idx
    cmp x17, 2
    b.eq .ls_ext_w
    cmp x17, 6
    b.eq .ls_ext_w
    cmp x17, 7
    b.ne .unsup
    cbz x16, .unsup             // sxtx requires X index
    b .ls_rm_amt
.ls_ext_w:
    cbnz x16, .unsup            // uxtw/sxtw require W index
    b .ls_rm_amt
.ls_rm_lsl:
    cbz x16, .unsup             // lsl requires X index
    ldr x0, [x23, AO_G]
    cbz x0, .unsup              // lsl requires explicit shift amount
.ls_rm_amt:
    ldr x0, [x23, AO_G]
    cbz x0, .ls_reg_em
    stp x10, x11, [sp, -48]!
    stp x14, x15, [sp, 16]
    str x17, [sp, 32]
    bl expr.eval
    ldr x17, [sp, 32]
    ldp x14, x15, [sp, 16]
    ldp x10, x11, [sp], 48
    cbz x3, .done
    cbz x10, .ls_rm_byte
    cmp x0, 0
    b.eq .ls_rm_s0
    cmp x0, x10
    b.ne .unsup
    mov x8, 1
    b .ls_reg_em
.ls_rm_s0:
    mov x8, 0
    b .ls_reg_em
.ls_rm_byte:
    cbnz x0, .unsup
    mov x8, 1                   // byte reg-offset: explicit #0 encodes S=1
.ls_reg_em:
    lsl x0, x10, 30
    movz x1, 0x3820, lsl 16
    orr x0, x0, x1
    orr x0, x0, x11, lsl 22
    ldr x2, [x23, AO_D]         // rm
    orr x0, x0, x2, lsl 16
    orr x0, x0, x17, lsl 13
    orr x0, x0, x8, lsl 12
    orr x0, x0, 2 << 10
    orr x0, x0, x14, lsl 5
    orr x0, x0, x15
    b .emit_w

.unsup:
    ldr x0, [x19, AI_FILE]
    ldr x1, [x19, AI_LINE]
    adr x2, .m_unsup
    bl sys.diag_err
    b .done

.emit_w:
    bl sys.out_push_u32
.done:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

// ---- Tables & String Constants ----
.k_nop:     byte "nop", 0
.k_yield:   byte "yield", 0
.k_wfe:     byte "wfe", 0
.k_wfi:     byte "wfi", 0
.k_sev:     byte "sev", 0
.k_sevl:    byte "sevl", 0
.k_ret:     byte "ret", 0
.k_eret:    byte "eret", 0
.k_isb:     byte "isb", 0
.k_clrex:   byte "clrex", 0
.k_ssbb:    byte "ssbb", 0
.k_pssbb:   byte "pssbb", 0
.k_dmb:     byte "dmb", 0
.k_dsb:     byte "dsb", 0
.k_svc:     byte "svc", 0
.k_hvc:     byte "hvc", 0
.k_smc:     byte "smc", 0
.k_brk:     byte "brk", 0
.k_hlt:     byte "hlt", 0
.k_mrs:     byte "mrs", 0
.k_msr:     byte "msr", 0
.k_spsel:   byte "spsel", 0
.k_daifset: byte "daifset", 0
.k_daifclr: byte "daifclr", 0
.k_b:       byte "b", 0
.k_bl:      byte "bl", 0
.k_br:      byte "br", 0
.k_blr:     byte "blr", 0
.k_cbz:     byte "cbz", 0
.k_cbnz:    byte "cbnz", 0
.k_tbz:     byte "tbz", 0
.k_tbnz:    byte "tbnz", 0
.k_adr:     byte "adr", 0
.k_adrp:    byte "adrp", 0
.k_mov:     byte "mov", 0
.k_movn:    byte "movn", 0
.k_movz:    byte "movz", 0
.k_movk:    byte "movk", 0
.k_mvn:     byte "mvn", 0
.k_add:     byte "add", 0
.k_adds:    byte "adds", 0
.k_sub:     byte "sub", 0
.k_subs:    byte "subs", 0
.k_cmp:     byte "cmp", 0
.k_cmn:     byte "cmn", 0
.k_neg:     byte "neg", 0
.k_negs:    byte "negs", 0
.k_adc:     byte "adc", 0
.k_adcs:    byte "adcs", 0
.k_sbc:     byte "sbc", 0
.k_sbcs:    byte "sbcs", 0
.k_and:     byte "and", 0
.k_bic:     byte "bic", 0
.k_orr:     byte "orr", 0
.k_orn:     byte "orn", 0
.k_eor:     byte "eor", 0
.k_eon:     byte "eon", 0
.k_ands:    byte "ands", 0
.k_bics:    byte "bics", 0
.k_tst:     byte "tst", 0
.k_lsl:     byte "lsl", 0
.k_lsr:     byte "lsr", 0
.k_asr:     byte "asr", 0
.k_ror:     byte "ror", 0
.k_udiv:    byte "udiv", 0
.k_sdiv:    byte "sdiv", 0
.k_mul:     byte "mul", 0
.k_mneg:    byte "mneg", 0
.k_madd:    byte "madd", 0
.k_msub:    byte "msub", 0
.k_umulh:   byte "umulh", 0
.k_smulh:   byte "smulh", 0
.k_rbit:    byte "rbit", 0
.k_rev16:   byte "rev16", 0
.k_rev32:   byte "rev32", 0
.k_rev:     byte "rev", 0
.k_clz:     byte "clz", 0
.k_cls:     byte "cls", 0
.k_sxtb:    byte "sxtb", 0
.k_sxth:    byte "sxth", 0
.k_sxtw:    byte "sxtw", 0
.k_uxtb:    byte "uxtb", 0
.k_uxth:    byte "uxth", 0
.k_sbfm:    byte "sbfm", 0
.k_bfm:     byte "bfm", 0
.k_ubfm:    byte "ubfm", 0
.k_sbfx:    byte "sbfx", 0
.k_ubfx:    byte "ubfx", 0
.k_sbfiz:   byte "sbfiz", 0
.k_ubfiz:   byte "ubfiz", 0
.k_bfi:     byte "bfi", 0
.k_bfxil:   byte "bfxil", 0
.k_csel:    byte "csel", 0
.k_csinc:   byte "csinc", 0
.k_csinv:   byte "csinv", 0
.k_csneg:   byte "csneg", 0
.k_cset:    byte "cset", 0
.k_csetm:   byte "csetm", 0
.k_cinc:    byte "cinc", 0
.k_cinv:    byte "cinv", 0
.k_cneg:    byte "cneg", 0
.k_ccmp:    byte "ccmp", 0
.k_ccmn:    byte "ccmn", 0
.k_ldp:     byte "ldp", 0
.k_stp:     byte "stp", 0
.k_ldpsw:   byte "ldpsw", 0
.k_ldnp:    byte "ldnp", 0
.k_stnp:    byte "stnp", 0
.k_ldr:     byte "ldr", 0
.k_str:     byte "str", 0
.k_ldrb:    byte "ldrb", 0
.k_strb:    byte "strb", 0
.k_ldrh:    byte "ldrh", 0
.k_strh:    byte "strh", 0
.k_ldrsb:   byte "ldrsb", 0
.k_ldrsh:   byte "ldrsh", 0
.k_ldrsw:   byte "ldrsw", 0
.k_ldur:    byte "ldur", 0
.k_stur:    byte "stur", 0
.k_ldurb:   byte "ldurb", 0
.k_sturb:   byte "sturb", 0
.k_ldurh:   byte "ldurh", 0
.k_sturh:   byte "sturh", 0
.k_ldursb:  byte "ldursb", 0
.k_ldursh:  byte "ldursh", 0
.k_ldursw:  byte "ldursw", 0
.k_ldxr:    byte "ldxr", 0
.k_stxr:    byte "stxr", 0
.k_ldaxr:   byte "ldaxr", 0
.k_stlxr:   byte "stlxr", 0
.k_ldar:    byte "ldar", 0
.k_stlr:    byte "stlr", 0
.k_drps:    byte "drps", 0
.k_dcps1:   byte "dcps1", 0
.k_dcps2:   byte "dcps2", 0
.k_dcps3:   byte "dcps3", 0
.k_hint:    byte "hint", 0
.k_udf:     byte "udf", 0
.k_sys:     byte "sys", 0
.k_sysl:    byte "sysl", 0
.k_prfm:    byte "prfm", 0
.k_prfum:   byte "prfum", 0
.k_bti:     byte "bti", 0
.k_psb:     byte "psb", 0
.k_tsb:     byte "tsb", 0
.k_csync:   byte "csync", 0
.k_bti_r:   byte "r", 0
.k_bti_c:   byte "c", 0
.k_bti_j:   byte "j", 0
.k_bti_jc:  byte "jc", 0
.k_sb:      byte "sb", 0
.k_csdb:    byte "csdb", 0
.k_esb:     byte "esb", 0
.k_dgh:     byte "dgh", 0
.k_cfinv:   byte "cfinv", 0
.k_axflag:  byte "axflag", 0
.k_xaflag:  byte "xaflag", 0
.k_rmif:    byte "rmif", 0
.k_setf8:   byte "setf8", 0
.k_setf16:  byte "setf16", 0
.k_wfet:    byte "wfet", 0
.k_wfit:    byte "wfit", 0
.k_sttrb:   byte "sttrb", 0
.k_ldtrb:   byte "ldtrb", 0
.k_ldtrsb:  byte "ldtrsb", 0
.k_sttrh:   byte "sttrh", 0
.k_ldtrh:   byte "ldtrh", 0
.k_ldtrsh:  byte "ldtrsh", 0
.k_sttr:    byte "sttr", 0
.k_ldtr:    byte "ldtr", 0
.k_ldtrsw:  byte "ldtrsw", 0
.k_ngc:     byte "ngc", 0
.k_ngcs:    byte "ngcs", 0
.k_lslv:    byte "lslv", 0
.k_lsrv:    byte "lsrv", 0
.k_asrv:    byte "asrv", 0
.k_rorv:    byte "rorv", 0
.k_extr:    byte "extr", 0
.k_smull:   byte "smull", 0
.k_umull:   byte "umull", 0
.k_smnegl:  byte "smnegl", 0
.k_umnegl:  byte "umnegl", 0
.k_smaddl:  byte "smaddl", 0
.k_umaddl:  byte "umaddl", 0
.k_smsubl:  byte "smsubl", 0
.k_umsubl:  byte "umsubl", 0
.k_ldxrb:   byte "ldxrb", 0
.k_ldxrh:   byte "ldxrh", 0
.k_stxrb:   byte "stxrb", 0
.k_stxrh:   byte "stxrh", 0
.k_ldaxrb:  byte "ldaxrb", 0
.k_ldaxrh:  byte "ldaxrh", 0
.k_stlxrb:  byte "stlxrb", 0
.k_stlxrh:  byte "stlxrh", 0
.k_ldarb:   byte "ldarb", 0
.k_ldarh:   byte "ldarh", 0
.k_stlrb:   byte "stlrb", 0
.k_stlrh:   byte "stlrh", 0
.k_ldxp:    byte "ldxp", 0
.k_ldaxp:   byte "ldaxp", 0
.k_stxp:    byte "stxp", 0
.k_stlxp:   byte "stlxp", 0
.k_bfc:     byte "bfc", 0
.k_pacga:   byte "pacga", 0
.k_ldapr:   byte "ldapr", 0
.k_ldaprb:  byte "ldaprb", 0
.k_ldaprh:  byte "ldaprh", 0
.k_ldraa:   byte "ldraa", 0
.k_ldrab:   byte "ldrab", 0
.k_crc32b:  byte "crc32b", 0
.k_crc32h:  byte "crc32h", 0
.k_crc32w:  byte "crc32w", 0
.k_crc32x:  byte "crc32x", 0
.k_crc32cb: byte "crc32cb", 0
.k_crc32ch: byte "crc32ch", 0
.k_crc32cw: byte "crc32cw", 0
.k_crc32cx: byte "crc32cx", 0
.k_xpaclri:   byte "xpaclri", 0
.k_pacia1716: byte "pacia1716", 0
.k_pacib1716: byte "pacib1716", 0
.k_autia1716: byte "autia1716", 0
.k_autib1716: byte "autib1716", 0
.k_paciaz:    byte "paciaz", 0
.k_paciasp:   byte "paciasp", 0
.k_pacibz:    byte "pacibz", 0
.k_pacibsp:   byte "pacibsp", 0
.k_autiaz:    byte "autiaz", 0
.k_autiasp:   byte "autiasp", 0
.k_autibz:    byte "autibz", 0
.k_autibsp:   byte "autibsp", 0
.k_retaa:     byte "retaa", 0
.k_retab:     byte "retab", 0
.k_eretaa:    byte "eretaa", 0
.k_eretab:    byte "eretab", 0
.k_braaz:     byte "braaz", 0
.k_brabz:     byte "brabz", 0
.k_blraaz:    byte "blraaz", 0
.k_blrabz:    byte "blrabz", 0
.k_braa:      byte "braa", 0
.k_brab:      byte "brab", 0
.k_blraa:     byte "blraa", 0
.k_blrab:     byte "blrab", 0
.k_pacia:     byte "pacia", 0
.k_pacib:     byte "pacib", 0
.k_pacda:     byte "pacda", 0
.k_pacdb:     byte "pacdb", 0
.k_autia:     byte "autia", 0
.k_autib:     byte "autib", 0
.k_autda:     byte "autda", 0
.k_autdb:     byte "autdb", 0
.k_paciza:    byte "paciza", 0
.k_pacizb:    byte "pacizb", 0
.k_pacdza:    byte "pacdza", 0
.k_pacdzb:    byte "pacdzb", 0
.k_autiza:    byte "autiza", 0
.k_autizb:    byte "autizb", 0
.k_autdza:    byte "autdza", 0
.k_autdzb:    byte "autdzb", 0
.k_xpaci:     byte "xpaci", 0
.k_xpacd:     byte "xpacd", 0
.m_unsup:   byte "unknown or unsupported AArch64 instruction/operand form", 0

align 8
.zero_tbl:
    qword .k_nop,   0xd503201f
    qword .k_yield, 0xd503203f
    qword .k_wfe,   0xd503205f
    qword .k_wfi,   0xd503207f
    qword .k_sev,   0xd503209f
    qword .k_sevl,  0xd50320bf
    qword .k_ret,   0xd65f03c0
    qword .k_eret,  0xd69f03e0
    qword .k_drps,  0xd6bf03e0
    qword .k_dcps1, 0xd4a00001
    qword .k_dcps2, 0xd4a00002
    qword .k_dcps3, 0xd4a00003
    qword .k_isb,   0xd5033fdf
    qword .k_clrex, 0xd5033f5f
    qword .k_ssbb,  0xd503309f
    qword .k_pssbb, 0xd503349f
    qword .k_xpaclri,   0xd50320ff
    qword .k_pacia1716, 0xd503211f
    qword .k_pacib1716, 0xd503215f
    qword .k_autia1716, 0xd503219f
    qword .k_autib1716, 0xd50321df
    qword .k_paciaz,    0xd503231f
    qword .k_paciasp,   0xd503233f
    qword .k_pacibz,    0xd503235f
    qword .k_pacibsp,   0xd503237f
    qword .k_autiaz,    0xd503239f
    qword .k_autiasp,   0xd50323bf
    qword .k_autibz,    0xd50323df
    qword .k_autibsp,   0xd50323ff
    qword .k_retaa,     0xd65f0bff
    qword .k_retab,     0xd65f0fff
    qword .k_eretaa,    0xd69f0bff
    qword .k_eretab,    0xd69f0fff
    qword .k_bti,       0xd503241f
    qword .k_sb,        0xd50330ff
    qword .k_csdb,      0xd503229f
    qword .k_esb,       0xd503221f
    qword .k_dgh,       0xd50320df
    qword .k_cfinv,     0xd500401f
    qword .k_axflag,    0xd500405f
    qword .k_xaflag,    0xd500403f
    qword 0, 0

.pauth1_tbl:
    qword .k_braaz,  0xd61f081f, 5
    qword .k_brabz,  0xd61f0c1f, 5
    qword .k_blraaz, 0xd63f081f, 5
    qword .k_blrabz, 0xd63f0c1f, 5
    qword .k_paciza, 0xdac123e0, 0
    qword .k_pacizb, 0xdac127e0, 0
    qword .k_pacdza, 0xdac12be0, 0
    qword .k_pacdzb, 0xdac12fe0, 0
    qword .k_autiza, 0xdac133e0, 0
    qword .k_autizb, 0xdac137e0, 0
    qword .k_autdza, 0xdac13be0, 0
    qword .k_autdzb, 0xdac13fe0, 0
    qword .k_xpaci,  0xdac143e0, 0
    qword .k_xpacd,  0xdac147e0, 0
    qword .k_wfet,   0xd5031000, 0
    qword .k_wfit,   0xd5031020, 0
    qword 0, 0, 0

.pauth2_tbl:
    qword .k_pacia, 0xdac10000, 0
    qword .k_pacib, 0xdac10400, 0
    qword .k_pacda, 0xdac10800, 0
    qword .k_pacdb, 0xdac10c00, 0
    qword .k_autia, 0xdac11000, 0
    qword .k_autib, 0xdac11400, 0
    qword .k_autda, 0xdac11800, 0
    qword .k_autdb, 0xdac11c00, 0
    qword .k_braa,  0xd71f0800, 1
    qword .k_brab,  0xd71f0c00, 1
    qword .k_blraa, 0xd73f0800, 1
    qword .k_blrab, 0xd73f0c00, 1
    qword 0, 0, 0

.crc_tbl:
    qword .k_crc32b,  0x1ac04000
    qword .k_crc32h,  0x1ac04400
    qword .k_crc32w,  0x1ac04800
    qword .k_crc32x,  0x9ac04c00
    qword .k_crc32cb, 0x1ac05000
    qword .k_crc32ch, 0x1ac05400
    qword .k_crc32cw, 0x1ac05800
    qword .k_crc32cx, 0x9ac05c00
    qword 0, 0

.exc_tbl:
    qword .k_svc,   0xd4000001
    qword .k_hvc,   0xd4000002
    qword .k_smc,   0xd4000003
    qword .k_brk,   0xd4200000
    qword .k_hlt,   0xd4400000
    qword .k_dcps1, 0xd4a00001
    qword .k_dcps2, 0xd4a00002
    qword .k_dcps3, 0xd4a00003
    qword 0, 0

.log_tbl:
    qword .k_and,  0, 0
    qword .k_bic,  0, 1
    qword .k_orr,  1, 0
    qword .k_orn,  1, 1
    qword .k_eor,  2, 0
    qword .k_eon,  2, 1
    qword .k_ands, 3, 0
    qword .k_bics, 3, 1
    qword .k_tst,  3, 2
    qword 0, 0, 0

.ls_tbl:
    qword .k_strb,  0, 0
    qword .k_ldrb,  0, 1
    qword .k_ldrsb, 0, 9
    qword .k_strh,  1, 0
    qword .k_ldrh,  1, 1
    qword .k_ldrsh, 1, 9
    qword .k_str,   9, 0
    qword .k_ldr,   9, 1
    qword .k_ldrsw, 2, 2
    qword .k_sturb, 0, 0x100
    qword .k_ldurb, 0, 0x101
    qword .k_ldursb, 0, 0x109
    qword .k_sturh, 1, 0x100
    qword .k_ldurh, 1, 0x101
    qword .k_ldursh, 1, 0x109
    qword .k_stur,  9, 0x100
    qword .k_ldur,  9, 0x101
    qword .k_ldursw, 2, 0x102
    qword .k_sttrb, 0, 0x200
    qword .k_ldtrb, 0, 0x201
    qword .k_ldtrsb, 0, 0x209
    qword .k_sttrh, 1, 0x200
    qword .k_ldtrh, 1, 0x201
    qword .k_ldtrsh, 1, 0x209
    qword .k_sttr,  9, 0x200
    qword .k_ldtr,  9, 0x201
    qword .k_ldtrsw, 2, 0x202
    qword 0, 0, 0

.bf_tbl:
    qword .k_sbfm,  (0<<8)|0
    qword .k_bfm,   (0<<8)|1
    qword .k_ubfm,  (0<<8)|2
    qword .k_sbfx,  (1<<8)|0
    qword .k_bfxil, (1<<8)|1
    qword .k_ubfx,  (1<<8)|2
    qword .k_sbfiz, (2<<8)|0
    qword .k_bfi,   (2<<8)|1
    qword .k_ubfiz, (2<<8)|2
    qword 0, 0

align 8
a64_sysop_tbl:
    qword .k_ic,   .so_ialluis,    0xd508711f, 0
    qword .k_ic,   .so_iallu,      0xd508751f, 0
    qword .k_ic,   .so_ivau,       0xd50b7520, 1
    qword .k_dc,   .so_zva,        0xd50b7420, 1
    qword .k_dc,   .so_ivac,       0xd5087620, 1
    qword .k_dc,   .so_isw,        0xd5087640, 1
    qword .k_dc,   .so_cvac,       0xd50b7a20, 1
    qword .k_dc,   .so_csw,        0xd5087a40, 1
    qword .k_dc,   .so_cvau,       0xd50b7b20, 1
    qword .k_dc,   .so_civac,      0xd50b7e20, 1
    qword .k_dc,   .so_cisw,       0xd5087e40, 1
    qword .k_tlbi, .so_vmalle1,    0xd508871f, 0
    qword .k_tlbi, .so_vmalle1is,  0xd508831f, 0
    qword .k_tlbi, .so_vmalle1os,  0xd508811f, 0
    qword .k_tlbi, .so_alle1,      0xd50c879f, 0
    qword .k_tlbi, .so_alle1is,    0xd50c839f, 0
    qword .k_tlbi, .so_alle2,      0xd50c871f, 0
    qword .k_tlbi, .so_alle2is,    0xd50c831f, 0
    qword .k_tlbi, .so_alle3,      0xd50e871f, 0
    qword .k_tlbi, .so_alle3is,    0xd50e831f, 0
    qword .k_tlbi, .so_vmalls12e1,   0xd50c87df, 0
    qword .k_tlbi, .so_vmalls12e1is, 0xd50c83df, 0
    qword .k_tlbi, .so_vae1,       0xd5088720, 1
    qword .k_tlbi, .so_vae1is,     0xd5088320, 1
    qword .k_tlbi, .so_aside1,     0xd5088740, 1
    qword .k_tlbi, .so_aside1is,   0xd5088340, 1
    qword .k_tlbi, .so_vaae1,      0xd5088760, 1
    qword .k_tlbi, .so_vaae1is,    0xd5088360, 1
    qword .k_tlbi, .so_vale1,      0xd50887a0, 1
    qword .k_tlbi, .so_vale1is,    0xd50883a0, 1
    qword .k_tlbi, .so_vaale1,     0xd50887e0, 1
    qword .k_tlbi, .so_vaale1is,   0xd50883e0, 1
    qword .k_tlbi, .so_vae2,       0xd50c8720, 1
    qword .k_tlbi, .so_vae2is,     0xd50c8320, 1
    qword .k_tlbi, .so_vale2,      0xd50c87a0, 1
    qword .k_tlbi, .so_vale2is,    0xd50c83a0, 1
    qword .k_tlbi, .so_vae3,       0xd50e8720, 1
    qword .k_tlbi, .so_vae3is,     0xd50e8320, 1
    qword .k_tlbi, .so_vale3,      0xd50e87a0, 1
    qword .k_tlbi, .so_vale3is,    0xd50e83a0, 1
    qword .k_tlbi, .so_ipas2e1,    0xd50c8420, 1
    qword .k_tlbi, .so_ipas2e1is,  0xd50c8020, 1
    qword .k_tlbi, .so_ipas2le1,   0xd50c84a0, 1
    qword .k_tlbi, .so_ipas2le1is, 0xd50c80a0, 1
    qword .k_at,   .so_s1e1r,      0xd5087800, 1
    qword .k_at,   .so_s1e1w,      0xd5087820, 1
    qword .k_at,   .so_s1e0r,      0xd5087840, 1
    qword .k_at,   .so_s1e0w,      0xd5087860, 1
    qword .k_at,   .so_s1e2r,      0xd50c7800, 1
    qword .k_at,   .so_s1e2w,      0xd50c7820, 1
    qword .k_at,   .so_s12e1r,     0xd50c7880, 1
    qword .k_at,   .so_s12e1w,     0xd50c78a0, 1
    qword .k_at,   .so_s12e0r,     0xd50c78c0, 1
    qword .k_at,   .so_s12e0w,     0xd50c78e0, 1
    qword .k_at,   .so_s1e3r,      0xd50e7800, 1
    qword .k_at,   .so_s1e3w,      0xd50e7820, 1
    qword 0, 0, 0, 0
.k_ic:      byte "ic", 0
.k_dc:      byte "dc", 0
.k_tlbi:    byte "tlbi", 0
.k_at:      byte "at", 0
.so_ialluis:    byte "ialluis", 0
.so_iallu:      byte "iallu", 0
.so_ivau:       byte "ivau", 0
.so_zva:        byte "zva", 0
.so_ivac:       byte "ivac", 0
.so_isw:        byte "isw", 0
.so_cvac:       byte "cvac", 0
.so_csw:        byte "csw", 0
.so_cvau:       byte "cvau", 0
.so_civac:      byte "civac", 0
.so_cisw:       byte "cisw", 0
.so_vmalle1:    byte "vmalle1", 0
.so_vmalle1is:  byte "vmalle1is", 0
.so_vmalle1os:  byte "vmalle1os", 0
.so_alle1:      byte "alle1", 0
.so_alle1is:    byte "alle1is", 0
.so_alle2:      byte "alle2", 0
.so_alle2is:    byte "alle2is", 0
.so_alle3:      byte "alle3", 0
.so_alle3is:    byte "alle3is", 0
.so_vmalls12e1:   byte "vmalls12e1", 0
.so_vmalls12e1is: byte "vmalls12e1is", 0
.so_vae1:       byte "vae1", 0
.so_vae1is:     byte "vae1is", 0
.so_aside1:     byte "aside1", 0
.so_aside1is:   byte "aside1is", 0
.so_vaae1:      byte "vaae1", 0
.so_vaae1is:    byte "vaae1is", 0
.so_vale1:      byte "vale1", 0
.so_vale1is:    byte "vale1is", 0
.so_vaale1:     byte "vaale1", 0
.so_vaale1is:   byte "vaale1is", 0
.so_vae2:       byte "vae2", 0
.so_vae2is:     byte "vae2is", 0
.so_vale2:      byte "vale2", 0
.so_vale2is:    byte "vale2is", 0
.so_vae3:       byte "vae3", 0
.so_vae3is:     byte "vae3is", 0
.so_vale3:      byte "vale3", 0
.so_vale3is:    byte "vale3is", 0
.so_ipas2e1:    byte "ipas2e1", 0
.so_ipas2e1is:  byte "ipas2e1is", 0
.so_ipas2le1:   byte "ipas2le1", 0
.so_ipas2le1is: byte "ipas2le1is", 0
.so_s1e1r:      byte "s1e1r", 0
.so_s1e1w:      byte "s1e1w", 0
.so_s1e0r:      byte "s1e0r", 0
.so_s1e0w:      byte "s1e0w", 0
.so_s1e2r:      byte "s1e2r", 0
.so_s1e2w:      byte "s1e2w", 0
.so_s12e1r:     byte "s12e1r", 0
.so_s12e1w:     byte "s12e1w", 0
.so_s12e0r:     byte "s12e0r", 0
.so_s12e0w:     byte "s12e0w", 0
.so_s1e3r:      byte "s1e3r", 0
.so_s1e3w:      byte "s1e3w", 0
