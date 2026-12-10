// x86 / x86-64 (16-, 32-, 64-bit) Disassembler (written in AArch64 assembly)

// Decoder state (80 bytes on stack)
DC_CODE  = 0
DC_LEN   = 8
DC_POS   = 16
DC_PC    = 24
DC_BITS  = 32
DC_PFX   = 40                   // bit0=lock, bits1..2=rep, bit3=66, bit4=67, bit5=has_rex, bits8..15=rex, bits16..23=seg+1
DC_SIZE  = 48

align 4
// gp_name(x0=sz_bytes, x1=idx, x2=has_rex) -> x0=cstr
gp_name:
    and x1, x1, 15
    cmp x0, 1
    b.eq .g1
    cmp x0, 2
    b.eq .g2
    cmp x0, 4
    b.eq .g4
    adr x3, t_gp64
    ldr x0, [x3, x1, lsl 3]
    ret
.g4: adr x3, t_gp32
    ldr x0, [x3, x1, lsl 3]
    ret
.g2: adr x3, t_gp16
    ldr x0, [x3, x1, lsl 3]
    ret
.g1:
    cbnz x2, .g1r
    and x1, x1, 7
    adr x3, t_gp8_nr
    ldr x0, [x3, x1, lsl 3]
    ret
.g1r:
    adr x3, t_gp8_r
    ldr x0, [x3, x1, lsl 3]
    ret

// dec_u8(x0=Dec*) -> x0=byte, x1=ok
dec_u8:
    ldr x2, [x0, DC_POS]
    ldr x3, [x0, DC_LEN]
    cmp x2, x3
    b.ge .eof
    ldr x4, [x0, DC_CODE]
    ldrb w5, [x4, x2]
    add x2, x2, 1
    str x2, [x0, DC_POS]
    mov x0, x5
    mov x1, 1
    ret
.eof:
    mov x0, 0
    mov x1, 0
    ret

// dec_u16(x0=Dec*) -> x0=u16, x1=ok
dec_u16:
    ldr x2, [x0, DC_POS]
    add x3, x2, 2
    ldr x4, [x0, DC_LEN]
    cmp x3, x4
    b.gt .eof
    ldr x4, [x0, DC_CODE]
    ldrb w5, [x4, x2]
    add x6, x2, 1
    ldrb w6, [x4, x6]
    orr x5, x5, x6, lsl 8
    str x3, [x0, DC_POS]
    mov x0, x5
    mov x1, 1
    ret
.eof:
    mov x0, 0
    mov x1, 0
    ret

// dec_u32(x0=Dec*) -> x0=u32, x1=ok
dec_u32:
    ldr x2, [x0, DC_POS]
    add x3, x2, 4
    ldr x4, [x0, DC_LEN]
    cmp x3, x4
    b.gt .eof
    ldr x4, [x0, DC_CODE]
    ldrb w5, [x4, x2]
    add x6, x2, 1
    ldrb w7, [x4, x6]
    orr x5, x5, x7, lsl 8
    add x6, x2, 2
    ldrb w7, [x4, x6]
    orr x5, x5, x7, lsl 16
    add x6, x2, 3
    ldrb w7, [x4, x6]
    orr x5, x5, x7, lsl 24
    str x3, [x0, DC_POS]
    mov x0, x5
    mov x1, 1
    ret
.eof:
    mov x0, 0
    mov x1, 0
    ret

// dec_u64(x0=Dec*) -> x0=u64, x1=ok
dec_u64:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    bl dec_u32
    cbz x1, .fail
    mov x20, x0
    mov x0, x19
    bl dec_u32
    cbz x1, .fail
    orr x0, x20, x0, lsl 32
    mov x1, 1
    b .ret
.fail:
    mov x0, 0
    mov x1, 0
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// dec_osize(x0=Dec*, x1=default64) -> x0=bytes (2,4,8)
dec_osize:
    ldr x2, [x0, DC_BITS]
    ldr x3, [x0, DC_PFX]
    cmp x2, 64
    b.eq .b64
    cmp x2, 32
    b.eq .b32
    // 16-bit
    tst x3, 8
    mov x0, 2
    mov x4, 4
    csel x0, x4, x0, ne
    ret
.b32:
    tst x3, 8
    mov x0, 4
    mov x4, 2
    csel x0, x4, x0, ne
    ret
.b64:
    lsr x4, x3, 8
    tbnz x4, 3, .r8             // REX.W
    tst x3, 8
    b.ne .r2
    cbnz x1, .r8
    mov x0, 4
    ret
.r2: mov x0, 2
    ret
.r8: mov x0, 8
    ret

// dec_asize(x0=Dec*) -> x0=16|32|64
dec_asize:
    ldr x2, [x0, DC_BITS]
    ldr x3, [x0, DC_PFX]
    tst x3, 16                  // 67
    b.eq .def
    cmp x2, 64
    b.eq .a32
    cmp x2, 32
    b.eq .a16
.a32: mov x0, 32
    ret
.a16: mov x0, 16
    ret
.def: mov x0, x2
    ret

// fmt_modrm(x0=Dec*, x1=rm_sz, x2=show_sz, x3=trail_imm) -> x0=ok, x1=reg_idx (appends rm text directly to ST_OUT_BUF? No, writes to tmp_buf at ST_TMP_BUF+512 so caller can place dst/src in any order!)
// Actually: write RM formatted string into x4=out_buf (NUL-terminated), return x0=ok, x1=reg_idx!
// Simpler trick: temporarily redirect ST_OUT_BUF/ST_OUT_LEN to ST_TMP_BUF!
decode_modrm_str:
    // x0=Dec*, x1=rm_sz, x2=show_sz, x3=trail_imm -> x0=ok, x1=reg_idx, x2=cstr_ptr
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // Dec*
    mov x20, x1                 // rm_sz
    mov x21, x2                 // show_sz
    mov x22, x3                 // trail_imm

    // Save ST_OUT_BUF / ST_OUT_LEN / ST_OUT_CAP, redirect to ST_TMP_BUF
    ldr x23, [x28, sapphire.ST_OUT_BUF]
    ldr x24, [x28, sapphire.ST_OUT_LEN]
    ldr x25, [x28, sapphire.ST_OUT_CAP]
    ldr x4,  [x28, sapphire.ST_TMP_BUF]
    str x4,  [x28, sapphire.ST_OUT_BUF]
    str xzr, [x28, sapphire.ST_OUT_LEN]
    mov x5,  2048
    str x5,  [x28, sapphire.ST_OUT_CAP]

    mov x0, x19
    bl dec_u8
    cbz x1, .fail
    mov x26, x0                 // modrm
    lsr x4, x26, 6
    and x4, x4, 3  // mod
    lsr x5, x26, 3
    and x5, x5, 7  // reg
    and x6, x26, 7                 // rm
    ldr x7, [x19, DC_PFX]
    lsr x8, x7, 8                  // rex
    tst x8, 4
    b.eq .nr
    orr x5, x5, 8
.nr:
    mov x27, x5                 // full reg_idx
    tst x8, 1
    b.eq .nb
    orr x6, x6, 8
.nb:
    cmp x4, 3
    b.ne .is_mem
    tbz x21, 2, .chk_xmm_rm
    // MMX reg mm0..mm7 (ignore REX.B)
    and x6, x6, 7
    str x6, [sp, -16]!
    adr x0, t_s_mm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.chk_xmm_rm:
    tbz x21, 1, .reg_gp
    mov w0, 'x'
    mov w1, 'y'
    cmp x20, 32
    csel w0, w1, w0, eq
    str x6, [sp, -16]!
    bl sys.out_push_byte
    adr x0, t_s_mm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.reg_gp:
    mov x0, x20
    mov x1, x6
    lsr x2, x7, 5
    and x2, x2, 1 // has_rex
    bl gp_name
    bl sys.out_cstr
    b .ok

.is_mem:
    tbz x21, 0, .no_szp
    adr x0, t_sz_b
    cmp x20, 1
    b.eq .emit_szp
    adr x0, t_sz_w
    cmp x20, 2
    b.eq .emit_szp
    adr x0, t_sz_d
    cmp x20, 4
    b.eq .emit_szp
    adr x0, t_sz_o
    cmp x20, 16
    b.eq .emit_szp
    adr x0, t_sz_y
    cmp x20, 32
    b.eq .emit_szp
    adr x0, t_sz_t
    cmp x20, 10
    b.eq .emit_szp
    adr x0, t_sz_q
.emit_szp:
    stp x4, x6, [sp, -16]!
    bl sys.out_cstr
    ldp x4, x6, [sp], 16
.no_szp:
    stp x4, x6, [sp, -16]!
    mov w0, '['
    bl sys.out_push_byte
    ldr x7, [x19, DC_PFX]
    lsr x8, x7, 16
    and x8, x8, 255
    cbz x8, .m_noseg
    sub x8, x8, 1
    adr x9, t_sreg_names
    ldr x0, [x9, x8, lsl 3]
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
.m_noseg:
    mov x0, x19
    bl dec_asize
    mov x9, x0                  // asz
    ldp x4, x6, [sp], 16        // mod, rm|rex_b
    cmp x9, 16
    b.ne .m_32_64

    // 16-bit mem
    and x6, x6, 7
    cbnz x4, .m16_reg
    cmp x6, 6
    b.ne .m16_reg
    mov x0, x19
    bl dec_u16
    cbz x1, .fail
    bl sys.out_hex
    b .m_close
.m16_reg:
    adr x8, t_rm16_names
    ldr x0, [x8, x6, lsl 3]
    str x4, [sp, -16]!
    bl sys.out_cstr
    ldr x4, [sp], 16
    cmp x4, 1
    b.eq .m_disp8
    cmp x4, 2
    b.ne .m_close
    mov x0, x19
    bl dec_u16
    cbz x1, .fail
    lsl x0, x0, 48
    asr x0, x0, 48
    bl .out_disp_s
    b .m_close

.m_32_64:
    // x9 = 32 or 64
    and x10, x6, 7              // rm low3
    cbnz x4, .m32_ns
    cmp x10, 5
    b.ne .m32_ns
    // mod=0, rm=5: RIP-rel in 64-bit, disp32 in 32-bit
    mov x0, x19
    bl dec_u32
    cbz x1, .fail
    lsl x0, x0, 32
    asr x11, x0, 32
    ldr x12, [x19, DC_BITS]
    cmp x12, 64
    b.ne .m32_abs
    str x11, [sp, -16]!
    adr x0, t_s_rel_sp
    bl sys.out_cstr
    ldr x11, [sp], 16
    ldr x12, [x19, DC_PC]
    ldr x13, [x19, DC_POS]
    add x12, x12, x13
    add x12, x12, x22           // trail_imm
    add x0, x12, x11
    bl sys.out_hex
    b .m_close
.m32_abs:
    and x0, x11, 0xffffffff
    bl sys.out_hex
    b .m_close

.m32_ns:
    cmp x10, 4
    b.eq .m_sib
    // Direct base register
    stp x4, x9, [sp, -16]!
    lsr x0, x9, 3               // 4 or 8
    mov x1, x6
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    ldp x4, x9, [sp], 16
    cmp x4, 1
    b.eq .m_disp8
    cmp x4, 2
    b.eq .m_disp32
    b .m_close

.m_sib:
    stp x4, x9, [sp, -16]!
    mov x0, x19
    bl dec_u8
    ldp x4, x9, [sp], 16
    cbz x1, .fail
    // x0 = sib
    ldr x7, [x19, DC_PFX]
    lsr x8, x7, 8 // rex
    lsr x10, x0, 6
    and x10, x10, 3
    mov x11, 1
    lsl x11, x11, x10       // scale
    lsr x12, x0, 3
    and x12, x12, 7     // idx
    tst x8, 2
    b.eq .si_nx
    orr x12, x12, 8
.si_nx:
    and x13, x0, 7                      // base
    tst x8, 1
    b.eq .si_nb
    orr x13, x13, 8
.si_nb:
    // has_base = !(mod==0 && (base&7)==5)
    mov x14, 1
    cbnz x4, .si_hb
    and x15, x13, 7
    cmp x15, 5
    b.ne .si_hb
    mov x14, 0
.si_hb:
    mov x15, 0                  // need_plus
    stp x4, x9, [sp, -48]!
    stp x11, x12, [sp, 16]
    stp x14, x15, [sp, 32]
    cbz x14, .si_idx
    lsr x0, x9, 3
    mov x1, x13
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    mov x15, 1
    str x15, [sp, 40]
.si_idx:
    ldp x11, x12, [sp, 16]
    cmp x12, 4                  // index==4 means none
    b.eq .si_disp
    ldr x15, [sp, 40]
    cbz x15, .si_inop
    adr x0, t_s_plus
    bl sys.out_cstr
.si_inop:
    ldr x9, [sp, 8]
    ldp x11, x12, [sp, 16]
    lsr x0, x9, 3
    mov x1, x12
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    ldp x11, x12, [sp, 16]
    cmp x11, 1
    b.le .si_ip
    mov w0, '*'
    str x11, [sp, -16]!
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
.si_ip:
    mov x15, 1
    str x15, [sp, 40]
.si_disp:
    ldp x14, x15, [sp, 32]
    ldp x4, x9, [sp], 48
    cbz x14, .si_d32_abs
    cmp x4, 1
    b.eq .m_disp8
    cmp x4, 2
    b.eq .m_disp32
    b .m_close
.si_d32_abs:
    str x15, [sp, -16]!
    mov x0, x19
    bl dec_u32
    ldr x15, [sp], 16
    cbz x1, .fail
    cbz x15, .si_bare32
    lsl x0, x0, 32
    asr x0, x0, 32
    bl .out_disp_s
    b .m_close
.si_bare32:
    bl sys.out_hex
    b .m_close

.m_disp8:
    mov x0, x19
    bl dec_u8
    cbz x1, .fail
    lsl x0, x0, 56
    asr x0, x0, 56
    ldr x4, [x19, DC_PFX]
    tbz x4, 25, .m_d8_ns
    lsl x0, x0, 6               // EVEX 512-bit disp8*64
.m_d8_ns:
    bl .out_disp_s
    b .m_close
.m_disp32:
    mov x0, x19
    bl dec_u32
    cbz x1, .fail
    lsl x0, x0, 32
    asr x0, x0, 32
    bl .out_disp_s

.m_close:
    mov w0, ']'
    bl sys.out_push_byte
.ok:
    mov w0, 0
    bl sys.out_push_byte
    // Restore ST_OUT_BUF/LEN/CAP
    str x23, [x28, sapphire.ST_OUT_BUF]
    str x24, [x28, sapphire.ST_OUT_LEN]
    str x25, [x28, sapphire.ST_OUT_CAP]
    mov x0, 1
    mov x1, x27
    ldr x2, [x28, sapphire.ST_TMP_BUF]
    b .ret

.fail:
    str x23, [x28, sapphire.ST_OUT_BUF]
    str x24, [x28, sapphire.ST_OUT_LEN]
    str x25, [x28, sapphire.ST_OUT_CAP]
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// .out_disp_s(x0=signed disp)
.out_disp_s:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    cbz x19, .ods_ret
    cmp x19, 0
    b.lt .ods_neg
    adr x0, t_s_plus
    bl sys.out_cstr
    mov x0, x19
    bl sys.out_hex
    b .ods_ret
.ods_neg:
    adr x0, t_s_minus
    bl sys.out_cstr
    neg x0, x19
    bl sys.out_hex
.ods_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Disassemble One Instruction ----
// disasm_one(x0=code, x1=len, x2=pc, x3=bits) -> x0=consumed_bytes (appends to ST_OUT_BUF)
disasm_one:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    str x0, [sp, -DC_SIZE]!     // DC_CODE == 0
    str x1, [sp, DC_LEN]
    str xzr,[sp, DC_POS]
    str x2, [sp, DC_PC]
    str x3, [sp, DC_BITS]
    str xzr,[sp, DC_PFX]

    mov x19, x0                 // code
    mov x20, x3                 // bits
    ldr x25, [x28, sapphire.ST_OUT_LEN] // rollback point on unknown

    // Parse legacy prefixes
.pfx_l:
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    ldr x7, [sp, DC_PFX]
    cmp w6, 0xf0
    b.ne .p1
    orr x7, x7, 1
    b .p_eat
.p1: cmp w6, 0xf3
    b.ne .p2
    and x7, x7, ~6
    orr x7, x7, 2
    b .p_eat
.p2: cmp w6, 0xf2
    b.ne .p3
    and x7, x7, ~6
    orr x7, x7, 4
    b .p_eat
.p3: cmp w6, 0x66
    b.ne .p4
    orr x7, x7, 8
    b .p_eat
.p4: cmp w6, 0x67
    b.ne .p5
    orr x7, x7, 16
    b .p_eat
.p5: cmp w6, 0x26
    b.ne .p6
    mov x8, 1
    b .p_seg
.p6: cmp w6, 0x2e
    b.ne .p7
    mov x8, 2
    b .p_seg
.p7: cmp w6, 0x36
    b.ne .p8
    mov x8, 3
    b .p_seg
.p8: cmp w6, 0x3e
    b.ne .p9
    mov x8, 4
    b .p_seg
.p9: cmp w6, 0x64
    b.ne .p10
    mov x8, 5
    b .p_seg
.p10: cmp w6, 0x65
    b.ne .pfx_done
    mov x8, 6
.p_seg:
    and x7, x7, ~(0xff << 16)
    orr x7, x7, x8, lsl 16
.p_eat:
    str x7, [sp, DC_PFX]
    add x4, x4, 1
    str x4, [sp, DC_POS]
    b .pfx_l

.pfx_done:
    // VEX prefix (C5 / C4) when no lock/rep/66 present
    ldr x7, [sp, DC_PFX]
    tst x7, 0x0f
    b.ne .chk_rex
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    cmp w6, 0xc5
    b.ne .chk_c4
    add x8, x4, 1
    cmp x8, x5
    b.ge .chk_rex
    ldrb w9, [x19, x8]          // b1
    cmp x20, 64
    b.eq .do_c5
    and w10, w9, 0xc0
    cmp w10, 0xc0
    b.ne .chk_rex
.do_c5:
    add x4, x4, 2
    str x4, [sp, DC_POS]
    orr x7, x7, 1 << 24         // is_vex
    orr x7, x7, 1 << 28         // map = 1
    and x10, x9, 3              // pp
    orr x7, x7, x10, lsl 34
    lsr x10, x9, 2
    and x10, x10, 1             // L
    orr x7, x7, x10, lsl 36
    mvn w10, w9
    lsr w10, w10, 3
    and x10, x10, 15            // vvvv
    orr x7, x7, x10, lsl 40
    cmp x20, 64
    b.ne .vex_st
    orr x7, x7, 0x20            // has_rex
    tbnz x9, 7, .vex_st
    orr x7, x7, 4 << 8          // REX.R
    b .vex_st
.chk_c4:
    cmp w6, 0x62
    b.eq .chk_evex
    cmp w6, 0xc4
    b.ne .chk_rex
    add x8, x4, 2
    cmp x8, x5
    b.ge .chk_rex
    add x11, x4, 1
    ldrb w9, [x19, x11]         // b1
    ldrb w10, [x19, x8]         // b2
    cmp x20, 64
    b.eq .do_c4
    and w11, w9, 0xc0
    cmp w11, 0xc0
    b.ne .chk_rex
.do_c4:
    add x4, x4, 3
    str x4, [sp, DC_POS]
    orr x7, x7, 1 << 24         // is_vex
    and x11, x9, 31             // map
    orr x7, x7, x11, lsl 28
    and x11, x10, 3             // pp
    orr x7, x7, x11, lsl 34
    lsr x11, x10, 2
    and x11, x11, 1             // L
    orr x7, x7, x11, lsl 36
    lsr x11, x10, 7
    and x11, x11, 1             // W
    orr x7, x7, x11, lsl 37
    mvn w12, w10
    lsr w12, w12, 3
    and x12, x12, 15            // vvvv
    orr x7, x7, x12, lsl 40
    cmp x20, 64
    b.ne .vex_st
    orr x7, x7, 0x20            // has_rex
    mov x12, 0
    tbnz x9, 7, .c4_nx
    orr x12, x12, 4             // R
.c4_nx:
    tbnz x9, 6, .c4_nb
    orr x12, x12, 2             // X
.c4_nb:
    tbnz x9, 5, .c4_nw
    orr x12, x12, 1             // B
.c4_nw:
    cbz x11, .c4_sr
    orr x12, x12, 8             // W
.c4_sr:
    orr x7, x7, x12, lsl 8
.vex_st:
    str x7, [sp, DC_PFX]
    b .get_op

.chk_evex:
    // EVEX (62 P0 P1 P2 op modrm) in 64-bit mode
    cmp x20, 64
    b.ne .chk_rex
    add x8, x4, 4
    cmp x8, x5
    b.ge .unk
    add x9, x4, 1
    ldrb w9, [x19, x9]          // P0
    add x10, x4, 2
    ldrb w10, [x19, x10]        // P1
    add x11, x4, 3
    ldrb w11, [x19, x11]        // P2
    // Verify fixed EVEX bits: (P0 & 0x0c)==0, (P1 & 0x04)==4
    tst w9, 0x0c
    b.ne .unk
    tbz w10, 2, .unk
    // Require mm==1, LL==2 (512-bit), unmasked (z=0, b=0, aaa=0)
    and w12, w9, 3
    cmp w12, 1
    b.ne .unk
    lsr w12, w11, 5
    and w12, w12, 3
    cmp w12, 2
    b.ne .unk
    mov w12, 0x97
    tst w11, w12                // z(7)|b(4)|aaa(2..0)
    b.ne .unk
    add x4, x4, 4
    str x4, [sp, DC_POS]
    // Store REX B/X/R/W in DC_PFX[8..11], has_rex(0x20), evex_disp8_64(bit25)
    mov x12, 0
    tbnz w9, 7, .ev_nx
    orr x12, x12, 4             // R
.ev_nx:
    tbnz w9, 6, .ev_nb
    orr x12, x12, 2             // X
.ev_nb:
    tbnz w9, 5, .ev_nw
    orr x12, x12, 1             // B
.ev_nw:
    tbz w10, 7, .ev_sp
    orr x12, x12, 8             // W
.ev_sp:
    orr x7, x7, 0x20
    orr x7, x7, 1 << 25         // evex_disp8_64
    orr x7, x7, x12, lsl 8
    str x7, [sp, DC_PFX]
    // Save R'(~P0[4]), X(~P0[6]), B(~P0[5]), R(~P0[7]), pp(P1[1:0]), W(P1[7])
    mov x26, x9                 // P0
    mov x27, x10                // P1
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x21, x0                 // opcode
    // Match supported 512-bit ZMM moves
    and x4, x27, 3              // pp
    lsr x5, x27, 7
    and x5, x5, 1               // W
    mov x22, 0                  // is_store
    cmp x21, 0x6f
    b.eq .ev_dq
    cmp x21, 0x7f
    b.ne .ev_fp
    mov x22, 1
.ev_dq:
    cmp x4, 2                   // F3 -> vmovdqu64/32
    b.eq .ev_dqu
    cmp x4, 1                   // 66 -> vmovdqa64/32
    b.ne .unk
    adr x23, t_s_vmovdqa32
    adr x6,  t_s_vmovdqa64
    cmp x5, 0
    csel x23, x6, x23, ne
    b .ev_modrm
.ev_dqu:
    adr x23, t_s_vmovdqu32
    adr x6,  t_s_vmovdqu64
    cmp x5, 0
    csel x23, x6, x23, ne
    b .ev_modrm
.ev_fp:
    cbnz x4, .unk
    cbnz x5, .unk
    cmp x21, 0x10
    b.eq .ev_ups
    cmp x21, 0x11
    b.eq .ev_ups_s
    cmp x21, 0x28
    b.eq .ev_aps
    cmp x21, 0x29
    b.ne .unk
    mov x22, 1
.ev_aps:
    adr x23, t_s_vmovaps
    b .ev_modrm
.ev_ups_s:
    mov x22, 1
.ev_ups:
    adr x23, t_s_vmovups
.ev_modrm:
    // Peek modrm byte
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    // reg_zmm = ((~P0>>4)&1)<<4 | ((~P0>>7)&1)<<3 | ((modrm>>3)&7)
    lsr w7, w6, 3
    and w7, w7, 7
    tbnz w26, 7, .ev_r_np
    orr w7, w7, 8
.ev_r_np:
    tbnz w26, 4, .ev_r_done
    orr w7, w7, 16
.ev_r_done:
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.ne .ev_mem
    // Reg-reg: rm_zmm = ((~P0>>6)&1)<<4 | ((~P0>>5)&1)<<3 | (modrm&7)
    add x4, x4, 1
    str x4, [sp, DC_POS]
    and w8, w6, 7
    tbnz w26, 5, .ev_rm_nx
    orr w8, w8, 8
.ev_rm_nx:
    tbnz w26, 6, .ev_rm_done
    orr w8, w8, 16
.ev_rm_done:
    stp x7, x8, [sp, -16]!
    mov x0, x23
    bl sys.out_cstr
    ldp x7, x8, [sp], 16
    str x8, [sp, -16]!
    adr x0, t_s_zmm
    bl sys.out_cstr
    mov x0, x7
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    adr x0, t_s_zmm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.ev_mem:
    str x7, [sp, -16]!
    add x0, sp, 16
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    ldr x7, [sp], 16
    cbz x0, .unk
    stp x7, x2, [sp, -16]!      // reg_zmm, mem_str
    mov x0, x23
    bl sys.out_cstr
    ldp x7, x2, [sp], 16
    cbnz x22, .ev_m_st
    str x2, [sp, -16]!
    adr x0, t_s_zmm
    bl sys.out_cstr
    mov x0, x7
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.ev_m_st:
    str x7, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    adr x0, t_s_zmm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok

.chk_rex:
    // REX in 64-bit mode
    cmp x20, 64
    b.ne .get_op
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w7, w6, 0xf0
    cmp w7, 0x40
    b.ne .get_op
    ldr x7, [sp, DC_PFX]
    orr x7, x7, 0x20            // has_rex
    orr x7, x7, x6, lsl 8
    str x7, [sp, DC_PFX]
    add x4, x4, 1
    str x4, [sp, DC_POS]

.get_op:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x21, x0                 // op
    mov x0, sp
    mov x1, 0
    bl dec_osize
    mov x22, x0 // osz
    mov x0, sp
    mov x1, 1
    bl dec_osize
    mov x23, x0 // osz64
    ldr x24, [sp, DC_PFX]       // pfx

    // ---- VEX instructions ----
    tbz x24, 24, .not_vex_op
    cmp x20, 16
    b.eq .unk                   // VEX is #UD in 16-bit mode
    // Check VEX kmovw/kmovq: map=1, L=0, vvvv=0, op in 0x90..0x93
    lsr x4, x24, 28
    and x4, x4, 31              // map
    cmp x4, 1
    b.ne .vex_bmi
    tst x24, 1 << 36            // L must be 0
    b.ne .vex_simd
    lsr x4, x24, 40
    and x4, x4, 15
    cbnz x4, .vex_simd          // vvvv must be 0
    cmp x21, 0x90
    b.lt .vex_simd
    cmp x21, 0x93
    b.gt .vex_simd
    lsr x26, x24, 37
    and x26, x26, 1             // W (0=kmovw, 1=kmovq)
    lsr x5, x24, 34
    and x5, x5, 3               // pp
    cmp x21, 0x92
    b.ge .vk_gp
    // 0x90 (k, k/m) or 0x91 (m, k): pp must be 0
    cbnz x5, .vex_simd
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.eq .vk_kk
    // Memory operand
    mov x1, 2
    mov x4, 8
    cmp x26, 0
    csel x1, x4, x1, ne
    mov x0, sp
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    stp x1, x2, [sp, -16]!
    adr x0, t_s_kmovw
    adr x4, t_s_kmovq
    cmp x26, 0
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    cmp x21, 0x91
    b.eq .vk_mk
    str x2, [sp, -16]!
    str x1, [sp, -16]!
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.vk_mk:
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.vk_kk:
    cmp x21, 0x90
    b.ne .unk
    add x4, x4, 1
    str x4, [sp, DC_POS]
    lsr x7, x6, 3
    and x7, x7, 7
    and x8, x6, 7
    stp x7, x8, [sp, -16]!
    adr x0, t_s_kmovw
    adr x4, t_s_kmovq
    cmp x26, 0
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldp x7, x8, [sp], 16
    str x8, [sp, -16]!
    str x7, [sp, -16]!
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.vk_gp:
    // 0x92 (k, r32/64) or 0x93 (r32/64, k): pp=0 for kmovw(W=0), pp=3 for kmovq(W=1)
    mov x6, 0
    mov x7, 3
    cmp x26, 0
    csel x6, x7, x6, ne
    cmp x5, x6
    b.ne .vex_simd
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    and x4, x0, 0xc0
    cmp x4, 0xc0
    b.ne .unk
    lsr x7, x0, 3
    and x7, x7, 7               // reg
    and x8, x0, 7               // rm
    lsr x9, x24, 8
    cmp x21, 0x92
    b.eq .vk_kr
    // 0x93: r32/64 (reg + REX.R), k (rm)
    tst x9, 4
    b.eq .vk_rk_nr
    orr x7, x7, 8
.vk_rk_nr:
    stp x7, x8, [sp, -16]!
    adr x0, t_s_kmovw
    adr x4, t_s_kmovq
    cmp x26, 0
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldp x7, x8, [sp], 16
    str x8, [sp, -16]!
    mov x0, 4
    mov x4, 8
    cmp x26, 0
    csel x0, x4, x0, ne
    mov x1, x7
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    b .ok
.vk_kr:
    // 0x92: k (reg), r32/64 (rm + REX.B)
    tst x9, 1
    b.eq .vk_kr_nb
    orr x8, x8, 8
.vk_kr_nb:
    stp x7, x8, [sp, -16]!
    adr x0, t_s_kmovw
    adr x4, t_s_kmovq
    cmp x26, 0
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldp x7, x8, [sp], 16
    str x8, [sp, -16]!
    str x7, [sp, -16]!
    mov w0, 'k'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, 4
    mov x4, 8
    cmp x26, 0
    csel x0, x4, x0, ne
    ldr x1, [sp], 16
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok

.vex_bmi:
    // BMI1 / BMI2: VEX with L==0, map=2 (0F38) or map=3 (0F3A)
    tbnz x24, 36, .vex_simd     // L must be 0
    lsr x4, x24, 28
    and x4, x4, 31              // map
    lsr x5, x24, 34
    and x5, x5, 3               // pp
    mov x26, 4                  // op size = 4 (32-bit) or 8 (64-bit if W==1)
    tbz x24, 37, .vbmi_sz
    cmp x20, 64
    b.ne .vex_simd
    mov x26, 8
.vbmi_sz:
    cmp x4, 3
    b.eq .vbmi_map3
    cmp x4, 2
    b.ne .vex_simd
    // map 2 (0F38): F2(andn), F3(blsr/blsmsk/blsi), F5(bzhi/pext/pdep), F6(mulx), F7(bextr/shlx/sarx/shrx)
    cmp x21, 0xf2
    b.eq .vbmi_f2
    cmp x21, 0xf3
    b.eq .vbmi_f3
    cmp x21, 0xf5
    b.eq .vbmi_f5
    cmp x21, 0xf6
    b.eq .vbmi_f6
    cmp x21, 0xf7
    b.ne .vex_simd
    // F7: pp=0 bextr, pp=1 shlx, pp=2 sarx, pp=3 shrx (all: r, r/m, vvvv)
    adr x6, t_s_bextr_sp
    cmp x5, 0
    b.eq .vbmi_r_rm_v
    adr x6, t_s_shlx_sp
    cmp x5, 1
    b.eq .vbmi_r_rm_v
    adr x6, t_s_sarx_sp
    cmp x5, 2
    b.eq .vbmi_r_rm_v
    adr x6, t_s_shrx_sp
    b .vbmi_r_rm_v
.vbmi_f2:
    cbnz x5, .vex_simd
    adr x6, t_s_andn_sp
    b .vbmi_r_v_rm
.vbmi_f6:
    cmp x5, 3
    b.ne .vex_simd
    adr x6, t_s_mulx_sp
    b .vbmi_r_v_rm
.vbmi_f5:
    adr x6, t_s_bzhi_sp
    cbz x5, .vbmi_r_rm_v
    adr x6, t_s_pext_sp
    cmp x5, 2
    b.eq .vbmi_r_v_rm
    adr x6, t_s_pdep_sp
    cmp x5, 3
    b.eq .vbmi_r_v_rm
    b .vex_simd
.vbmi_f3:
    cbnz x5, .vex_simd
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    adr x6, t_s_blsr_sp
    cmp x1, 1
    b.eq .vbmi_f3_em
    adr x6, t_s_blsmsk_sp
    cmp x1, 2
    b.eq .vbmi_f3_em
    adr x6, t_s_blsi_sp
    cmp x1, 3
    b.ne .unk
.vbmi_f3_em:
    str x2, [sp, -16]!
    mov x0, x6
    bl sys.out_cstr
    mov x0, x26
    lsr x1, x24, 40
    and x1, x1, 15
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.vbmi_r_v_rm:
    // Output: <mnem> <reg>, <vvvv>, <rm>
    str x6, [sp, -16]!
    add x0, sp, 16
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    ldr x6, [sp], 16
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x6
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x26
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x26
    lsr x1, x24, 40
    and x1, x1, 15
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.vbmi_r_rm_v:
    // Output: <mnem> <reg>, <rm>, <vvvv>
    str x6, [sp, -16]!
    add x0, sp, 16
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    ldr x6, [sp], 16
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x6
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x26
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x26
    lsr x1, x24, 40
    and x1, x1, 15
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.vbmi_map3:
    // map 3 (0F3A): F0 pp=3 -> rorx r, r/m, imm8
    cmp x21, 0xf0
    b.ne .vex_simd
    cmp x5, 3
    b.ne .vex_simd
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, 1
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    add x0, sp, 16
    bl dec_u8
    ldp x4, x5, [sp], 16
    cbz x1, .unk
    stp x0, x5, [sp, -16]!
    str x4, [sp, -16]!
    adr x0, t_s_rorx_sp
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldp x27, x0, [sp], 16
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_hex
    b .ok

.vex_simd:
    mov x0, sp
    lsr x1, x24, 28
    and x1, x1, 31              // map
    lsr x2, x24, 34
    and x2, x2, 3               // pp
    mov x3, x21                 // op
    mov x4, 1                   // is_vex = 1
    bl x86_simd.disasm_simd_op
    cbnz x0, .ok
    b .unk
.not_vex_op:

    // ---- Two-byte 0F ----
    cmp x21, 0x0f
    b.ne .op1
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x21, x0                 // op2

    // 0F 00 /0..5: sldt/str/lldt/ltr/verr/verw
    cbnz x21, .e_01
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    lsr w7, w6, 3
    and w7, w7, 7               // ext
    cmp w7, 5
    b.hi .unk
    mov x1, 2                   // default size 2
    mov x2, 1                   // show_sz for mem
    cmp w7, 2
    b.ge .e00_dec
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.ne .e00_dec
    mov x1, x22                 // reg sldt/str uses osize
    mov x2, 0
.e00_dec:
    mov x0, sp
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x4, t_0f00_names
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok

.e_01:
    // 0F 01: F3-prefixed (rstorssp /5, setssbsy E8, saveprevssp EA, UINTR EC..EF, mcommit FA)
    //        or no-prefix fixed (C1..FF) or /0..3 sgdt/sidt/lgdt/lidt, /4 smsw, /6 lmsw, /7 invlpg
    cmp x21, 0x01
    b.ne .e_02
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    lsr x7, x24, 1
    and x7, x7, 3
    cmp x7, 1                   // F3 prefix?
    b.ne .e01_nof3
    // F3 0F 01: /5 (mod!=3) = rstorssp, E8=setssbsy, EA=saveprevssp, EC..EF=uiret/testui/clui/stui(64b), FA=mcommit
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.eq .e01_f3_fix
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 5
    b.ne .unk
    mov x0, sp
    mov x1, 8
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_rstorssp_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e01_f3_fix:
    adr x0, t_s_setssbsy
    cmp w6, 0xe8
    b.eq .e01_fix
    adr x0, t_s_saveprevssp
    cmp w6, 0xea
    b.eq .e01_fix
    adr x0, t_s_mcommit
    cmp w6, 0xfa
    b.eq .e01_fix
    cmp x20, 64
    b.ne .unk
    adr x0, t_s_uiret
    cmp w6, 0xec
    b.eq .e01_fix
    adr x0, t_s_testui
    cmp w6, 0xed
    b.eq .e01_fix
    adr x0, t_s_clui
    cmp w6, 0xee
    b.eq .e01_fix
    adr x0, t_s_stui
    cmp w6, 0xef
    b.eq .e01_fix
    b .unk
.e01_nof3:
    cbnz x7, .unk               // F2 0F 01 invalid
    // Check fixed mod==3 table (t_0f01_fix_tbl: {u64 byte, char* name})
    adr x8, t_0f01_fix_tbl
.e01_fl:
    ldr x9, [x8]
    cbz x9, .e01_nfix
    cmp w6, w9
    b.eq .e01_fhit
    add x8, x8, 16
    b .e01_fl
.e01_fhit:
    ldr x0, [x8, 8]
    b .e01_fix
.e01_nfix:
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 4
    b.eq .e01_smsw
    cmp w7, 6
    b.eq .e01_lmsw
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.eq .unk
    cmp w7, 3
    b.le .e01_mem
    cmp w7, 7
    b.ne .unk
.e01_mem:
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x4, t_0f01_names
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e01_smsw:
    // SMSW: memory operand is ALWAYS m16 (word); register operand is r16/r32/r64 (x22)
    and w8, w6, 0xc0
    mov x1, 2
    cmp w8, 0xc0
    csel x1, x22, x1, eq
    mov x0, sp
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_smsw_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e01_lmsw:
    mov x0, sp
    mov x1, 2
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_lmsw_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e01_mon:  adr x0, t_s_monitor
    b .e01_fix
.e01_mw:   adr x0, t_s_mwait
    b .e01_fix
.e01_clac: adr x0, t_s_clac
    b .e01_fix
.e01_stac: adr x0, t_s_stac
    b .e01_fix
.e01_xgetbv:
    adr x0, t_s_xgetbv
    b .e01_fix
.e01_xsetbv:
    adr x0, t_s_xsetbv
    b .e01_fix
.e01_swapgs:
    adr x0, t_s_swapgs
    b .e01_fix
.e01_rdtscp:
    adr x0, t_s_rdtscp
.e01_fix:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    bl sys.out_cstr
    b .ok

.e_02:
    // 0F 02 lar / 0F 03 lsl
    cmp x21, 0x02
    b.eq .e_lar_lsl
    cmp x21, 0x03
    b.ne .e0
.e_lar_lsl:
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    mov x1, 2
    mov x2, 1
    cmp w6, 0xc0
    b.ne .ell_dec
    mov x1, x22
    mov x2, 0
.ell_dec:
    mov x0, sp
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_lar_sp
    adr x1, t_s_lsl_sp
    cmp x21, 0x03
    csel x0, x1, x0, eq
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok

.e0: cmp x21, 0x05
    b.ne .e_06
    adr x0, t_s_syscall
    bl sys.out_cstr
    b .ok
.e_06: cmp x21, 0x06
    b.ne .e_07
    adr x0, t_s_clts
    bl sys.out_cstr
    b .ok
.e_07: cmp x21, 0x07
    b.ne .e_08
    adr x0, t_s_sysret
    adr x1, t_s_sysretq
    tst x24, 0x800
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ok
.e_08: cmp x21, 0x08
    b.ne .e_09
    adr x0, t_s_invd
    bl sys.out_cstr
    b .ok
.e_09: cmp x21, 0x09
    b.ne .e1
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1                   // F3 0F 09 = wbnoinvd
    b.eq .e_wbnoinvd
    tst x24, 0x0e
    b.ne .unk
    adr x0, t_s_wbinvd
    bl sys.out_cstr
    b .ok
.e_wbnoinvd:
    adr x0, t_s_wbnoinvd
    bl sys.out_cstr
    b .ok
.e1: cmp x21, 0x0b
    b.ne .e_crdr
    adr x0, t_s_ud2
    bl sys.out_cstr
    b .ok

.e_crdr:
    // 0F 20..23: mov r,crN / mov r,drN / mov crN,r / mov drN,r
    cmp x21, 0x20
    b.lt .e_30
    cmp x21, 0x23
    b.gt .e_30
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    and x4, x0, 0xc0
    cmp x4, 0xc0
    b.ne .unk
    lsr x26, x0, 3
    and x26, x26, 7             // reg (cr/dr)
    and x27, x0, 7              // rm (gp)
    lsr x4, x24, 8              // rex bits
    tst x4, 1
    b.eq .ecd_nb
    orr x27, x27, 8
.ecd_nb:
    tst x21, 1                  // bit0: 0=CR, 1=DR
    b.ne .ecd_dr
    tst x4, 4
    b.eq .ecd_cr_chk
    orr x26, x26, 8
.ecd_cr_chk:
    // valid CR: 0, 2, 3, 4, 8 (8 only in 64-bit)
    cmp x26, 0
    b.eq .ecd_ok
    cmp x26, 2
    b.eq .ecd_ok
    cmp x26, 3
    b.eq .ecd_ok
    cmp x26, 4
    b.eq .ecd_ok
    cmp x26, 8
    b.ne .unk
    cmp x20, 64
    b.ne .unk
    b .ecd_ok
.ecd_dr:
    tst x4, 4
    b.ne .unk
    cmp x26, 3
    b.le .ecd_ok
    cmp x26, 6
    b.eq .ecd_ok
    cmp x26, 7
    b.ne .unk
.ecd_ok:
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    mov x4, 4
    mov x5, 8
    cmp x20, 64
    csel x4, x5, x4, eq         // gp_sz
    tst x21, 2                  // bit1: 0=mov r,cr/dr; 1=mov cr/dr,r
    b.ne .ecd_to_cd
    mov x0, x4
    mov x1, x27
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov w0, 'c'
    mov w1, 'd'
    tst x21, 1
    csel w0, w1, w0, ne
    bl sys.out_push_byte
    mov w0, 'r'
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_dec
    b .ok
.ecd_to_cd:
    str x4, [sp, -16]!
    mov w0, 'c'
    mov w1, 'd'
    tst x21, 1
    csel w0, w1, w0, ne
    bl sys.out_push_byte
    mov w0, 'r'
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_dec
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    mov x1, x27
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok

.e_30: cmp x21, 0x30
    b.ne .e2
    adr x0, t_s_wrmsr
    bl sys.out_cstr
    b .ok
.e2: cmp x21, 0x31
    b.ne .e_32
    adr x0, t_s_rdtsc
    bl sys.out_cstr
    b .ok
.e_32: cmp x21, 0x32
    b.ne .e_33
    adr x0, t_s_rdmsr
    bl sys.out_cstr
    b .ok
.e_33: cmp x21, 0x33
    b.ne .e_34
    adr x0, t_s_rdpmc
    bl sys.out_cstr
    b .ok
.e_34: cmp x21, 0x34
    b.ne .e_35
    adr x0, t_s_sysenter
    bl sys.out_cstr
    b .ok
.e_35: cmp x21, 0x35
    b.ne .e_38_crc
    adr x0, t_s_sysexit
    adr x1, t_s_sysexitq
    tst x24, 0x800
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ok
.e_38_crc:
    // F3 0F 1E: FA=endbr64, FB=endbr32, /1(mod==3)=rdsspd/rdsspq
    cmp x21, 0x1e
    b.ne .e_1f_chk
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1                   // F3 prefix?
    b.ne .e_1f_chk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    cmp w6, 0xfa
    b.eq .e_eb64
    cmp w6, 0xfb
    b.eq .e_eb32
    and w7, w6, 0xf8
    cmp w7, 0xc8                // mod==3, reg==1 -> rdsspd/rdsspq
    b.ne .unk
    mov x1, 4
    mov x5, 8
    tst x24, 0x800
    csel x1, x5, x1, ne
    mov x0, sp
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_rdsspd_sp
    adr x4, t_s_rdsspq_sp
    tst x24, 0x800
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_eb32:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    adr x0, t_s_endbr32
    bl sys.out_cstr
    b .ok
.e_eb64:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    adr x0, t_s_endbr64
    bl sys.out_cstr
    b .ok
.e_1f_chk:
    // 0F 37 (getsec), 0F AA (rsm), 0F 78/79 (vmread/vmwrite when no 66/F2/F3), F3 0F 3A F0 C0 ib (hreset)
    cmp x21, 0x37
    b.eq .e_getsec
    cmp x21, 0xaa
    b.eq .e_rsm
    cmp x21, 0x78
    b.eq .e_vmrw
    cmp x21, 0x79
    b.eq .e_vmrw
    cmp x21, 0x3a
    b.eq .e_3a_hreset
    b .e_1f_real
.e_getsec:
    adr x0, t_s_getsec
    bl sys.out_cstr
    b .ok
.e_rsm:
    adr x0, t_s_rsm
    bl sys.out_cstr
    b .ok
.e_vmrw:
    tst x24, 0x0e
    b.ne .e_simd
    mov x26, 4
    mov x4, 8
    cmp x20, 64
    csel x26, x4, x26, eq
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    cmp x21, 0x79
    b.eq .e_vmw_out
    adr x0, t_s_vmread_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.e_vmw_out:
    adr x0, t_s_vmwrite_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_3a_hreset:
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1                   // F3 prefix?
    b.ne .e_simd
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    add x6, x4, 2
    cmp x6, x5
    b.ge .e_simd
    ldrb w7, [x19, x4]
    cmp w7, 0xf0
    b.ne .e_simd
    add x7, x4, 1
    ldrb w7, [x19, x7]
    cmp w7, 0xc0
    b.ne .e_simd
    add x4, x4, 2
    str x4, [sp, DC_POS]
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_hreset_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.e_1f_real:
    // 0F 1F /0: multi-byte nop r/m16/32/64
    cmp x21, 0x1f
    b.ne .e_38_chk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    lsr w7, w6, 3
    and w7, w7, 7
    cbnz w7, .unk
    mov x0, sp
    mov x1, x22
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_nop_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_38_chk:
    // F2 [66] [REX] 0F 38 F0/F1: crc32 r32/64, r/m8/16/32/64
    // [66] [REX] 0F 38 F0/F1 (no F2/F3): movbe r, m / movbe m, r
    cmp x21, 0x38
    b.ne .e3
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .e3
    ldrb w6, [x19, x4]
    cmp w6, 0x80
    b.eq .e38_invpcid
    cmp w6, 0x81
    b.eq .e38_invpcid
    cmp w6, 0x82
    b.eq .e38_invpcid
    cmp w6, 0xf5
    b.eq .e38_wruss
    cmp w6, 0xf6
    b.eq .e38_adx
    cmp w6, 0xf8
    b.eq .e38_dir64
    cmp w6, 0xf9
    b.eq .e38_movdiri
    cmp w6, 0xf0
    b.eq .e38_f01
    cmp w6, 0xf1
    b.ne .e3
    b .e38_f01
.e38_invpcid:
    // 66 0F 38 80(invept)/81(invvpid)/82(invpcid) /r: r32/64, oword [mem] (memory-only: mod != 3)
    tbz x24, 3, .e3
    add x8, x4, 1
    cmp x8, x5
    b.ge .unk
    ldrb w8, [x19, x8]
    and w8, w8, 0xc0
    cmp w8, 0xc0
    b.eq .unk
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x27, x6
    mov x0, sp
    mov x1, 16
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_invept_sp
    cmp x27, 0x80
    b.eq .e38_ip_nm
    adr x0, t_s_invvpid_sp
    cmp x27, 0x81
    b.eq .e38_ip_nm
    adr x0, t_s_invpcid_sp
.e38_ip_nm:
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, 4
    mov x4, 8
    cmp x20, 64
    csel x0, x4, x0, eq
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e38_wruss:
    // 66 0F 38 F5 /r (mod!=3): wrussd / wrussq
    tbz x24, 3, .e3
    tst x24, 0x06
    b.ne .e3
    adr x27, t_s_wrussd_sp
    adr x8, t_s_wrussq_sp
    tst x24, 0x800
    csel x27, x8, x27, ne
    b .e38_st_m_r
.e38_movdiri:
    // 0F 38 F9 /r (no 66/F2/F3, mod!=3): movdiri m32/64, r32/64
    tst x24, 0x0e
    b.ne .e3
    adr x27, t_s_movdiri_sp
.e38_st_m_r:
    add x8, x4, 1
    cmp x8, x5
    b.ge .unk
    ldrb w8, [x19, x8]
    and w8, w8, 0xc0
    cmp w8, 0xc0
    b.eq .unk
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x26, 4
    mov x5, 8
    tst x24, 0x800
    csel x26, x5, x26, ne
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.e38_dir64:
    // 66=movdir64b, F2=enqcmd, F3=enqcmds (0F 38 F8 /r, mod!=3)
    add x8, x4, 1
    cmp x8, x5
    b.ge .unk
    ldrb w8, [x19, x8]
    and w8, w8, 0xc0
    cmp w8, 0xc0
    b.eq .unk
    lsr x7, x24, 1
    and x7, x7, 3
    adr x27, t_s_enqcmds_sp
    cmp x7, 1
    b.eq .e38_d64_go
    adr x27, t_s_enqcmd_sp
    cmp x7, 2
    b.eq .e38_d64_go
    tbz x24, 3, .e3
    adr x27, t_s_movdir64b_sp
.e38_d64_go:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    mov x0, sp
    add x0, x0, 16
    bl dec_asize
    lsr x0, x0, 3
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e38_adx:
    // 0F 38 F6 /r: 66=adcx, F3=adox, no-pfx=wrssd/wrssq(mod!=3)
    lsr x7, x24, 1
    and x7, x7, 3
    cmp x7, 1
    b.eq .e38_adox
    cbnz x7, .e3
    tbz x24, 3, .e38_wrss
    adr x27, t_s_adcx_sp
    b .e38_adx_go
.e38_wrss:
    adr x27, t_s_wrssd_sp
    adr x8, t_s_wrssq_sp
    tst x24, 0x800
    csel x27, x8, x27, ne
    b .e38_st_m_r
.e38_adox:
    adr x27, t_s_adox_sp
.e38_adx_go:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x26, 4
    mov x5, 8
    tst x24, 0x800
    csel x26, x5, x26, ne
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e38_f01:
    lsr x7, x24, 1
    and x7, x7, 3
    cmp x7, 2                   // F2 prefix -> crc32
    b.eq .do_crc32
    cbnz x7, .e3                // F3 -> not movbe
    // movbe r, m (F0) or movbe m, r (F1) (memory-only: mod != 3)
    add x8, x4, 1
    cmp x8, x5
    b.ge .unk
    ldrb w8, [x19, x8]
    and w8, w8, 0xc0
    cmp w8, 0xc0
    b.eq .unk
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x27, x6
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_movbe_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    cmp x27, 0xf1
    b.eq .mbe_d_st
    str x2, [sp, -16]!
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.mbe_d_st:
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.do_crc32:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    mov x27, x6                 // 0xf0 or 0xf1
    mov x1, 1
    cmp x27, 0xf0
    csel x1, x1, x22, eq        // src_sz: 1 for F0, else x22 (2/4/8)
    mov x0, sp
    mov x2, 1                   // show_sz for mem
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_crc32_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, 4
    mov x4, 8
    tst x24, 0x800
    csel x0, x4, x0, ne         // dst_sz: 8 if REX.W else 4
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e3: cmp x21, 0xa2
    b.ne .e3_ae
    adr x0, t_s_cpuid
    bl sys.out_cstr
    b .ok
.e3_ae:
    cmp x21, 0xae
    b.ne .e4
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .e4
    ldrb w6, [x19, x4]
    // F3 0F AE /0..3 (mod=3) in 64-bit: rdfsbase/rdgsbase/wrfsbase/wrgsbase
    lsr x7, x24, 1
    and x7, x7, 3
    cmp x7, 1
    b.ne .e3_ae_fence
    cmp x20, 64
    b.ne .e3_ae_fence
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.ne .e3_ae_fence
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 3
    b.hi .e3_ae_fence
    add x4, x4, 1
    str x4, [sp, DC_POS]
    and x26, x6, 7
    lsr x8, x24, 8
    tst x8, 1
    b.eq .efg_nb
    orr x26, x26, 8
.efg_nb:
    adr x9, t_fsgs_names
    ldr x0, [x9, x7, lsl 3]
    bl sys.out_cstr
    mov x0, 4
    mov x1, 8
    tst x24, 0x800
    csel x0, x1, x0, ne
    mov x1, x26
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.e3_ae_fence:
    // lfence(E8) / mfence(F0) / sfence(F8) ONLY when no 66/F2/F3 prefix!
    tst x24, 0x0e
    b.ne .eae_pfx_chk
    cmp w6, 0xe8
    b.eq .e3_lf
    cmp w6, 0xf0
    b.eq .e3_mf
    cmp w6, 0xf8
    b.eq .e3_sf
.eae_pfx_chk:
    // 0F AE /7 (no 66/F2/F3)=clflush, 66 0F AE /7=clflushopt, 66 0F AE /6=clwb, F3 0F AE /6(mem)=clrssbsy
    // mod==3: F3 /5=incsspd/q, F3 /6=umonitor, F2 /6=umwait, 66 /6=tpause
    // 0F AE /0,1,4,5,6 (mod != 3, no 66/F2/F3): fxsave/fxrstor/xsave/xrstor/xsaveopt (+64 if REX.W)
    lsr w7, w6, 3
    and w7, w7, 7
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.eq .eae_mod3
    // mod != 3: check F3 /6 = clrssbsy
    lsr x8, x24, 1
    and x8, x8, 3
    cmp x8, 1
    b.ne .eae_m_nf3
    cmp w7, 6
    b.ne .e4
    adr x27, t_s_clrssbsy_sp
    b .eae_clf_go
.eae_m_nf3:
    tst x24, 0x06
    b.ne .e4
    tbz x24, 3, .eae_no66
    adr x27, t_s_clwb_sp
    cmp w7, 6
    b.eq .eae_clf_go
    adr x27, t_s_clfo_sp
    cmp w7, 7
    b.ne .e4
    b .eae_clf_go
.eae_mod3:
    lsr x8, x24, 1
    and x8, x8, 3
    cmp x8, 1                   // F3: /5=incsspd/q, /6=umonitor
    b.eq .eae_m3_f3
    cmp x8, 2                   // F2: /6=umwait
    b.eq .eae_m3_f2
    tbz x24, 3, .e4             // 66: /6=tpause
    cmp w7, 6
    b.ne .e4
    adr x27, t_s_tpause_sp
    mov x1, 4
    b .eae_m3_go
.eae_m3_f2:
    cmp w7, 6
    b.ne .e4
    adr x27, t_s_umwait_sp
    mov x1, 4
    b .eae_m3_go
.eae_m3_f3:
    cmp w7, 5
    b.eq .eae_incssp
    cmp w7, 6
    b.ne .e4
    adr x27, t_s_umonitor_sp
    mov x0, sp
    bl dec_asize
    lsr x1, x0, 3
    b .eae_m3_go
.eae_incssp:
    adr x27, t_s_incsspd_sp
    adr x8, t_s_incsspq_sp
    mov x1, 4
    mov x9, 8
    tst x24, 0x800
    csel x27, x8, x27, ne
    csel x1, x9, x1, ne
.eae_m3_go:
    mov x0, sp
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.eae_no66:
    cmp w7, 7
    b.ne .eae_xs
    adr x27, t_s_clf_sp
.eae_clf_go:
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.eae_xs:
    cmp w7, 0
    b.eq .eae_mem
    cmp w7, 1
    b.eq .eae_mem
    cmp w7, 4
    b.eq .eae_mem
    cmp w7, 5
    b.eq .eae_mem
    cmp w7, 6
    b.ne .e4
.eae_mem:
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x4, t_0fae_names
    adr x5, t_0fae64_names
    tst x24, 0x800
    csel x4, x5, x4, ne
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e3_sf:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    adr x0, t_s_sfence
    bl sys.out_cstr
    b .ok
.e3_lf:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    adr x0, t_s_lfence
    bl sys.out_cstr
    b .ok
.e3_mf:
    add x4, x4, 1
    str x4, [sp, DC_POS]
    adr x0, t_s_mfence
    bl sys.out_cstr
    b .ok
.e4:
    // 0F 40..4F cmovcc
    and x4, x21, 0xf0
    cmp x4, 0x40
    b.ne .e_jcc
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_cmov
    bl sys.out_cstr
    and x4, x21, 15
    adr x5, t_cc_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok
.e_jcc:
    // 0F 80..8F near jcc
    cmp x4, 0x80
    b.ne .e_setcc
    cmp x20, 64
    b.ne .ej_1632
    tbnz x24, 3, .unk           // 66 0F 8x in 64-bit is divergent across Intel/AMD
    b .ej32
.ej_1632:
    cmp x22, 2
    b.eq .ej16
.ej32:
    mov x0, sp
    bl dec_u32
    cbz x1, .unk
    lsl x0, x0, 32
    asr x26, x0, 32
    b .ej_em
.ej16:
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    lsl x0, x0, 48
    asr x26, x0, 48
.ej_em:
    mov w0, 'j'
    bl sys.out_push_byte
    and x4, x21, 15
    adr x5, t_cc_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    adr x0, t_s_near_sp
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x20, 16
    b.ne .ej_h
    and x0, x0, 0xffff
.ej_h:
    bl sys.out_hex
    b .ok
.e_setcc:
    cmp x4, 0x90
    b.ne .e_mzx
    mov x0, sp
    mov x1, 1
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x27, x2
    adr x0, t_s_set
    bl sys.out_cstr
    and x4, x21, 15
    adr x5, t_cc_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x27
    bl sys.out_cstr
    b .ok
.e_mzx:
    // 0F A3/AB/B3/BB: bt/bts/btr/btc r/m, r
    cmp x21, 0xa3
    b.eq .e_btr_reg
    cmp x21, 0xab
    b.eq .e_btr_reg
    cmp x21, 0xb3
    b.eq .e_btr_reg
    cmp x21, 0xbb
    b.ne .e_af
.e_btr_reg:
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    bl .fmt_pfx
    sub x4, x21, 0xa3
    lsr x4, x4, 3               // 0..3
    adr x5, t_bt_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok

.e_af:
    // 0F A0/A1/A8/A9: push/pop fs/gs
    cmp x21, 0xa0
    b.eq .e_push_fs
    cmp x21, 0xa1
    b.eq .e_pop_fs
    cmp x21, 0xa8
    b.eq .e_push_gs
    cmp x21, 0xa9
    b.eq .e_pop_gs
    // 0F A4/A5/AC/AD: shld/shrd r/m, r, imm8/cl
    cmp x21, 0xa4
    b.eq .e_shd
    cmp x21, 0xa5
    b.eq .e_shd
    cmp x21, 0xac
    b.eq .e_shd
    cmp x21, 0xad
    b.eq .e_shd
    // 0F B0/B1 (cmpxchg) and 0F C0/C1 (xadd)
    cmp x21, 0xb0
    b.eq .e_cx_xadd
    cmp x21, 0xb1
    b.eq .e_cx_xadd
    cmp x21, 0xc0
    b.eq .e_cx_xadd
    cmp x21, 0xc1
    b.eq .e_cx_xadd
    // 0F B2 (lss), 0F B4 (lfs), 0F B5 (lgs), 0F B9 (ud1), 0F FF (ud0)
    cmp x21, 0xb2
    b.eq .e_lss
    cmp x21, 0xb4
    b.eq .e_lfs
    cmp x21, 0xb5
    b.eq .e_lgs
    cmp x21, 0xb9
    b.eq .e_ud1
    cmp x21, 0xff
    b.eq .e_ud0
    b .e_af_real
.e_lss: adr x27, t_s_lss_sp
    b .e_r_m_2op
.e_lfs: adr x27, t_s_lfs_sp
    b .e_r_m_2op
.e_lgs: adr x27, t_s_lgs_sp
.e_r_m_2op:
    // lss/lfs/lgs are memory-only (mod != 3)
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.eq .unk
    b .e_r_rm_2op
.e_ud1: adr x27, t_s_ud1_sp
    b .e_r_rm_2op
.e_ud0: adr x27, t_s_ud0_sp
.e_r_rm_2op:
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_push_fs: adr x0, t_s_push_fs
    bl sys.out_cstr
    b .ok
.e_pop_fs:  adr x0, t_s_pop_fs
    bl sys.out_cstr
    b .ok
.e_push_gs: adr x0, t_s_push_gs
    bl sys.out_cstr
    b .ok
.e_pop_gs:  adr x0, t_s_pop_gs
    bl sys.out_cstr
    b .ok
.e_shd:
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_shld_sp
    adr x4, t_s_shrd_sp
    cmp x21, 0xac
    csel x0, x4, x0, ge
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    tst x21, 1
    b.ne .e_shd_cl
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    bl sys.out_hex
    b .ok
.e_shd_cl:
    adr x0, t_r_cl
    bl sys.out_cstr
    b .ok
.e_cx_xadd:
    mov x26, 1
    tst x21, 1
    csel x26, x22, x26, ne
    mov x0, sp
    mov x1, x26
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    bl .fmt_pfx
    adr x0, t_s_cmpxchg_sp
    adr x4, t_s_xadd_sp
    cmp x21, 0xc0
    csel x0, x4, x0, ge
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.e_af_real:
    // 0F AF: imul r, r/m
    cmp x21, 0xaf
    b.ne .e_b8
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_imul_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok

.e_b8:
    // F3 0F B8: popcnt r, r/m
    cmp x21, 0xb8
    b.ne .e_ba
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1
    b.ne .e_ba
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_popcnt_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok

.e_ba:
    // 0F BA /4..7 ib: bt/bts/btr/btc r/m, imm8
    cmp x21, 0xba
    b.ne .e_mzx_chk
    mov x0, sp
    mov x1, x22
    mov x2, 1
    mov x3, 1
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 4
    b.lt .unk
    stp x1, x2, [sp, -16]!
    add x0, sp, 16
    bl dec_u8
    ldp x4, x5, [sp], 16
    cbz x1, .unk
    stp x0, x5, [sp, -16]!      // imm8, rm_str
    str x4, [sp, -16]!          // ext 4..7
    bl .fmt_pfx
    ldr x4, [sp], 16
    sub x4, x4, 4
    adr x6, t_bt_names
    ldr x0, [x6, x4, lsl 3]
    bl sys.out_cstr
    ldp x0, x5, [sp], 16
    str x0, [sp, -16]!
    mov x0, x5
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_hex
    b .ok

.e_mzx_chk:
    // 0F B6/B7 movzx, 0F BE/BF movsx
    cmp x21, 0xb6
    b.eq .emzx
    cmp x21, 0xb7
    b.eq .emzx
    cmp x21, 0xbe
    b.eq .emzx
    cmp x21, 0xbf
    b.ne .e_bsf
.emzx:
    and x4, x21, 1
    add x1, x4, 1
    mov x0, sp
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_movzx_sp
    adr x1, t_s_movsx_sp
    cmp x21, 0xbe
    csel x0, x1, x0, ge
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok
.e_bsf:
    cmp x21, 0xbc
    b.eq .ebsf
    cmp x21, 0xbd
    b.ne .e_bswap
.ebsf:
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 2                   // F2 0F BC/BD is invalid
    b.eq .unk
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1                   // F3 prefix -> tzcnt (BC) / lzcnt (BD)
    b.eq .ecnt
    adr x0, t_s_bsf_sp
    adr x1, t_s_bsr_sp
    cmp x21, 0xbd
    csel x0, x1, x0, eq
    b .ebsf_go
.ecnt:
    adr x0, t_s_tzcnt_sp
    adr x1, t_s_lzcnt_sp
    cmp x21, 0xbd
    csel x0, x1, x0, eq
.ebsf_go:
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok
.e_bswap:
    // 0F C7: /1 (mod!=3)=cmpxchg8b/16b, /3..5 (mod!=3)=xrstors/xsavec/xsaves, /6..7 (mod==3)=rdrand/rdseed
    cmp x21, 0xc7
    b.ne .e_bswap_chk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w7, w6, 0xc0
    cmp w7, 0xc0
    b.eq .e_c7_reg
    // mod != 3: /1=cmpxchg8b/16b, /3..5=xrstors/xsavec/xsaves, /6=vmptrld(none)/vmclear(66)/vmxon(F3), /7=vmptrst(none)
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 6
    b.eq .e_c7_vm6
    cmp w7, 7
    b.eq .e_c7_vm7
    tst x24, 0x0e
    b.ne .e_simd
    cmp w7, 1
    b.eq .e_c7_cx8
    cmp w7, 3
    b.lt .e_simd
    cmp w7, 5
    b.gt .e_simd
    b .e_c7_xsave
.e_c7_vm6:
    lsr x8, x24, 1
    and x8, x8, 3
    adr x27, t_s_vmxon_sp
    cmp x8, 1
    b.eq .e_c7_vm_go
    cbnz x8, .e_simd
    adr x27, t_s_vmclear_sp
    tbnz x24, 3, .e_c7_vm_go
    adr x27, t_s_vmptrld_sp
    b .e_c7_vm_go
.e_c7_vm7:
    tst x24, 0x0e
    b.ne .e_simd
    adr x27, t_s_vmptrst_sp
.e_c7_vm_go:
    mov x0, sp
    mov x1, 8
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_c7_xsave:
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x4, t_0fc7_names
    adr x5, t_0fc764_names
    tst x24, 0x800
    csel x4, x5, x4, ne
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_c7_cx8:
    mov x0, sp
    mov x1, 8
    mov x4, 16
    tst x24, 0x800
    csel x1, x4, x1, ne
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    bl .fmt_pfx
    adr x0, t_s_cx8b_sp
    adr x4, t_s_cx16b_sp
    tst x24, 0x800
    csel x0, x4, x0, ne
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_c7_reg:
    // mod == 3: F3 0F C7 /6(64b)=senduipi, F3 0F C7 /7=rdpid; (no F2/F3) /6=rdrand, /7=rdseed
    lsr w7, w6, 3
    and w7, w7, 7
    lsr x8, x24, 1
    and x8, x8, 3
    cmp x8, 1                   // F3 prefix -> senduipi(/6) or rdpid(/7)
    b.ne .e_c7_rr
    cmp w7, 6
    b.eq .e_c7_senduipi
    cmp w7, 7
    b.ne .e_simd
    mov x0, sp
    mov x1, 4
    mov x4, 8
    cmp x20, 64
    csel x1, x4, x1, eq
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_rdpid_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_c7_senduipi:
    cmp x20, 64
    b.ne .unk
    mov x0, sp
    mov x1, 8
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    str x2, [sp, -16]!
    adr x0, t_s_senduipi_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_c7_rr:
    tst x24, 0x06
    b.ne .e_simd
    cmp w7, 6
    b.lt .e_simd
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x0, t_s_rdrand_sp
    adr x4, t_s_rdseed_sp
    cmp x1, 7
    csel x0, x4, x0, eq
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.e_bswap_chk:
    cmp x21, 0xc8
    b.lt .e_simd
    cmp x21, 0xcf
    b.gt .e_simd
    adr x0, t_s_bswap_sp
    bl sys.out_cstr
    lsr x4, x24, 8
    mov x0, x22
    and x1, x21, 7
    tst x4, 1
    b.eq .eb_nb
    orr x1, x1, 8
.eb_nb:
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.e_simd:
    // Legacy SSE2/SSE3/SSSE3/SSE4.1 (0F, 0F 38, 0F 3A)
    mov x26, 0                  // pp
    tbz x24, 3, .es_p1
    mov x26, 1
.es_p1:
    tbz x24, 1, .es_p2
    mov x26, 2
.es_p2:
    tbz x24, 2, .es_m
    mov x26, 3
.es_m:
    cmp x21, 0x38
    b.eq .es_m23
    cmp x21, 0x3a
    b.eq .es_m23
    mov x0, sp
    mov x1, 1
    mov x2, x26
    mov x3, x21
    mov x4, 0
    bl x86_simd.disasm_simd_op
    cbnz x0, .ok
    b .unk
.es_m23:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x3, x0
    mov x1, 2
    mov x4, 3
    cmp x21, 0x3a
    csel x1, x4, x1, eq
    mov x0, sp
    mov x2, x26
    mov x4, 0
    bl x86_simd.disasm_simd_op
    cbnz x0, .ok
    b .unk

    // ---- One-byte opcodes ----
.op1:
    // ALU 00..3F (sub 0..5)
    cmp x21, 0x40
    b.ge .not_alu1
    and x4, x21, 7
    cmp x4, 5
    b.gt .not_alu1
    lsr x26, x21, 3
    and x26, x26, 7 // alu
    and x27, x21, 7                  // sub
    cmp x27, 4
    b.ge .alu_acc
    mov x1, 1
    tst x27, 1
    csel x1, x22, x1, ne
    str x1, [sp, -16]!
    mov x0, sp
    add x0, x0, 16
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    ldr x4, [sp], 16            // sz
    cbz x0, .unk
    stp x1, x2, [sp, -16]!      // reg, rm_str
    str x4, [sp, -16]!
    bl .fmt_pfx
    adr x5, t_alu_names
    ldr x0, [x5, x26, lsl 3]
    bl sys.out_cstr
    ldr x26, [sp], 16
    ldp x1, x2, [sp], 16
    stp x1, x2, [sp, -16]!
    cmp x27, 2
    b.ge .al_r_rm
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.al_r_rm:
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .ok
.alu_acc:
    cmp x27, 6
    b.ge .not_alu1
    mov x4, 1
    cmp x27, 5
    csel x4, x22, x4, eq
    mov x5, 4
    cmp x4, 8
    csel x5, x5, x4, eq
    mov x0, sp
    mov x1, x5
    str x4, [sp, -16]!
    bl .dec_imm_n
    ldr x4, [sp], 16
    cbz x1, .unk
    mov x27, x0                 // val
    adr x5, t_alu_names
    ldr x0, [x5, x26, lsl 3]
    mov x26, x4                 // preserve sz across sys.out_cstr!
    bl sys.out_cstr
    mov x0, x26
    mov x1, 0
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    cmp x26, 8
    b.ne .aa_u
    lsl x0, x27, 32
    asr x0, x0, 32
    bl sys.out_shex
    b .ok
.aa_u:
    mov x0, x27
    bl sys.out_hex
    b .ok

.not_alu1:
    // inc/dec 40..4F in 16/32-bit
    cmp x20, 64
    b.eq .not_40
    cmp x21, 0x40
    b.lt .not_40
    cmp x21, 0x4f
    b.gt .not_40
    tbnz x24, 0, .unk           // LOCK illegal on reg-only inc/dec 40..4F
    adr x0, t_s_inc_sp
    adr x1, t_s_dec_sp
    cmp x21, 0x48
    csel x0, x1, x0, ge
    bl sys.out_cstr
    mov x0, x22
    and x1, x21, 7
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    b .ok
.not_40:
    // push/pop 50..5F
    cmp x21, 0x50
    b.lt .not_50
    cmp x21, 0x5f
    b.gt .not_50
    tbnz x24, 0, .unk           // LOCK prefix illegal on push/pop
    adr x0, t_s_push_sp
    adr x1, t_s_pop_sp
    cmp x21, 0x58
    csel x0, x1, x0, ge
    bl sys.out_cstr
    lsr x4, x24, 8
    and x1, x21, 7
    tst x4, 1
    b.eq .p5_nb
    orr x1, x1, 8
.p5_nb:
    mov x0, x23
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.not_50:
    // pusha(60) / popa(61) / bound(62) (16/32-bit only)
    cmp x21, 0x60
    b.eq .do_pusha
    cmp x21, 0x61
    b.eq .do_popa
    cmp x21, 0x62
    b.eq .do_bound
    // movsxd 63 (64-bit) / arpl 63 (16/32-bit)
    cmp x21, 0x63
    b.ne .not_63
    cmp x20, 64
    b.ne .do_arpl
    mov x0, sp
    mov x1, 4
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    mov x26, x1
    mov x27, x2
    adr x0, t_s_movsxd_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_cstr
    b .ok
.do_pusha:
    cmp x20, 64
    b.eq .unk
    adr x0, t_s_pusha
    cmp x20, 16
    b.eq .dpa_16
    adr x4, t_s_pushaw
    cmp x22, 2
    csel x0, x4, x0, eq
    b .dpa_em
.dpa_16:
    adr x4, t_s_pushad
    cmp x22, 4
    csel x0, x4, x0, eq
.dpa_em:
    bl sys.out_cstr
    b .ok
.do_popa:
    cmp x20, 64
    b.eq .unk
    adr x0, t_s_popa
    cmp x20, 16
    b.eq .dpo_16
    adr x4, t_s_popaw
    cmp x22, 2
    csel x0, x4, x0, eq
    b .dpa_em
.dpo_16:
    adr x4, t_s_popad
    cmp x22, 4
    csel x0, x4, x0, eq
    b .dpa_em
.do_bound:
    cmp x20, 64
    b.eq .unk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.eq .unk                   // bound is memory-only (mod != 3)
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_bound_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x22
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.do_arpl:
    mov x0, sp
    mov x1, 2
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_arpl_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, 2
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    b .ok
.not_63:
    // imul r, r/m, imm 69/6B
    cmp x21, 0x69
    b.eq .do_69
    cmp x21, 0x6b
    b.ne .not_69
.do_69:
    mov x26, 1
    cmp x21, 0x6b
    b.eq .im_w
    mov x26, 4
    cmp x22, 8
    csel x26, x26, x22, eq
.im_w:
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, x26
    bl decode_modrm_str
    cbz x0, .unk
    mov x27, x1
    str x2, [sp, -16]!
    add x0, sp, 16
    mov x1, x26
    bl .dec_imm_n
    ldr x4, [sp], 16
    cbz x1, .unk
    str x0, [sp, -16]!
    str x4, [sp, -16]!
    adr x0, t_s_imul_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, x27
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    cmp x26, 1
    b.ne .im_s4
    lsl x0, x0, 56
    asr x0, x0, 56
    b .im_sh
.im_s4:
    lsl x0, x0, 32
    asr x0, x0, 32
.im_sh:
    bl sys.out_shex
    b .ok
.not_69:
    // insb/w/d (6C/6D), outsb/w/d (6E/6F)
    cmp x21, 0x6c
    b.lt .not_6c
    cmp x21, 0x6f
    b.gt .not_6c
    bl .fmt_pfx
    cmp x21, 0x6c
    b.ne .n6c
    adr x0, t_s_insb
    bl sys.out_cstr
    b .ok
.n6c: cmp x21, 0x6d
    b.ne .n6d
    adr x0, t_s_insw
    adr x1, t_s_insd
    cmp x22, 2
    csel x0, x0, x1, eq
    bl sys.out_cstr
    b .ok
.n6d: cmp x21, 0x6e
    b.ne .n6e
    adr x0, t_s_outsb
    bl sys.out_cstr
    b .ok
.n6e:
    adr x0, t_s_outsw
    adr x1, t_s_outsd
    cmp x22, 2
    csel x0, x0, x1, eq
    bl sys.out_cstr
    b .ok
.not_6c:
    // short jcc 70..7F
    and x4, x21, 0xf0
    cmp x4, 0x70
    b.ne .not_70
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    lsl x0, x0, 56
    asr x26, x0, 56
    mov w0, 'j'
    bl sys.out_push_byte
    and x4, x21, 15
    adr x5, t_cc_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    adr x0, t_s_short_sp
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x20, 16
    b.ne .j7_h
    and x0, x0, 0xffff
.j7_h:
    bl sys.out_hex
    b .ok
.not_70:
    // ALU imm 80/81/82(16,32)/83
    cmp x21, 0x80
    b.eq .do_80
    cmp x21, 0x81
    b.eq .do_80
    cmp x21, 0x82
    b.eq .do_82
    cmp x21, 0x83
    b.ne .not_80
    b .do_80
.do_82:
    cmp x20, 64
    b.eq .unk
.do_80:
    mov x26, 1
    cmp x21, 0x80
    b.eq .d80_b
    cmp x21, 0x82
    b.eq .d80_b
    mov x26, x22
.d80_b:
    mov x27, 1
    cmp x21, 0x81
    b.ne .d80_m
    mov x27, 4
    cmp x26, 8
    csel x27, x27, x26, eq
.d80_m:
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, x27
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    add x0, sp, 16
    mov x1, x27
    bl .dec_imm_n
    ldp x4, x5, [sp], 16
    cbz x1, .unk
    stp x0, x5, [sp, -16]!      // imm, rm_str
    str x4, [sp, -16]!
    bl .fmt_pfx
    ldr x4, [sp], 16
    and x4, x4, 7
    adr x6, t_alu_names
    ldr x0, [x6, x4, lsl 3]
    bl sys.out_cstr
    ldp x0, x5, [sp], 16
    str x0, [sp, -16]!
    mov x0, x5
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    cmp x21, 0x83
    b.ne .d80_u
    lsl x0, x0, 56
    asr x0, x0, 56
    bl sys.out_shex
    b .ok
.d80_u:
    cmp x26, 8
    b.ne .d80_h
    lsl x0, x0, 32
    asr x0, x0, 32
    bl sys.out_shex
    b .ok
.d80_h:
    bl sys.out_hex
    b .ok
.not_80:
    // test 84/85, mov 88..8B, mov sreg 8C/8E, lea 8D
    cmp x21, 0x84
    b.eq .do_84
    cmp x21, 0x85
    b.eq .do_84
    cmp x21, 0x88
    b.lt .not_88
    cmp x21, 0x8b
    b.le .do_88
    cmp x21, 0x8c
    b.eq .do_8c
    cmp x21, 0x8d
    b.eq .do_8d
    cmp x21, 0x8e
    b.eq .do_8e
    b .not_88
.do_84:
    mov x26, 1
    tst x21, 1
    csel x26, x22, x26, ne
    mov x0, sp
    mov x1, x26
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_test_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.do_88:
    mov x26, 1
    tst x21, 1
    csel x26, x22, x26, ne
    mov x0, sp
    mov x1, x26
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    stp x1, x2, [sp, -16]!
    cmp x21, 0x8a
    b.ge .m8a
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.m8a:
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    b .ok
.do_8c:
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    mov x1, 2
    mov x2, 1
    cmp w6, 0xc0
    b.ne .d8c_dec
    mov x1, x22
    mov x2, 0
.d8c_dec:
    mov x0, sp
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 6
    b.ge .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    adr x3, t_sreg_names
    ldr x0, [x3, x1, lsl 3]
    bl sys.out_cstr
    b .ok
.do_8e:
    // 8E /r: mov sreg, r/m16 (or r64 when mod==3 and REX.W==1)
    mov x1, 2
    tbz x24, 11, .d8e_sz
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.ne .d8e_sz
    mov x1, 8
.d8e_sz:
    mov x0, sp
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 6
    b.ge .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    adr x3, t_sreg_names
    ldr x0, [x3, x1, lsl 3]
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.do_8d:
    // lea is memory-only (mod != 3)
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.eq .unk
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    adr x0, t_s_lea_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x22
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok

.not_88:
    // Segment push/pop: 06/07(es), 0E(cs), 16/17(ss), 1E/1F(ds) (16/32-bit only)
    cmp x21, 0x1f
    b.gt .chk_68_6a
    and x4, x21, 7
    cmp x4, 6
    b.lt .chk_68_6a
    tbnz x24, 0, .unk           // LOCK illegal on push/pop sreg
    cmp x20, 64
    b.eq .unk
    cmp x21, 0x0f
    b.eq .unk
    lsr x5, x21, 3              // 0=es, 1=cs, 2=ss, 3=ds
    adr x0, t_s_push_sp
    adr x6, t_s_pop_sp
    tst x21, 1
    csel x0, x6, x0, ne
    str x5, [sp, -16]!
    bl sys.out_cstr
    ldr x5, [sp], 16
    adr x6, t_sreg_names
    ldr x0, [x6, x5, lsl 3]
    bl sys.out_cstr
    b .ok
.chk_68_6a:
    // Legacy BCD 16/32-bit: 27(daa), 2F(das), 37(aaa), 3F(aas)
    cmp x21, 0x27
    b.eq .do_daa
    cmp x21, 0x2f
    b.eq .do_das
    cmp x21, 0x37
    b.eq .do_aaa
    cmp x21, 0x3f
    b.eq .do_aas
    // push imm16/32 (68) / push imm8 (6A)
    cmp x21, 0x6a
    b.eq .do_6a
    cmp x21, 0x68
    b.ne .chk_86_8f
    b .do_68_go
.do_daa: adr x0, t_s_daa
    b .do_leg16_z
.do_das: adr x0, t_s_das
    b .do_leg16_z
.do_aaa: adr x0, t_s_aaa
    b .do_leg16_z
.do_aas: adr x0, t_s_aas
.do_leg16_z:
    cmp x20, 64
    b.eq .unk
    bl sys.out_cstr
    b .ok
.do_68_go:
    mov x1, 4
    mov x4, 2
    cmp x22, 2
    csel x1, x4, x1, eq
    mov x0, sp
    bl .dec_imm_n
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_push_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.do_6a:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    lsl x0, x0, 56
    asr x26, x0, 56
    adr x0, t_s_push_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_shex
    b .ok
.chk_86_8f:
    // xchg r/m, r (86/87)
    cmp x21, 0x86
    b.eq .do_86
    cmp x21, 0x87
    b.ne .chk_8f
.do_86:
    mov x26, 1
    cmp x21, 0x87
    csel x26, x22, x26, eq
    mov x0, sp
    mov x1, x26
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    bl .fmt_pfx
    adr x0, t_s_xchg_sp
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x1, [sp, -16]!
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x1, [sp], 16
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.chk_8f:
    // pop r/m16/32/64 (8F /0)
    cmp x21, 0x8f
    b.ne .chk_90_97
    mov x0, sp
    mov x1, x23
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cbnz x1, .unk
    str x2, [sp, -16]!
    adr x0, t_s_pop_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.chk_90_97:
    // 90 is nop/pause when REX.B == 0; 90+r (or 90 with REX.B==1) is xchg ax/eax/rax, r
    cmp x21, 0x90
    b.lt .n90
    cmp x21, 0x97
    b.gt .n90
    cmp x21, 0x90
    b.ne .do_xchg_90
    tst x24, 0x100
    b.ne .do_xchg_90
    lsr x4, x24, 1
    and x4, x4, 3
    adr x0, t_s_nop
    adr x1, t_s_pause
    cmp x4, 1
    csel x0, x1, x0, eq
    bl sys.out_cstr
    b .ok
.do_xchg_90:
    adr x0, t_s_xchg_sp
    bl sys.out_cstr
    mov x0, x22
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x22
    and x1, x21, 7
    tst x24, 0x100
    b.eq .x90_nb
    orr x1, x1, 8
.x90_nb:
    mov x2, 1
    bl gp_name
    bl sys.out_cstr
    b .ok
.n90:
    // 98 (cbw/cwde/cdqe), 99 (cwd/cdq/cqo), 9C (pushf*), 9D (popf*), 9E (sahf), 9F (lahf)
    cmp x21, 0x98
    b.ne .n98
    adr x0, t_s_cbw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_cwde
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_cdqe
    b .out_cstr_ok
.n98: cmp x21, 0x99
    b.ne .n99
    adr x0, t_s_cwd
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_cdq
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_cqo
    b .out_cstr_ok
.n99: cmp x21, 0x9c
    b.ne .n9c
    cmp x20, 16
    b.eq .n9c_16
    adr x0, t_s_pushfw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_pushf
    b .out_cstr_ok
.n9c_16:
    adr x0, t_s_pushfd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_pushf
    b .out_cstr_ok
.n9c: cmp x21, 0x9d
    b.ne .n9d
    cmp x20, 16
    b.eq .n9d_16
    adr x0, t_s_popfw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_popf
    b .out_cstr_ok
.n9d_16:
    adr x0, t_s_popfd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_popf
    b .out_cstr_ok
.n9d: cmp x21, 0x9e
    b.ne .n9e
    adr x0, t_s_sahf
    b .out_cstr_ok
.n9e: cmp x21, 0x9f
    b.ne .n9f
    adr x0, t_s_lahf
.out_cstr_ok:
    bl sys.out_cstr
    b .ok
.n9f: cmp x21, 0x9a
    b.ne .n9a
    cmp x20, 64
    b.eq .unk
    b .do_far_ptr
.n9a:
    // moffs A0..A3: mov/movabs al/ax/eax/rax <-> [moffs]
    cmp x21, 0xa0
    b.lt .na4_chk
    cmp x21, 0xa3
    b.gt .na4_chk
    mov x0, sp
    bl dec_asize
    lsr x1, x0, 3               // 2, 4, or 8 bytes
    mov x0, sp
    bl .dec_imm_n
    cbz x1, .unk
    mov x25, x0                 // moffs addr
    mov x26, 1
    tst x21, 1
    csel x26, x22, x26, ne      // op size: 1 or x22
    // Emit `movabs ` in 64-bit mode, `mov ` in 16/32-bit mode
    adr x0, t_s_mov_sp
    adr x4, t_s_movabs_sp
    cmp x20, 64
    csel x0, x4, x0, eq
    bl sys.out_cstr
    tst x21, 2
    b.ne .moffs_st
    // Load: reg, [seg:addr]
    mov x0, x26
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    bl .emit_moffs_mem
    b .ok
.moffs_st:
    // Store: [seg:addr], reg
    bl .emit_moffs_mem
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x26
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    b .ok
.emit_moffs_mem:
    stp x29, x30, [sp, -16]!
    mov w0, '['
    bl sys.out_push_byte
    lsr x4, x24, 16
    and x4, x4, 255
    cbz x4, .emm_ns
    sub x4, x4, 1
    adr x5, t_sreg_names
    ldr x0, [x5, x4, lsl 3]
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
.emm_ns:
    mov x0, x25
    bl sys.out_hex
    mov w0, ']'
    bl sys.out_push_byte
    ldp x29, x30, [sp], 16
    ret
.na4_chk:
    cmp x21, 0xa4
    b.ne .na4
    bl .fmt_pfx
    adr x0, t_s_movsb
    bl sys.out_cstr
    b .ok
.na4: cmp x21, 0xa5
    b.ne .na5
    bl .fmt_pfx
    adr x0, t_s_movsw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_movsd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_movsq
    b .out_cstr_ok
.na5: cmp x21, 0xa6
    b.ne .na6
    bl .fmt_pfx
    adr x0, t_s_cmpsb
    b .out_cstr_ok
.na6: cmp x21, 0xa7
    b.ne .na7
    bl .fmt_pfx
    adr x0, t_s_cmpsw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_cmpsd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_cmpsq
    b .out_cstr_ok
.na7: cmp x21, 0xa8
    b.eq .do_a8
    cmp x21, 0xa9
    b.ne .na9
.do_a8:
    // test al/ax/eax/rax, imm
    mov x26, 1
    cmp x21, 0xa9
    csel x26, x22, x26, eq
    mov x27, 4
    cmp x26, 8
    csel x27, x27, x26, eq
    mov x0, sp
    mov x1, x27
    bl .dec_imm_n
    cbz x1, .unk
    mov x25, x0
    adr x0, t_s_test_sp
    bl sys.out_cstr
    mov x0, x26
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_hex
    b .ok
.na9: cmp x21, 0xaa
    b.ne .naa
    bl .fmt_pfx
    adr x0, t_s_stosb
    bl sys.out_cstr
    b .ok
.naa: cmp x21, 0xab
    b.ne .nab
    bl .fmt_pfx
    adr x0, t_s_stosw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_stosd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_stosq
    b .out_cstr_ok
.nab: cmp x21, 0xac
    b.ne .nac
    bl .fmt_pfx
    adr x0, t_s_lodsb
    bl sys.out_cstr
    b .ok
.nac: cmp x21, 0xad
    b.ne .nad
    bl .fmt_pfx
    adr x0, t_s_lodsw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_lodsd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_lodsq
    b .out_cstr_ok
.nad: cmp x21, 0xae
    b.ne .nae
    bl .fmt_pfx
    adr x0, t_s_scasb
    b .out_cstr_ok
.nae: cmp x21, 0xaf
    b.ne .naf
    bl .fmt_pfx
    adr x0, t_s_scasw
    cmp x22, 2
    b.eq .out_cstr_ok
    adr x0, t_s_scasd
    cmp x22, 4
    b.eq .out_cstr_ok
    adr x0, t_s_scasq
    b .out_cstr_ok
.naf: cmp x21, 0xc2
    b.ne .nc2
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_ret_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.nc2: cmp x21, 0xc3
    b.ne .nc3
    adr x0, t_s_ret
    bl sys.out_cstr
    b .ok
.nc3:
    // les(C4) / lds(C5) (16/32-bit only); aam(D4 ib) / aad(D5 ib) / salc(D6) (16/32-bit only); xlatb(D7)
    cmp x21, 0xc4
    b.eq .do_les
    cmp x21, 0xc5
    b.eq .do_lds
    cmp x21, 0xd4
    b.eq .do_aam_d
    cmp x21, 0xd5
    b.eq .do_aad_d
    cmp x21, 0xd6
    b.eq .do_salc_d
    cmp x21, 0xd7
    b.eq .do_xlat_d
    b .nc3_c8
.do_les: adr x27, t_s_les_sp
    b .do_lseg16
.do_lds: adr x27, t_s_lds_sp
.do_lseg16:
    cmp x20, 64
    b.eq .unk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    and w6, w6, 0xc0
    cmp w6, 0xc0
    b.eq .unk                   // les/lds are memory-only (mod != 3)
    mov x0, sp
    mov x1, x22
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    stp x1, x2, [sp, -16]!
    mov x0, x27
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    mov x0, x22
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.do_aam_d: adr x27, t_s_aam
    b .do_aamd_go
.do_aad_d: adr x27, t_s_aad
.do_aamd_go:
    cmp x20, 64
    b.eq .unk
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    mov x0, x27
    bl sys.out_cstr
    cmp x26, 0x0a
    b.eq .ok
    mov w0, ' '
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_hex
    b .ok
.do_salc_d:
    cmp x20, 64
    b.eq .unk
    adr x0, t_s_salc
    bl sys.out_cstr
    b .ok
.do_xlat_d:
    adr x0, t_s_xlatb
    bl sys.out_cstr
    b .ok
.nc3_c8:
    cmp x21, 0xc8
    b.ne .nc8
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    mov x26, x0
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x27, x0
    adr x0, t_s_enter_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_hex
    b .ok
.nc8: cmp x21, 0xc9
    b.ne .nc9
    adr x0, t_s_leave
    bl sys.out_cstr
    b .ok
.nc9: cmp x21, 0xca
    b.ne .nca
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_retf_sp
    adr x1, t_s_retfq_sp
    tst x24, 0x800
    csel x0, x1, x0, ne
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.nca: cmp x21, 0xcb
    b.ne .ncb
    adr x0, t_s_retf
    adr x1, t_s_retfq
    tst x24, 0x800
    csel x0, x1, x0, ne
    bl sys.out_cstr
    b .ok
.ncb: cmp x21, 0xcc
    b.ne .ncc
    adr x0, t_s_int3
    bl sys.out_cstr
    b .ok
.ncc: cmp x21, 0xce
    b.ne .nce
    cmp x20, 64
    b.eq .unk
    adr x0, t_s_into
    bl sys.out_cstr
    b .ok
.nce: cmp x21, 0xcf
    b.ne .ncf
    tst x24, 0x800
    b.ne .ncf_q
    cmp x20, 16
    b.eq .ncf_16
    cmp x22, 2
    b.ne .ncf_def
    adr x0, t_s_iretw
    bl sys.out_cstr
    b .ok
.ncf_16:
    cmp x22, 4
    b.ne .ncf_def
    adr x0, t_s_iretd
    bl sys.out_cstr
    b .ok
.ncf_q:
    adr x0, t_s_iretq
    bl sys.out_cstr
    b .ok
.ncf_def:
    adr x0, t_s_iret
    bl sys.out_cstr
    b .ok
.ncf: cmp x21, 0xf1
    b.ne .nf1
    adr x0, t_s_icebp
    bl sys.out_cstr
    b .ok
.nf1: cmp x21, 0xf4
    b.ne .nf4
    adr x0, t_s_hlt
    bl sys.out_cstr
    b .ok
.nf4: cmp x21, 0xf5
    b.ne .nf5
    adr x0, t_s_cmc
    bl sys.out_cstr
    b .ok
.nf5: cmp x21, 0xf6
    b.eq .do_f6
    cmp x21, 0xf7
    b.ne .nf7
.do_f6:
    // Group 3: F6 (8-bit) / F7 (16/32/64-bit)
    mov x26, 1
    cmp x21, 0xf7
    csel x26, x22, x26, eq
    // Peek modrm reg field to know if /0 (test with imm)
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    lsr w7, w6, 3
    and w7, w7, 7
    mov x27, 0
    cmp w7, 1
    b.gt .f6_ni
    mov x27, 4
    cmp x26, 8
    csel x27, x27, x26, eq
.f6_ni:
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, x27
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 1
    b.gt .f6_unary
    // /0 or /1: test r/m, imm
    str x2, [sp, -16]!
    add x0, sp, 16
    mov x1, x27
    bl .dec_imm_n
    ldr x4, [sp], 16
    cbz x1, .unk
    mov x25, x0
    str x4, [sp, -16]!
    adr x0, t_s_test_sp
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_hex
    b .ok
.f6_unary:
    stp x1, x2, [sp, -16]!
    cmp x1, 3
    b.le .f6_lk
    tbnz x24, 0, .f6_lk_bad     // LOCK illegal on mul/imul/div/idiv
    b .f6_nl
.f6_lk_bad:
    add sp, sp, 16
    b .unk
.f6_lk:
    bl .fmt_pfx                 // lock on not/neg
.f6_nl:
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    adr x4, t_g3_names
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.nf7: cmp x21, 0xf8
    b.ne .nf8
    adr x0, t_s_clc
    bl sys.out_cstr
    b .ok
.nf8: cmp x21, 0xf9
    b.ne .nf9
    adr x0, t_s_stc
    bl sys.out_cstr
    b .ok
.nf9: cmp x21, 0xfa
    b.ne .nfa
    adr x0, t_s_cli
    bl sys.out_cstr
    b .ok
.nfa: cmp x21, 0xfb
    b.ne .nfb
    adr x0, t_s_sti
    bl sys.out_cstr
    b .ok
.nfb: cmp x21, 0xfc
    b.ne .nfc
    adr x0, t_s_cld
    bl sys.out_cstr
    b .ok
.nfc: cmp x21, 0xfd
    b.ne .nfd
    adr x0, t_s_std
    bl sys.out_cstr
    b .ok
.nfd:
    // mov r, imm B0..BF
    cmp x21, 0xb0
    b.lt .not_b0
    cmp x21, 0xbf
    b.gt .not_b0
    tbnz x24, 0, .unk           // LOCK prefix illegal on mov r, imm
    mov x26, 1
    cmp x21, 0xb8
    csel x26, x22, x26, ge
    mov x0, sp
    mov x1, x26
    bl .dec_imm_n
    cbz x1, .unk
    mov x27, x0
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    lsr x4, x24, 8
    and x1, x21, 7
    tst x4, 1
    b.eq .mb_nb
    orr x1, x1, 8
.mb_nb:
    mov x0, x26
    lsr x2, x24, 5
    and x2, x2, 1
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_hex
    b .ok
.not_b0:
    // Shifts C0/C1/D0/D1/D2/D3
    cmp x21, 0xc0
    b.eq .do_sh
    cmp x21, 0xc1
    b.eq .do_sh
    cmp x21, 0xd0
    b.lt .not_sh
    cmp x21, 0xd3
    b.gt .not_sh
.do_sh:
    tbnz x24, 0, .unk           // LOCK illegal on shifts/rotates
    mov x26, 1
    tst x21, 1
    csel x26, x22, x26, ne
    mov x3, 0
    cmp x21, 0xc1
    cset x3, le
    mov x0, sp
    mov x1, x26
    mov x2, 1
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 6
    b.eq .unk
    stp x1, x2, [sp, -16]!
    adr x4, t_sh_names
    ldr x0, [x4, x1, lsl 3]
    bl sys.out_cstr
    ldp x1, x2, [sp], 16
    mov x0, x2
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    cmp x21, 0xc1
    b.le .dsh_ib
    cmp x21, 0xd1
    b.le .dsh_1
    adr x0, t_s_cl
    bl sys.out_cstr
    b .ok
.dsh_1:
    mov w0, '1'
    bl sys.out_push_byte
    b .ok
.dsh_ib:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    bl sys.out_hex
    b .ok
.not_sh:
    // x87 FPU: 9B (fwait / wait-prefixed x87) and D8..DF
    cmp x21, 0x9b
    b.eq .do_x87
    cmp x21, 0xd8
    b.lt .not_x87
    cmp x21, 0xdf
    b.gt .not_x87
.do_x87:
    mov x0, sp
    mov x1, x21
    bl x86_x87.disasm_x87
    cbnz x0, .ok
    b .unk
.not_x87:
    // mov r/m, imm C6/C7
    cmp x21, 0xc6
    b.eq .do_c6
    cmp x21, 0xc7
    b.ne .not_c6
.do_c6:
    // Check C6 F8 ib (xabort) and C7 F8 rel16/rel32 (xbegin)
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    cmp w6, 0xf8
    b.ne .do_c6_mov
    add x4, x4, 1
    str x4, [sp, DC_POS]
    cmp x21, 0xc7
    b.eq .do_xbegin_d
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_xabort_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.do_xbegin_d:
    cmp x22, 2
    b.eq .dxb_16
    mov x0, sp
    bl dec_u32
    cbz x1, .unk
    lsl x0, x0, 32
    asr x26, x0, 32
    b .dxb_out
.dxb_16:
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    lsl x0, x0, 48
    asr x26, x0, 48
.dxb_out:
    adr x0, t_s_xbegin_sp
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x22, 2
    b.ne .dxb_h
    and x0, x0, 0xffff
.dxb_h:
    bl sys.out_hex
    b .ok
.do_c6_mov:
    mov x26, 1
    cmp x21, 0xc7
    csel x26, x22, x26, eq
    mov x27, 4
    cmp x26, 8
    csel x27, x27, x26, eq
    mov x0, sp
    mov x1, x26
    mov x2, 1
    mov x3, x27
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cbnz x1, .unk
    str x2, [sp, -16]!
    add x0, sp, 16
    mov x1, x27
    bl .dec_imm_n
    ldr x4, [sp], 16
    cbz x1, .unk
    stp x0, x4, [sp, -16]!
    adr x0, t_s_mov_sp
    bl sys.out_cstr
    ldp x0, x4, [sp], 16
    str x0, [sp, -16]!
    mov x0, x4
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    ldr x0, [sp], 16
    cmp x26, 8
    b.ne .dc6_u
    lsl x0, x0, 32
    asr x0, x0, 32
    bl sys.out_shex
    b .ok
.dc6_u:
    bl sys.out_hex
    b .ok
.not_c6:
    // int imm8 CD
    cmp x21, 0xcd
    b.ne .not_cd
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_int_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.not_cd:
    // IN / OUT: E4/E5 (in al/ax/eax, imm8), E6/E7 (out imm8, al/ax/eax), EC/ED (in al/ax/eax, dx), EE/EF (out dx, al/ax/eax)
    cmp x21, 0xe4
    b.eq .do_in_imm
    cmp x21, 0xe5
    b.eq .do_in_imm
    cmp x21, 0xe6
    b.eq .do_out_imm
    cmp x21, 0xe7
    b.eq .do_out_imm
    cmp x21, 0xec
    b.eq .do_in_dx
    cmp x21, 0xed
    b.eq .do_in_dx
    cmp x21, 0xee
    b.eq .do_out_dx
    cmp x21, 0xef
    b.ne .not_inout
.do_out_dx:
    adr x0, t_s_out_dx
    bl sys.out_cstr
    b .io_ax_name
.do_in_dx:
    adr x0, t_s_in_sp
    bl sys.out_cstr
    mov x0, 1
    cmp x21, 0xed
    b.ne .ind_ax
    mov x0, x22
    cmp x0, 8
    b.ne .ind_ax
    mov x0, 4
.ind_ax:
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm_dx
    bl sys.out_cstr
    b .ok
.do_in_imm:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_in_sp
    bl sys.out_cstr
    mov x0, 1
    cmp x21, 0xe5
    b.ne .ini_ax
    mov x0, x22
    cmp x0, 8
    b.ne .ini_ax
    mov x0, 4
.ini_ax:
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    adr x0, t_s_cm
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    b .ok
.do_out_imm:
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    mov x26, x0
    adr x0, t_s_out_sp
    bl sys.out_cstr
    mov x0, x26
    bl sys.out_hex
    adr x0, t_s_cm
    bl sys.out_cstr
.io_ax_name:
    mov x0, 1
    tst x21, 1
    b.eq .io_ax_p
    mov x0, x22
    cmp x0, 8
    b.ne .io_ax_p
    mov x0, 4
.io_ax_p:
    mov x1, 0
    mov x2, 0
    bl gp_name
    bl sys.out_cstr
    b .ok
.not_inout:
    // loopne E0 / loope E1 / loop E2 / j*cxz E3
    cmp x21, 0xe0
    b.lt .not_lp_dis
    cmp x21, 0xe3
    b.gt .not_lp_dis
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    lsl x0, x0, 56
    asr x26, x0, 56
    cmp x21, 0xe3
    b.eq .dis_jcxz
    adr x0, t_s_loopne_sp
    cmp x21, 0xe0
    b.eq .dis_lp_out
    adr x0, t_s_loope_sp
    cmp x21, 0xe1
    b.eq .dis_lp_out
    adr x0, t_s_loop_sp
    b .dis_lp_out
.dis_jcxz:
    mov x0, sp
    bl dec_asize
    adr x4, t_s_jcxz_sp
    cmp x0, 16
    b.eq .dis_jcxz_s
    adr x4, t_s_jecxz_sp
    cmp x0, 32
    b.eq .dis_jcxz_s
    adr x4, t_s_jrcxz_sp
.dis_jcxz_s:
    mov x0, x4
.dis_lp_out:
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x20, 16
    b.ne .dis_lp_h
    and x0, x0, 0xffff
.dis_lp_h:
    bl sys.out_hex
    b .ok
.not_lp_dis:
    // call E8 / jmp E9 / jmp far EA / jmp short EB
    cmp x21, 0xea
    b.ne .chk_e8_e9
    cmp x20, 64
    b.eq .unk
.do_far_ptr:
    // x21 == 0x9a (call) or 0xea (jmp); offset size is x22 (2 or 4)
    mov x0, sp
    mov x1, x22
    bl .dec_imm_n
    cbz x1, .unk
    mov x26, x0                 // off
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    mov x27, x0                 // seg
    adr x0, t_s_jmp_sp
    adr x1, t_s_call_sp
    cmp x21, 0x9a
    csel x0, x1, x0, eq
    bl sys.out_cstr
    lsr x4, x20, 3
    cmp x22, x4
    b.eq .fp_no_sz
    adr x0, t_sz_w
    adr x1, t_sz_d
    cmp x22, 4
    csel x0, x1, x0, eq
    bl sys.out_cstr
.fp_no_sz:
    mov x0, x27
    bl sys.out_hex
    mov w0, ':'
    bl sys.out_push_byte
    mov x0, x26
    bl sys.out_hex
    b .ok
.chk_e8_e9:
    cmp x21, 0xe8
    b.eq .do_e8
    cmp x21, 0xe9
    b.eq .do_e8
    cmp x21, 0xeb
    b.ne .not_e8
    mov x0, sp
    bl dec_u8
    cbz x1, .unk
    lsl x0, x0, 56
    asr x26, x0, 56
    adr x0, t_s_jmps_sp
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x20, 16
    b.ne .jeb_h
    and x0, x0, 0xffff
.jeb_h:
    bl sys.out_hex
    b .ok
.do_e8:
    cmp x20, 64
    b.ne .de8_1632
    tbnz x24, 3, .unk           // 66 E8/E9 in 64-bit is undefined/divergent across Intel/AMD
    b .de8_32
.de8_1632:
    cmp x22, 2
    b.eq .de8_16
.de8_32:
    mov x0, sp
    bl dec_u32
    cbz x1, .unk
    lsl x0, x0, 32
    asr x26, x0, 32
    b .de8_em
.de8_16:
    mov x0, sp
    bl dec_u16
    cbz x1, .unk
    lsl x0, x0, 48
    asr x26, x0, 48
.de8_em:
    adr x0, t_s_call_sp
    adr x1, t_s_jmpn_sp
    cmp x21, 0xe9
    csel x0, x1, x0, eq
    bl sys.out_cstr
    ldr x4, [sp, DC_PC]
    ldr x5, [sp, DC_POS]
    add x0, x4, x5
    add x0, x0, x26
    cmp x20, 16
    b.ne .de8_h
    and x0, x0, 0xffff
.de8_h:
    bl sys.out_hex
    b .ok
.not_e8:
    // FE /0..1: inc/dec r/m8
    cmp x21, 0xfe
    b.ne .not_fe
    mov x0, sp
    mov x1, 1
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 1
    b.hi .unk
    stp x1, x2, [sp, -16]!
    bl .fmt_pfx
    ldp x1, x2, [sp], 16
    str x2, [sp, -16]!
    adr x0, t_s_inc_sp
    adr x4, t_s_dec_sp
    cmp x1, 1
    csel x0, x4, x0, eq
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.not_fe:
    // FF /0..6 (/3 = call far m16:*, /5 = jmp far m16:*)
    cmp x21, 0xff
    b.ne .unk
    ldr x4, [sp, DC_POS]
    ldr x5, [sp, DC_LEN]
    cmp x4, x5
    b.ge .unk
    ldrb w6, [x19, x4]
    lsr w7, w6, 3
    and w7, w7, 7
    cmp w7, 3
    b.eq .ff_far
    cmp w7, 5
    b.eq .ff_far
    // /0 (inc) and /1 (dec) use x22 (default 32-bit in 64-bit mode); /2,/4,/6 use x23 (default 64-bit)
    mov x1, x23
    cmp w7, 1
    csel x1, x22, x1, ls
    mov x0, sp
    mov x2, 1
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    cmp x1, 1
    b.hi .ff_nlock
    stp x1, x2, [sp, -16]!
    bl .fmt_pfx
    ldp x1, x2, [sp], 16
.ff_nlock:
    adr x0, t_s_inc_sp
    cmp x1, 0
    b.eq .ff_em
    adr x0, t_s_dec_sp
    cmp x1, 1
    b.eq .ff_em
    adr x0, t_s_call_sp
    cmp x1, 2
    b.eq .ff_em
    adr x0, t_s_jmp_sp
    cmp x1, 4
    b.eq .ff_em
    adr x0, t_s_push_sp
    cmp x1, 6
    b.ne .unk
.ff_em:
    str x2, [sp, -16]!
    bl sys.out_cstr
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok
.ff_far:
    and w8, w6, 0xc0
    cmp w8, 0xc0
    b.eq .unk                   // far indirect must be memory
    mov x0, sp
    mov x1, 0
    mov x2, 0
    mov x3, 0
    bl decode_modrm_str
    cbz x0, .unk
    and x1, x1, 7
    str x2, [sp, -16]!
    adr x0, t_s_call_far
    adr x4, t_s_jmp_far
    cmp x1, 5
    csel x0, x4, x0, eq
    bl sys.out_cstr
    // Emit size hint if non-default
    cmp x22, 8
    b.ne .fff_n8
    adr x0, t_sz_q
    bl sys.out_cstr
    b .fff_mem
.fff_n8:
    // Size hint names the whole far pointer: m16:16 = dword, m16:32 = fword
    cmp x20, 16
    b.eq .fff_16
    cmp x22, 2
    b.ne .fff_mem
    adr x0, t_sz_d
    bl sys.out_cstr
    b .fff_mem
.fff_16:
    cmp x22, 4
    b.ne .fff_mem
    adr x0, t_sz_f
    bl sys.out_cstr
.fff_mem:
    ldr x0, [sp], 16
    bl sys.out_cstr
    b .ok

.unk:
    str x25, [x28, sapphire.ST_OUT_LEN]
    adr x0, t_s_byte_sp
    bl sys.out_cstr
    ldrb w0, [x19]
    bl sys.out_hex
    mov x0, 1
    b .ret
.ok:
    ldr x0, [sp, DC_POS]
.ret:
    add sp, sp, DC_SIZE
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.fmt_pfx:
    stp x29, x30, [sp, -16]!
    tbz x24, 0, .fp_rep
    adr x0, t_s_lock_sp
    bl sys.out_cstr
.fp_rep:
    lsr x4, x24, 1
    and x4, x4, 3
    cmp x4, 1
    b.ne .fp_r2
    adr x0, t_s_rep_sp
    bl sys.out_cstr
    b .fp_ret
.fp_r2:
    cmp x4, 2
    b.ne .fp_ret
    adr x0, t_s_repne_sp
    bl sys.out_cstr
.fp_ret:
    ldp x29, x30, [sp], 16
    ret

.dec_imm_n:
    // x0=Dec*, x1=bytes(1,2,4,8) -> x0=u64, x1=ok
    cmp x1, 1
    b.eq dec_u8
    cmp x1, 2
    b.eq dec_u16
    cmp x1, 4
    b.eq dec_u32
    b dec_u64

// ---- disasm_buffer(x0=code, x1=len) ----
disasm_buffer:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]

    mov x19, x0                 // code
    mov x20, x1                 // len
    ldr x21, [x28, sapphire.ST_ORG]
    ldr x22, [x28, sapphire.ST_DIS_SRC]
    ldr x24, [x28, sapphire.ST_DIS_BITS]

    cbz x22, .go
    adr x0, t_s_bits_sp
    bl sys.out_cstr
    mov x0, x24
    bl sys.out_dec
    mov w0, 10
    bl sys.out_push_byte
    cbz x21, .hnl
    adr x0, t_s_org_sp
    bl sys.out_cstr
    mov x0, x21
    bl sys.out_hex
    mov w0, 10
    bl sys.out_push_byte
.hnl:
    mov w0, 10
    bl sys.out_push_byte

.go:
    mov x23, 0                  // off
.loop:
    cmp x23, x20
    b.ge .done
    cbnz x22, .src_l
    // Listing: addr + bytes (we print addr, then decode, simpler: print addr + insn)
    add x0, x21, x23
    mov x1, 8
    bl sys.out_hex_pad
    adr x0, t_s_col2
    bl sys.out_cstr
    b .do_one
.src_l:
    mov w0, 9
    bl sys.out_push_byte
.do_one:
    add x0, x19, x23
    sub x1, x20, x23
    add x2, x21, x23
    mov x3, x24
    bl disasm_one
    add x23, x23, x0
    mov w0, 10
    bl sys.out_push_byte
    b .loop

.done:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ---- Disassembler String Tables ----
t_s_bits_sp:   byte "bits ",0
t_s_org_sp:    byte "org ",0
t_s_col2:      byte ":  ",0
t_s_byte_sp:   byte "byte ",0
t_s_cm:        byte ", ",0
t_s_plus:      byte " + ",0
t_s_minus:     byte " - ",0
t_s_rel_sp:    byte "rel ",0
t_s_lock_sp:   byte "lock ",0
t_s_rep_sp:    byte "rep ",0
t_s_repne_sp:  byte "repne ",0
t_s_short_sp:  byte " short ",0
t_s_near_sp:   byte " near ",0
t_s_jmps_sp:   byte "jmp short ",0
t_s_jmpn_sp:   byte "jmp near ",0
t_s_jmp_sp:    byte "jmp ",0
t_s_call_sp:   byte "call ",0
t_s_mov_sp:    byte "mov ",0
t_s_lea_sp:    byte "lea ",0
t_s_test_sp:   byte "test ",0
t_s_imul_sp:   byte "imul ",0
t_s_movzx_sp:  byte "movzx ",0
t_s_movsx_sp:  byte "movsx ",0
t_s_movsxd_sp: byte "movsxd ",0
t_s_bsf_sp:    byte "bsf ",0
t_s_bsr_sp:    byte "bsr ",0
t_s_bswap_sp:  byte "bswap ",0
t_s_cmov:      byte "cmov",0
t_s_set:       byte "set",0
t_s_push_sp:   byte "push ",0
t_s_pop_sp:    byte "pop ",0
t_s_inc_sp:    byte "inc ",0
t_s_dec_sp:    byte "dec ",0
t_s_int_sp:    byte "int ",0
t_s_nop:       byte "nop",0
t_s_hlt:       byte "hlt",0
t_s_ret:       byte "ret",0
t_s_retf:      byte "retf",0
t_s_leave:     byte "leave",0
t_s_int3:      byte "int3",0
t_s_cli:       byte "cli",0
t_s_sti:       byte "sti",0
t_s_cld:       byte "cld",0
t_s_std:       byte "std",0
t_s_movsb:     byte "movsb",0
t_s_stosb:     byte "stosb",0
t_s_stosw:     byte "stosw",0
t_s_stosd:     byte "stosd",0
t_s_lodsb:     byte "lodsb",0
t_s_cpuid:     byte "cpuid",0
t_s_rdtsc:     byte "rdtsc",0
t_s_ud2:       byte "ud2",0
t_s_syscall:   byte "syscall",0
t_s_xgetbv:    byte "xgetbv",0
t_s_lfence:    byte "lfence",0
t_s_mfence:    byte "mfence",0
t_s_sfence:    byte "sfence",0
t_s_mm:        byte "mm",0
t_s_cl:        byte "cl",0
t_s_in_sp:     byte "in ",0
t_s_out_sp:    byte "out ",0
t_s_out_dx:    byte "out dx, ",0
t_s_cm_dx:     byte ", dx",0
t_s_insb:      byte "insb",0
t_s_insw:      byte "insw",0
t_s_insd:      byte "insd",0
t_s_outsb:     byte "outsb",0
t_s_outsw:     byte "outsw",0
t_s_outsd:     byte "outsd",0
t_s_pause:     byte "pause",0
t_s_into:      byte "into",0
t_s_iret:      byte "iret",0
t_s_iretw:     byte "iretw",0
t_s_iretd:     byte "iretd",0
t_s_iretq:     byte "iretq",0
t_s_icebp:     byte "icebp",0
t_s_wrmsr:     byte "wrmsr",0
t_s_rdmsr:     byte "rdmsr",0
t_s_rdpmc:     byte "rdpmc",0
t_s_rdtscp:    byte "rdtscp",0
t_s_wbinvd:    byte "wbinvd",0
t_s_invd:      byte "invd",0
t_s_clts:      byte "clts",0
t_s_swapgs:    byte "swapgs",0
t_s_sysret:    byte "sysret",0
t_s_sysretq:   byte "sysretq",0
t_s_sysenter:  byte "sysenter",0
t_s_sysexit:   byte "sysexit",0
t_s_sysexitq:  byte "sysexitq",0
t_s_xsetbv:    byte "xsetbv",0
t_s_lar_sp:    byte "lar ",0
t_s_lsl_sp:    byte "lsl ",0
t_0f00_0:      byte "sldt ",0
t_0f00_1:      byte "str ",0
t_0f00_2:      byte "lldt ",0
t_0f00_3:      byte "ltr ",0
t_0f00_4:      byte "verr ",0
t_0f00_5:      byte "verw ",0
t_0f01_0:      byte "sgdt ",0
t_0f01_1:      byte "sidt ",0
t_0f01_2:      byte "lgdt ",0
t_0f01_3:      byte "lidt ",0
t_0f01_7:      byte "invlpg ",0
t_fg_0:        byte "rdfsbase ",0
t_fg_1:        byte "rdgsbase ",0
t_fg_2:        byte "wrfsbase ",0
t_fg_3:        byte "wrgsbase ",0
t_s_retf_sp:   byte "retf ",0
t_s_retfq:     byte "retfq",0
t_s_retfq_sp:  byte "retfq ",0
t_s_jmp_far:   byte "jmp far ",0
t_s_call_far:  byte "call far ",0
t_ae_0:        byte "fxsave ",0
t_ae_1:        byte "fxrstor ",0
t_ae_4:        byte "xsave ",0
t_ae_5:        byte "xrstor ",0
t_ae_6:        byte "xsaveopt ",0
t_ae64_0:      byte "fxsave64 ",0
t_ae64_1:      byte "fxrstor64 ",0
t_ae64_4:      byte "xsave64 ",0
t_ae64_5:      byte "xrstor64 ",0
t_ae64_6:      byte "xsaveopt64 ",0
t_c7_3:        byte "xrstors ",0
t_c7_4:        byte "xsavec ",0
t_c7_5:        byte "xsaves ",0
t_c764_3:      byte "xrstors64 ",0
t_c764_4:      byte "xsavec64 ",0
t_c764_5:      byte "xsaves64 ",0
t_s_crc32_sp:  byte "crc32 ",0
t_s_popcnt_sp: byte "popcnt ",0
t_s_lzcnt_sp:  byte "lzcnt ",0
t_s_tzcnt_sp:  byte "tzcnt ",0
t_bt_0:        byte "bt ",0
t_bt_1:        byte "bts ",0
t_bt_2:        byte "btr ",0
t_bt_3:        byte "btc ",0
t_s_zmm:       byte "zmm",0
t_s_kmovw:     byte "kmovw ",0
t_s_kmovq:     byte "kmovq ",0
t_s_vmovdqu64: byte "vmovdqu64 ",0
t_s_vmovdqu32: byte "vmovdqu32 ",0
t_s_vmovdqa64: byte "vmovdqa64 ",0
t_s_vmovdqa32: byte "vmovdqa32 ",0
t_s_vmovups:   byte "vmovups ",0
t_s_vmovaps:   byte "vmovaps ",0
t_s_nop_sp:    byte "nop ",0
t_s_movbe_sp:  byte "movbe ",0
t_s_push_fs:   byte "push fs",0
t_s_pop_fs:    byte "pop fs",0
t_s_push_gs:   byte "push gs",0
t_s_pop_gs:    byte "pop gs",0
t_s_shld_sp:   byte "shld ",0
t_s_shrd_sp:   byte "shrd ",0
t_s_cmpxchg_sp: byte "cmpxchg ",0
t_s_xadd_sp:   byte "xadd ",0
t_s_cx8b_sp:   byte "cmpxchg8b ",0
t_s_cx16b_sp:  byte "cmpxchg16b ",0
t_s_rdrand_sp: byte "rdrand ",0
t_s_rdseed_sp: byte "rdseed ",0
t_s_xchg_sp:   byte "xchg ",0
t_s_cbw:       byte "cbw",0
t_s_cwde:      byte "cwde",0
t_s_cdqe:      byte "cdqe",0
t_s_cwd:       byte "cwd",0
t_s_cdq:       byte "cdq",0
t_s_cqo:       byte "cqo",0
t_s_pushf:     byte "pushf",0
t_s_popf:      byte "popf",0
t_s_pushfw:    byte "pushfw",0
t_s_popfw:     byte "popfw",0
t_s_pushfd:    byte "pushfd",0
t_s_popfd:     byte "popfd",0
t_s_sahf:      byte "sahf",0
t_s_lahf:      byte "lahf",0
t_s_movsw:     byte "movsw",0
t_s_movsd:     byte "movsd",0
t_s_movsq:     byte "movsq",0
t_s_cmpsb:     byte "cmpsb",0
t_s_cmpsw:     byte "cmpsw",0
t_s_cmpsd:     byte "cmpsd",0
t_s_cmpsq:     byte "cmpsq",0
t_s_stosq:     byte "stosq",0
t_s_lodsw:     byte "lodsw",0
t_s_lodsd:     byte "lodsd",0
t_s_lodsq:     byte "lodsq",0
t_s_scasb:     byte "scasb",0
t_s_scasw:     byte "scasw",0
t_s_scasd:     byte "scasd",0
t_s_scasq:     byte "scasq",0
t_s_ret_sp:    byte "ret ",0
t_s_enter_sp:  byte "enter ",0
t_s_cmc:       byte "cmc",0
t_s_clc:       byte "clc",0
t_s_stc:       byte "stc",0
t_s_not_sp:    byte "not ",0
t_s_neg_sp:    byte "neg ",0
t_s_mul_sp:    byte "mul ",0
t_s_div_sp:    byte "div ",0
t_s_idiv_sp:   byte "idiv ",0
t_s_loopne_sp: byte "loopne ",0
t_s_loope_sp:  byte "loope ",0
t_s_loop_sp:   byte "loop ",0
t_s_jcxz_sp:   byte "jcxz ",0
t_s_jecxz_sp:  byte "jecxz ",0
t_s_jrcxz_sp:  byte "jrcxz ",0
t_s_andn_sp:   byte "andn ",0
t_s_bextr_sp:  byte "bextr ",0
t_s_blsi_sp:   byte "blsi ",0
t_s_blsmsk_sp: byte "blsmsk ",0
t_s_blsr_sp:   byte "blsr ",0
t_s_bzhi_sp:   byte "bzhi ",0
t_s_mulx_sp:   byte "mulx ",0
t_s_pdep_sp:   byte "pdep ",0
t_s_pext_sp:   byte "pext ",0
t_s_rorx_sp:   byte "rorx ",0
t_s_sarx_sp:   byte "sarx ",0
t_s_shlx_sp:   byte "shlx ",0
t_s_shrx_sp:   byte "shrx ",0
t_s_adcx_sp:   byte "adcx ",0
t_s_adox_sp:   byte "adox ",0
t_s_invpcid_sp: byte "invpcid ",0
t_s_smsw_sp:   byte "smsw ",0
t_s_lmsw_sp:   byte "lmsw ",0
t_s_monitor:   byte "monitor",0
t_s_mwait:     byte "mwait",0
t_s_clac:      byte "clac",0
t_s_stac:      byte "stac",0
t_s_endbr64:   byte "endbr64",0
t_s_endbr32:   byte "endbr32",0
t_s_clf_sp:    byte "clflush ",0
t_s_clfo_sp:   byte "clflushopt ",0
t_s_clwb_sp:   byte "clwb ",0
t_s_lss_sp:    byte "lss ",0
t_s_lfs_sp:    byte "lfs ",0
t_s_lgs_sp:    byte "lgs ",0
t_s_ud1_sp:    byte "ud1 ",0
t_s_ud0_sp:    byte "ud0 ",0
t_s_rdpid_sp:  byte "rdpid ",0
t_s_pusha:     byte "pusha",0
t_s_popa:      byte "popa",0
t_s_pushaw:    byte "pushaw",0
t_s_popaw:     byte "popaw",0
t_s_pushad:    byte "pushad",0
t_s_popad:     byte "popad",0
t_s_bound_sp:  byte "bound ",0
t_s_arpl_sp:   byte "arpl ",0
t_s_daa:       byte "daa",0
t_s_das:       byte "das",0
t_s_aaa:       byte "aaa",0
t_s_aas:       byte "aas",0
t_s_movabs_sp: byte "movabs ",0
t_s_les_sp:    byte "les ",0
t_s_lds_sp:    byte "lds ",0
t_s_aam:       byte "aam",0
t_s_aad:       byte "aad",0
t_s_salc:      byte "salc",0
t_s_xlatb:     byte "xlatb",0
t_s_vmxon_sp:     byte "vmxon ",0
t_s_vmxoff:       byte "vmxoff",0
t_s_vmclear_sp:   byte "vmclear ",0
t_s_vmptrld_sp:   byte "vmptrld ",0
t_s_vmptrst_sp:   byte "vmptrst ",0
t_s_vmread_sp:    byte "vmread ",0
t_s_vmwrite_sp:   byte "vmwrite ",0
t_s_vmlaunch:     byte "vmlaunch",0
t_s_vmresume:     byte "vmresume",0
t_s_vmcall:       byte "vmcall",0
t_s_vmfunc:       byte "vmfunc",0
t_s_invept_sp:    byte "invept ",0
t_s_invvpid_sp:   byte "invvpid ",0
t_s_vmrun:        byte "vmrun",0
t_s_vmload:       byte "vmload",0
t_s_vmsave:       byte "vmsave",0
t_s_vmmcall:      byte "vmmcall",0
t_s_stgi:         byte "stgi",0
t_s_clgi:         byte "clgi",0
t_s_skinit:       byte "skinit",0
t_s_invlpga:      byte "invlpga",0
t_s_xbegin_sp:    byte "xbegin ",0
t_s_xend:         byte "xend",0
t_s_xabort_sp:    byte "xabort ",0
t_s_xtest:        byte "xtest",0
t_s_incsspd_sp:   byte "incsspd ",0
t_s_incsspq_sp:   byte "incsspq ",0
t_s_rdsspd_sp:    byte "rdsspd ",0
t_s_rdsspq_sp:    byte "rdsspq ",0
t_s_saveprevssp:  byte "saveprevssp",0
t_s_rstorssp_sp:  byte "rstorssp ",0
t_s_wrssd_sp:     byte "wrssd ",0
t_s_wrssq_sp:     byte "wrssq ",0
t_s_wrussd_sp:    byte "wrussd ",0
t_s_wrussq_sp:    byte "wrussq ",0
t_s_setssbsy:     byte "setssbsy",0
t_s_clrssbsy_sp:  byte "clrssbsy ",0
t_s_rdpkru:       byte "rdpkru",0
t_s_wrpkru:       byte "wrpkru",0
t_s_wbnoinvd:     byte "wbnoinvd",0
t_s_rsm:          byte "rsm",0
t_s_serialize:    byte "serialize",0
t_s_movdiri_sp:   byte "movdiri ",0
t_s_movdir64b_sp: byte "movdir64b ",0
t_s_enqcmd_sp:    byte "enqcmd ",0
t_s_enqcmds_sp:   byte "enqcmds ",0
t_s_umonitor_sp:  byte "umonitor ",0
t_s_umwait_sp:    byte "umwait ",0
t_s_tpause_sp:    byte "tpause ",0
t_s_getsec:       byte "getsec",0
t_s_invlpgb:      byte "invlpgb",0
t_s_tlbsync:      byte "tlbsync",0
t_s_rdpru:        byte "rdpru",0
t_s_mcommit:      byte "mcommit",0
t_s_clzero:       byte "clzero",0
t_s_monitorx:     byte "monitorx",0
t_s_mwaitx:       byte "mwaitx",0
t_s_hreset_sp:    byte "hreset ",0
t_s_uiret:        byte "uiret",0
t_s_testui:       byte "testui",0
t_s_clui:         byte "clui",0
t_s_stui:         byte "stui",0
t_s_senduipi_sp:  byte "senduipi ",0
align 8
t_0f01_fix_tbl:
    qword 0xc1, t_s_vmcall,   0xc2, t_s_vmlaunch, 0xc3, t_s_vmresume, 0xc4, t_s_vmxoff
    qword 0xc8, t_s_monitor,  0xc9, t_s_mwait,    0xca, t_s_clac,     0xcb, t_s_stac
    qword 0xd0, t_s_xgetbv,   0xd1, t_s_xsetbv,   0xd4, t_s_vmfunc,   0xd5, t_s_xend
    qword 0xd6, t_s_xtest,    0xd8, t_s_vmrun,    0xd9, t_s_vmmcall,  0xda, t_s_vmload
    qword 0xdb, t_s_vmsave,   0xdc, t_s_stgi,     0xdd, t_s_clgi,     0xde, t_s_skinit
    qword 0xdf, t_s_invlpga,  0xe8, t_s_serialize,0xee, t_s_rdpkru,   0xef, t_s_wrpkru
    qword 0xf8, t_s_swapgs,   0xf9, t_s_rdtscp,   0xfa, t_s_monitorx, 0xfb, t_s_mwaitx
    qword 0xfc, t_s_clzero,   0xfd, t_s_rdpru,    0xfe, t_s_invlpgb,  0xff, t_s_tlbsync
    qword 0, 0
t_g3_names:    qword 0,0,t_s_not_sp,t_s_neg_sp,t_s_mul_sp,t_s_imul_sp,t_s_div_sp,t_s_idiv_sp
t_bt_names:    qword t_bt_0,t_bt_1,t_bt_2,t_bt_3
t_0f00_names:  qword t_0f00_0,t_0f00_1,t_0f00_2,t_0f00_3,t_0f00_4,t_0f00_5
t_0f01_names:  qword t_0f01_0,t_0f01_1,t_0f01_2,t_0f01_3,0,0,0,t_0f01_7
t_fsgs_names:  qword t_fg_0,t_fg_1,t_fg_2,t_fg_3
t_0fae_names:  qword t_ae_0,t_ae_1,0,0,t_ae_4,t_ae_5,t_ae_6,0
t_0fae64_names: qword t_ae64_0,t_ae64_1,0,0,t_ae64_4,t_ae64_5,t_ae64_6,0
t_0fc7_names:  qword 0,0,0,t_c7_3,t_c7_4,t_c7_5,0,0
t_0fc764_names: qword 0,0,0,t_c764_3,t_c764_4,t_c764_5,0,0
t_sz_b:        byte "byte ",0
t_sz_w:        byte "word ",0
t_sz_d:        byte "dword ",0
t_sz_q:        byte "qword ",0
t_sz_f:        byte "fword ",0
t_sz_o:        byte "oword ",0
t_sz_y:        byte "yword ",0
t_sz_t:        byte "tword ",0

t_r_al: byte "al",0
t_r_cl: byte "cl",0
t_r_dl: byte "dl",0
t_r_bl: byte "bl",0
t_r_ah: byte "ah",0
t_r_ch: byte "ch",0
t_r_dh: byte "dh",0
t_r_bh: byte "bh",0
t_r_spl: byte "spl",0
t_r_bpl: byte "bpl",0
t_r_sil: byte "sil",0
t_r_dil: byte "dil",0
t_r_r8b: byte "r8b",0
t_r_r9b: byte "r9b",0
t_r_r10b: byte "r10b",0
t_r_r11b: byte "r11b",0
t_r_r12b: byte "r12b",0
t_r_r13b: byte "r13b",0
t_r_r14b: byte "r14b",0
t_r_r15b: byte "r15b",0
t_r_ax: byte "ax",0
t_r_cx: byte "cx",0
t_r_dx: byte "dx",0
t_r_bx: byte "bx",0
t_r_sp: byte "sp",0
t_r_bp: byte "bp",0
t_r_si: byte "si",0
t_r_di: byte "di",0
t_r_r8w: byte "r8w",0
t_r_r9w: byte "r9w",0
t_r_r10w: byte "r10w",0
t_r_r11w: byte "r11w",0
t_r_r12w: byte "r12w",0
t_r_r13w: byte "r13w",0
t_r_r14w: byte "r14w",0
t_r_r15w: byte "r15w",0
t_r_eax: byte "eax",0
t_r_ecx: byte "ecx",0
t_r_edx: byte "edx",0
t_r_ebx: byte "ebx",0
t_r_esp: byte "esp",0
t_r_ebp: byte "ebp",0
t_r_esi: byte "esi",0
t_r_edi: byte "edi",0
t_r_r8d: byte "r8d",0
t_r_r9d: byte "r9d",0
t_r_r10d: byte "r10d",0
t_r_r11d: byte "r11d",0
t_r_r12d: byte "r12d",0
t_r_r13d: byte "r13d",0
t_r_r14d: byte "r14d",0
t_r_r15d: byte "r15d",0
t_r_rax: byte "rax",0
t_r_rcx: byte "rcx",0
t_r_rdx: byte "rdx",0
t_r_rbx: byte "rbx",0
t_r_rsp: byte "rsp",0
t_r_rbp: byte "rbp",0
t_r_rsi: byte "rsi",0
t_r_rdi: byte "rdi",0
t_r_r8: byte "r8",0
t_r_r9: byte "r9",0
t_r_r10: byte "r10",0
t_r_r11: byte "r11",0
t_r_r12: byte "r12",0
t_r_r13: byte "r13",0
t_r_r14: byte "r14",0
t_r_r15: byte "r15",0
t_sr0: byte "es",0
t_sr1: byte "cs",0
t_sr2: byte "ss",0
t_sr3: byte "ds",0
t_sr4: byte "fs",0
t_sr5: byte "gs",0
t_rm0: byte "bx + si",0
t_rm1: byte "bx + di",0
t_rm2: byte "bp + si",0
t_rm3: byte "bp + di",0
t_rm4: byte "si",0
t_rm5: byte "di",0
t_rm6: byte "bp",0
t_rm7: byte "bx",0
t_c0: byte "o",0
t_c1: byte "no",0
t_c2: byte "b",0
t_c3: byte "ae",0
t_c4: byte "e",0
t_c5: byte "ne",0
t_c6: byte "be",0
t_c7: byte "a",0
t_c8: byte "s",0
t_c9: byte "ns",0
t_c10: byte "p",0
t_c11: byte "np",0
t_c12: byte "l",0
t_c13: byte "ge",0
t_c14: byte "le",0
t_c15: byte "g",0
t_al0: byte "add ",0
t_al1: byte "or ",0
t_al2: byte "adc ",0
t_al3: byte "sbb ",0
t_al4: byte "and ",0
t_al5: byte "sub ",0
t_al6: byte "xor ",0
t_al7: byte "cmp ",0
t_sh0: byte "rol ",0
t_sh1: byte "ror ",0
t_sh2: byte "rcl ",0
t_sh3: byte "rcr ",0
t_sh4: byte "shl ",0
t_sh5: byte "shr ",0
t_sh6: byte "sal ",0
t_sh7: byte "sar ",0

align 8
t_gp8_nr: qword t_r_al,t_r_cl,t_r_dl,t_r_bl,t_r_ah,t_r_ch,t_r_dh,t_r_bh
t_gp8_r:  qword t_r_al,t_r_cl,t_r_dl,t_r_bl,t_r_spl,t_r_bpl,t_r_sil,t_r_dil,t_r_r8b,t_r_r9b,t_r_r10b,t_r_r11b,t_r_r12b,t_r_r13b,t_r_r14b,t_r_r15b
t_gp16:   qword t_r_ax,t_r_cx,t_r_dx,t_r_bx,t_r_sp,t_r_bp,t_r_si,t_r_di,t_r_r8w,t_r_r9w,t_r_r10w,t_r_r11w,t_r_r12w,t_r_r13w,t_r_r14w,t_r_r15w
t_gp32:   qword t_r_eax,t_r_ecx,t_r_edx,t_r_ebx,t_r_esp,t_r_ebp,t_r_esi,t_r_edi,t_r_r8d,t_r_r9d,t_r_r10d,t_r_r11d,t_r_r12d,t_r_r13d,t_r_r14d,t_r_r15d
t_gp64:   qword t_r_rax,t_r_rcx,t_r_rdx,t_r_rbx,t_r_rsp,t_r_rbp,t_r_rsi,t_r_rdi,t_r_r8,t_r_r9,t_r_r10,t_r_r11,t_r_r12,t_r_r13,t_r_r14,t_r_r15
t_sreg_names: qword t_sr0,t_sr1,t_sr2,t_sr3,t_sr4,t_sr5
t_rm16_names: qword t_rm0,t_rm1,t_rm2,t_rm3,t_rm4,t_rm5,t_rm6,t_rm7
t_cc_names: qword t_c0,t_c1,t_c2,t_c3,t_c4,t_c5,t_c6,t_c7,t_c8,t_c9,t_c10,t_c11,t_c12,t_c13,t_c14,t_c15
t_alu_names: qword t_al0,t_al1,t_al2,t_al3,t_al4,t_al5,t_al6,t_al7
t_sh_names: qword t_sh0,t_sh1,t_sh2,t_sh3,t_sh4,t_sh5,t_sh6,t_sh7
