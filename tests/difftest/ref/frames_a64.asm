// Structured Stack Frame Blocks (`frame save ... locals(...) align 16 ... end`)
// Deterministic prologue/epilogue expansion matching C17 src/asm_core.c byte-for-byte.

FRAME_CONST_MAX = 4096

struct ActiveFrame
    active:       u64
    frame_id:     u64
    cond_depth:   u64
    open_line:    u64
    n_saved:      u64
    n_saved_d:    u64
    outargs_size: u64
    locals_size:  u64
    save_base:    u64
    dsave_base:   u64
    save_area:    u64
    split_sub:    u64
    frame_size:   u64
    a64_preidx:   u64
    call_align:   u64
    save_regs:    u8[32]
    save_dregs:   u8[32]
end
assert ActiveFrame.SIZE == 184

FR_ACTIVE     = ActiveFrame.active
FR_ID         = ActiveFrame.frame_id
FR_CDEPTH     = ActiveFrame.cond_depth
FR_LINE       = ActiveFrame.open_line
FR_NSAVED     = ActiveFrame.n_saved
FR_NSAVED_D   = ActiveFrame.n_saved_d
FR_OUTARGS_SZ = ActiveFrame.outargs_size
FR_LOCALS_SZ  = ActiveFrame.locals_size
FR_SAVE_BASE  = ActiveFrame.save_base
FR_DSAVE_BASE = ActiveFrame.dsave_base
FR_SAVE_AREA  = ActiveFrame.save_area
FR_SPLIT_SUB  = ActiveFrame.split_sub
FR_FRAME_SZ   = ActiveFrame.frame_size
FR_A64_PRE    = ActiveFrame.a64_preidx
FR_CALL_ALIGN = ActiveFrame.call_align
FR_SAVED      = ActiveFrame.save_regs
FR_SAVED_D    = ActiveFrame.save_dregs
FR_SIZE       = ActiveFrame.SIZE

struct FrameConst
    frame_id: u64
    name:     u64
    val:      u64
end
assert FrameConst.SIZE == 24

FC_FID  = FrameConst.frame_id
FC_NAME = FrameConst.name
FC_VAL  = FrameConst.val
FC_SIZE = FrameConst.SIZE

align 4
// add_const(x0=frame_id, x1=name, x2=val)
add_const:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2

    ldr x4, [x28, sapphire.ST_FRAME_CONSTS]
    cbnz x4, .ac_have
    mov x0, FRAME_CONST_MAX * FC_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_FRAME_CONSTS]
    mov x4, x0
.ac_have:
    ldr x5, [x28, sapphire.ST_FRAME_CONST_LEN]
    cmp x5, FRAME_CONST_MAX
    b.ge .ac_done
    mov x6, FC_SIZE
    madd x7, x5, x6, x4
    str x19, [x7, FC_FID]
    str x20, [x7, FC_NAME]
    str x21, [x7, FC_VAL]
    add x5, x5, 1
    str x5, [x28, sapphire.ST_FRAME_CONST_LEN]
.ac_done:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// lookup_const(x0=frame_id, x1=name) -> x0=val, x1=found(1/0)
lookup_const:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0                 // fid
    mov x20, x1                 // name
    ldr x21, [x28, sapphire.ST_FRAME_CONSTS]
    ldr x22, [x28, sapphire.ST_FRAME_CONST_LEN]
    cbz x21, .lc_no
    mov x23, 0
.lc_lp:
    cmp x23, x22
    b.ge .lc_no
    mov x4, FC_SIZE
    madd x24, x23, x4, x21
    ldr x5, [x24, FC_FID]
    cmp x5, x19
    b.ne .lc_nx
    ldr x0, [x24, FC_NAME]
    mov x1, x20
    bl sys.streq
    cbnz x0, .lc_yes
.lc_nx:
    add x23, x23, 1
    b .lc_lp
.lc_yes:
    ldr x0, [x24, FC_VAL]
    mov x1, 1
    b .lc_ret
.lc_no:
    mov x0, 0
    mov x1, 0
.lc_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// ---- Local String Buffer Formatting Helpers ----
// buf_cstr(x0=dst_ptr, x1=cstr) -> x0=new_dst_ptr
buf_cstr:
.bc_lp:
    ldrb w2, [x1], 1
    cbz w2, .bc_done
    strb w2, [x0], 1
    b .bc_lp
.bc_done:
    strb wzr, [x0]
    ret

// buf_u64(x0=dst_ptr, x1=u64 val) -> x0=new_dst_ptr
buf_u64:
    stp x29, x30, [sp, -48]!
    add x2, sp, 44
    mov x3, x2
    mov x4, 10
.bu_lp:
    udiv x5, x1, x4
    msub x6, x5, x4, x1
    add w6, w6, '0'
    strb w6, [x2, -1]!
    mov x1, x5
    cbnz x1, .bu_lp
.bu_cp:
    cmp x2, x3
    b.ge .bu_end
    ldrb w6, [x2], 1
    strb w6, [x0], 1
    b .bu_cp
.bu_end:
    strb wzr, [x0]
    ldp x29, x30, [sp], 48
    ret

// emit_synth_str(x0=text, x1=mod, x2=scope, x3=bits, x4=file, x5=line)
emit_synth_str:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // text
    mov x20, x1                 // mod
    mov x21, x2                 // scope
    mov x22, x3                 // bits
    mov x23, x4                 // file
    mov x24, x5                 // line
    str xzr, [sp, 80]           // pos = 0

    mov x0, x19
    bl sys.strlen
    mov x2, x0                  // len
    mov x0, x23
    cbnz x0, .es_have_f
    adr x0, .s_frame_file
.es_have_f:
    mov x1, x19
    bl lexer.lex_source
    mov x25, x0                 // toks
    mov x26, x1                 // ntoks

    ldr x6, [x28, sapphire.ST_ARCH]
    cmp x6, sapphire.ARCH_AARCH64
    b.eq .es_a64
    mov x0, x25
    mov x1, x26
    add x2, sp, 80
    mov x3, x23
    mov x4, x22
    bl x86_enc.parse_insn
    b .es_emit
.es_a64:
    mov x0, x25
    mov x1, x26
    add x2, sp, 80
    mov x3, x23
    bl a64_enc.parse_insn
.es_emit:
    cbz x0, .es_ret
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x23
    mov x5, x24
    bl core.emit_insn_stmt
.es_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.s_frame_file: byte "<frame>", 0

align 4
// parse_a64_dreg(x0=name) -> x0=rnum (0..31) or -1
parse_a64_dreg:
    ldrb w1, [x0]
    orr w1, w1, 32
    cmp w1, 'd'
    b.ne .pd_no
    ldrb w2, [x0, 1]
    cmp w2, '0'
    b.lt .pd_no
    cmp w2, '9'
    b.gt .pd_no
    cmp w2, '0'
    b.ne .pd_num
    ldrb w3, [x0, 2]
    cbnz w3, .pd_no
.pd_num:
    mov x3, 0
    add x4, x0, 1
.pd_lp:
    ldrb w2, [x4], 1
    cbz w2, .pd_ok
    sub w2, w2, '0'
    cmp w2, 9
    b.hi .pd_no
    mov x5, 10
    madd x3, x3, x5, x2
    cmp x3, 31
    b.gt .pd_no
    b .pd_lp
.pd_ok:
    mov x0, x3
    ret
.pd_no:
    mov x0, -1
    ret

// parse_save_reg(x0=name) -> x0=rnum (or -1), x1=is_dreg(0/1)
parse_save_reg:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x2, [x28, sapphire.ST_ARCH]
    cmp x2, sapphire.ARCH_AARCH64
    b.eq .psr_a64
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP64
    b.eq .psr_x64_gp
    cmp x0, x86_enc.XR_XMM
    b.ne .psr_bad
    cmp x1, 16
    b.ge .psr_bad
    mov x0, x1
    mov x1, 1
    b .psr_ret
.psr_x64_gp:
    cmp x1, 4                   // reject rsp
    b.eq .psr_bad
    mov x0, x1
    mov x1, 0
    b .psr_ret
.psr_a64:
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X
    b.ne .psr_try_d
    cmp x1, 31                  // reject xzr
    b.ge .psr_bad
    mov x0, x1
    mov x1, 0
    b .psr_ret
.psr_try_d:
    mov x0, x19
    bl parse_a64_dreg
    cmp x0, 0
    b.lt .psr_bad
    mov x1, 1
    b .psr_ret
.psr_bad:
    mov x0, -1
    mov x1, 0
.psr_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Emit Helpers for Prologue & Epilogue ----
// Helper: emit_a64_pair(x0=op_str, x1=reg_ch('x'|'d'), x2=r0, x3=r1, x4=off, x5=mode(0=off,1=pre_neg,2=post), x6=ctx_ptr)
// ctx_ptr points to {mod(0), scope(8), bits(16), file(24), line(32)}
emit_a64_pair:
    stp x29, x30, [sp, -192]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    // [sp, 80..183] = char buf[104]
    mov x19, x1                 // reg_ch
    mov x20, x2                 // r0
    mov x21, x3                 // r1
    mov x22, x4                 // off
    mov x23, x5                 // mode
    mov x24, x6                 // ctx_ptr
    add x25, sp, 80             // buf

    mov x1, x0
    mov x0, x25
    bl buf_cstr                 // "stp " / "ldp "
    strb w19, [x0], 1
    mov x1, x20
    bl buf_u64
    adr x1, s_cm
    bl buf_cstr
    strb w19, [x0], 1
    mov x1, x21
    bl buf_u64
    cmp x23, 1
    b.eq .ep_pre
    cmp x23, 2
    b.eq .ep_post
    adr x1, s_sp_off
    bl buf_cstr
    mov x1, x22
    bl buf_u64
    adr x1, s_rb
    bl buf_cstr
    b .ep_go
.ep_pre:
    adr x1, s_sp_neg
    bl buf_cstr
    mov x1, x22
    bl buf_u64
    adr x1, s_rbb
    bl buf_cstr
    b .ep_go
.ep_post:
    adr x1, s_sp_post
    bl buf_cstr
    mov x1, x22
    bl buf_u64
.ep_go:
    mov x0, x25
    ldr x1, [x24, 0]
    ldr x2, [x24, 8]
    ldr x3, [x24, 16]
    ldr x4, [x24, 24]
    ldr x5, [x24, 32]
    bl emit_synth_str
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 192
    ret

// emit_a64_single(x0=op_str, x1=reg_ch('x'|'d'), x2=r, x3=off, x4=ctx_ptr)
emit_a64_single:
    stp x29, x30, [sp, -176]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    // [sp, 64..167] = buf
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x22, x4
    add x23, sp, 64

    mov x1, x0
    mov x0, x23
    bl buf_cstr
    strb w19, [x0], 1
    mov x1, x20
    bl buf_u64
    adr x1, s_sp_off
    bl buf_cstr
    mov x1, x21
    bl buf_u64
    adr x1, s_rb
    bl buf_cstr

    mov x0, x23
    ldr x1, [x22, 0]
    ldr x2, [x22, 8]
    ldr x3, [x22, 16]
    ldr x4, [x22, 24]
    ldr x5, [x22, 32]
    bl emit_synth_str
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 176
    ret

// emit_prefix_u64(x0=prefix_str, x1=val, x2=ctx_ptr)
emit_prefix_u64:
    stp x29, x30, [sp, -160]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x1
    mov x20, x2
    add x21, sp, 48
    mov x1, x0
    mov x0, x21
    bl buf_cstr
    mov x1, x19
    bl buf_u64
    mov x0, x21
    ldr x1, [x20, 0]
    ldr x2, [x20, 8]
    ldr x3, [x20, 16]
    ldr x4, [x20, 24]
    ldr x5, [x20, 32]
    bl emit_synth_str
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 160
    ret

// emit_prefix_str(x0=prefix_str, x1=suffix_str, x2=ctx_ptr)
emit_prefix_str:
    stp x29, x30, [sp, -160]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x1
    mov x20, x2
    add x21, sp, 48
    mov x1, x0
    mov x0, x21
    bl buf_cstr
    mov x1, x19
    bl buf_cstr
    mov x0, x21
    ldr x1, [x20, 0]
    ldr x2, [x20, 8]
    ldr x3, [x20, 16]
    ldr x4, [x20, 24]
    ldr x5, [x20, 32]
    bl emit_synth_str
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 160
    ret

s_stp:      byte "stp ", 0
s_ldp:      byte "ldp ", 0
s_str:      byte "str ", 0
s_ldr:      byte "ldr ", 0
s_cm:       byte ", ", 0
s_sp_off:   byte ", [sp, ", 0
s_sp_neg:   byte ", [sp, -", 0
s_sp_post:  byte ", [sp], ", 0
s_rb:       byte "]", 0
s_rbb:      byte "]!", 0
s_a64_sub:  byte "sub sp, sp, ", 0
s_a64_add:  byte "add sp, sp, ", 0
s_x64_sub:  byte "sub rsp, ", 0
s_x64_add:  byte "add rsp, ", 0
s_x64_push: byte "push ", 0
s_x64_pop:  byte "pop ", 0

align 4
// emit_x64_xmm(x0=is_load(0=store,1=load), x1=rnum, x2=off, x3=ctx_ptr)
emit_x64_xmm:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    sub sp, sp, 128
    mov x19, x0                 // is_load
    mov x20, x1                 // rnum
    mov x21, x2                 // off
    mov x22, x3                 // ctx*
    mov x0, sp
    cbnz x19, .exx_ld
    adr x1, s_x64_mdu_st
    bl buf_cstr
    cbz x21, .exx_st_cl
    adr x1, s_plus
    bl buf_cstr
    mov x1, x21
    bl buf_u64
.exx_st_cl:
    adr x1, s_rbr_xmm
    bl buf_cstr
    mov x1, x20
    bl buf_u64
    b .exx_em
.exx_ld:
    adr x1, s_x64_mdu_ld
    bl buf_cstr
    mov x1, x20
    bl buf_u64
    adr x1, s_cm_owrsp
    bl buf_cstr
    cbz x21, .exx_ld_cl
    adr x1, s_plus
    bl buf_cstr
    mov x1, x21
    bl buf_u64
.exx_ld_cl:
    mov w2, ']'
    strb w2, [x0], 1
    strb wzr, [x0]
.exx_em:
    mov x0, sp
    ldr x1, [x22, 0]
    ldr x2, [x22, 8]
    ldr x3, [x22, 16]
    ldr x4, [x22, 24]
    ldr x5, [x22, 32]
    bl emit_synth_str
    add sp, sp, 128
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
s_x64_mdu_st: byte "movdqu oword [rsp", 0
s_x64_mdu_ld: byte "movdqu xmm", 0
s_cm_owrsp:   byte ", oword [rsp", 0
s_rbr_xmm:    byte "], xmm", 0
s_plus:       byte " + ", 0
align 4

// emit_prologue(x0=mod, x1=scope, x2=bits, x3=fr*, x4=file, x5=line)
emit_prologue:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    // [sp, 64..103] = ctx {mod, scope, bits, file, line}
    str x0, [sp, 64]
    str x1, [sp, 72]
    str x2, [sp, 80]
    str x4, [sp, 88]
    str x5, [sp, 96]
    mov x19, x3                 // ActiveFrame*
    add x20, sp, 64             // ctx*

    ldr x6, [x28, sapphire.ST_ARCH]
    cmp x6, sapphire.ARCH_AARCH64
    b.ne .pr_x64

    // AArch64 prologue
    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .pr_ret
    ldr x21, [x19, FR_SAVE_AREA]
    ldr x22, [x19, FR_NSAVED]
    ldr x6, [x19, FR_A64_PRE]
    cbz x6, .pr_a64_sub

    // Pre-index path: stp x[0], x[1], [sp, -frame_size]!
    adr x0, s_stp
    mov x1, 'x'
    add x7, x19, FR_SAVED
    ldrb w2, [x7, 0]
    ldrb w3, [x7, 1]
    mov x4, x21
    mov x5, 1
    mov x6, x20
    bl emit_a64_pair
    mov x23, 2
.pr_pre_lp:
    add x7, x23, 1
    cmp x7, x22
    b.ge .pr_pre_odd
    adr x0, s_stp
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    lsl x4, x23, 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    add x23, x23, 2
    b .pr_pre_lp
.pr_pre_odd:
    tst x22, 1
    b.eq .pr_a64_d
    sub x23, x22, 1
    adr x0, s_str
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    lsl x3, x23, 3
    mov x4, x20
    bl emit_a64_single
    b .pr_a64_d

.pr_a64_sub:
    adr x0, s_a64_sub
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
    ldr x24, [x19, FR_SAVE_BASE]
    mov x23, 0
.pr_sub_lp:
    add x7, x23, 1
    cmp x7, x22
    b.ge .pr_sub_odd
    adr x0, s_stp
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    add x4, x24, x23, lsl 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    add x23, x23, 2
    b .pr_sub_lp
.pr_sub_odd:
    tst x22, 1
    b.eq .pr_a64_d
    sub x23, x22, 1
    adr x0, s_str
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x3, x24, x23, lsl 3
    mov x4, x20
    bl emit_a64_single

.pr_a64_d:
    ldr x22, [x19, FR_NSAVED_D]
    cbz x22, .pr_a64_split
    ldr x24, [x19, FR_DSAVE_BASE]
    mov x23, 0
.pr_d_lp:
    add x7, x23, 1
    cmp x7, x22
    b.ge .pr_d_odd
    adr x0, s_stp
    mov x1, 'd'
    add x8, x19, FR_SAVED_D
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    add x4, x24, x23, lsl 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    add x23, x23, 2
    b .pr_d_lp
.pr_d_odd:
    tst x22, 1
    b.eq .pr_a64_split
    sub x23, x22, 1
    adr x0, s_str
    mov x1, 'd'
    add x8, x19, FR_SAVED_D
    ldrb w2, [x8, x23]
    add x3, x24, x23, lsl 3
    mov x4, x20
    bl emit_a64_single
.pr_a64_split:
    ldr x21, [x19, FR_SPLIT_SUB]
    cbz x21, .pr_ret
    adr x0, s_a64_sub
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
    b .pr_ret

.pr_x64:
    ldr x22, [x19, FR_NSAVED]
    mov x23, 0
.pr_x64_lp:
    cmp x23, x22
    b.ge .pr_x64_sub
    add x8, x19, FR_SAVED
    ldrb w1, [x8, x23]
    mov x0, 8
    mov x2, 1
    bl x86_dis.gp_name
    mov x1, x0
    adr x0, s_x64_push
    mov x2, x20
    bl emit_prefix_str
    add x23, x23, 1
    b .pr_x64_lp
.pr_x64_sub:
    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .pr_ret
    adr x0, s_x64_sub
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
    // Save XMM registers (16B slots starting at dsave_base)
    ldr x22, [x19, FR_NSAVED_D]
    cbz x22, .pr_ret
    ldr x24, [x19, FR_DSAVE_BASE]
    mov x23, 0
.pr_x64_xmm_lp:
    cmp x23, x22
    b.ge .pr_ret
    add x8, x19, FR_SAVED_D
    ldrb w1, [x8, x23]
    add x2, x24, x23, lsl 4
    mov x0, 0                   // store
    mov x3, x20
    bl emit_x64_xmm
    add x23, x23, 1
    b .pr_x64_xmm_lp

.pr_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret

// emit_epilogue(x0=mod, x1=scope, x2=bits, x3=fr*, x4=file, x5=line)
emit_epilogue:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x0, [sp, 64]
    str x1, [sp, 72]
    str x2, [sp, 80]
    str x4, [sp, 88]
    str x5, [sp, 96]
    mov x19, x3
    add x20, sp, 64

    ldr x6, [x28, sapphire.ST_ARCH]
    cmp x6, sapphire.ARCH_AARCH64
    b.ne .ep_x64

    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .ep_ret
    ldr x21, [x19, FR_SPLIT_SUB]
    cbz x21, .ep_a64_d
    adr x0, s_a64_add
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
.ep_a64_d:
    ldr x21, [x19, FR_SAVE_AREA]

    // Restore d-registers in reverse order
    ldr x22, [x19, FR_NSAVED_D]
    cbz x22, .ep_a64_gp
    ldr x24, [x19, FR_DSAVE_BASE]
    tst x22, 1
    b.eq .ep_d_pairs
    sub x23, x22, 1
    adr x0, s_ldr
    mov x1, 'd'
    add x8, x19, FR_SAVED_D
    ldrb w2, [x8, x23]
    add x3, x24, x23, lsl 3
    mov x4, x20
    bl emit_a64_single
.ep_d_pairs:
    and x23, x22, ~1
    sub x23, x23, 2
.ep_d_lp:
    cmp x23, 0
    b.lt .ep_a64_gp
    adr x0, s_ldp
    mov x1, 'd'
    add x8, x19, FR_SAVED_D
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    add x4, x24, x23, lsl 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    sub x23, x23, 2
    b .ep_d_lp

.ep_a64_gp:
    ldr x22, [x19, FR_NSAVED]
    ldr x6, [x19, FR_A64_PRE]
    cbz x6, .ep_a64_add

    tst x22, 1
    b.eq .ep_pre_pairs
    sub x23, x22, 1
    adr x0, s_ldr
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    lsl x3, x23, 3
    mov x4, x20
    bl emit_a64_single
.ep_pre_pairs:
    and x23, x22, ~1
    sub x23, x23, 2
.ep_pre_lp:
    cmp x23, 2
    b.lt .ep_pre_last
    adr x0, s_ldp
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    lsl x4, x23, 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    sub x23, x23, 2
    b .ep_pre_lp
.ep_pre_last:
    adr x0, s_ldp
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, 0]
    ldrb w3, [x8, 1]
    mov x4, x21
    mov x5, 2
    mov x6, x20
    bl emit_a64_pair
    b .ep_ret

.ep_a64_add:
    ldr x24, [x19, FR_SAVE_BASE]
    tst x22, 1
    b.eq .ep_add_pairs
    sub x23, x22, 1
    adr x0, s_ldr
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x3, x24, x23, lsl 3
    mov x4, x20
    bl emit_a64_single
.ep_add_pairs:
    and x23, x22, ~1
    sub x23, x23, 2
.ep_add_lp:
    cmp x23, 0
    b.lt .ep_add_sp
    adr x0, s_ldp
    mov x1, 'x'
    add x8, x19, FR_SAVED
    ldrb w2, [x8, x23]
    add x9, x23, 1
    ldrb w3, [x8, x9]
    add x4, x24, x23, lsl 3
    mov x5, 0
    mov x6, x20
    bl emit_a64_pair
    sub x23, x23, 2
    b .ep_add_lp
.ep_add_sp:
    adr x0, s_a64_add
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
    b .ep_ret

.ep_x64:
    // Restore XMM registers in reverse order before releasing frame
    ldr x22, [x19, FR_NSAVED_D]
    cbz x22, .ep_x64_add
    ldr x24, [x19, FR_DSAVE_BASE]
    sub x23, x22, 1
.ep_x64_xmm_lp:
    cmp x23, 0
    b.lt .ep_x64_add
    add x8, x19, FR_SAVED_D
    ldrb w1, [x8, x23]
    add x2, x24, x23, lsl 4
    mov x0, 1                   // load
    mov x3, x20
    bl emit_x64_xmm
    sub x23, x23, 1
    b .ep_x64_xmm_lp
.ep_x64_add:
    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .ep_x64_pops
    adr x0, s_x64_add
    mov x1, x21
    mov x2, x20
    bl emit_prefix_u64
.ep_x64_pops:
    ldr x22, [x19, FR_NSAVED]
    sub x23, x22, 1
.ep_x64_lp:
    cmp x23, 0
    b.lt .ep_ret
    add x8, x19, FR_SAVED
    ldrb w1, [x8, x23]
    mov x0, 8
    mov x2, 1
    bl x86_dis.gp_name
    mov x1, x0
    adr x0, s_x64_pop
    mov x2, x20
    bl emit_prefix_str
    sub x23, x23, 1
    b .ep_x64_lp

.ep_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret

// is_portable_save_role(x0=role) -> x0=1 if lr, s0..s5, arg0..arg5, ret0..ret1, t0..t1 else 0
is_portable_save_role:
    ldrb w1, [x0]
    cmp w1, 'l'
    b.ne .ipsr_s
    ldrb w2, [x0, 1]
    cmp w2, 'r'
    b.ne .ipsr_no
    ldrb w2, [x0, 2]
    cbnz w2, .ipsr_no
    mov x0, 1
    ret
.ipsr_s:
    cmp w1, 's'
    b.ne .ipsr_t
    ldrb w2, [x0, 1]
    sub w2, w2, '0'
    cmp w2, 5
    b.hi .ipsr_no
    ldrb w2, [x0, 2]
    cbnz w2, .ipsr_no
    mov x0, 1
    ret
.ipsr_t:
    cmp w1, 't'
    b.ne .ipsr_a
    ldrb w2, [x0, 1]
    sub w2, w2, '0'
    cmp w2, 1
    b.hi .ipsr_no
    ldrb w2, [x0, 2]
    cbnz w2, .ipsr_no
    mov x0, 1
    ret
.ipsr_a:
    cmp w1, 'a'
    b.ne .ipsr_r
    ldrb w2, [x0, 1]
    cmp w2, 'r'
    b.ne .ipsr_no
    ldrb w2, [x0, 2]
    cmp w2, 'g'
    b.ne .ipsr_no
    ldrb w2, [x0, 3]
    sub w2, w2, '0'
    cmp w2, 5
    b.hi .ipsr_no
    ldrb w2, [x0, 4]
    cbnz w2, .ipsr_no
    mov x0, 1
    ret
.ipsr_r:
    cmp w1, 'r'
    b.ne .ipsr_no
    ldrb w2, [x0, 1]
    cmp w2, 'e'
    b.ne .ipsr_no
    ldrb w2, [x0, 2]
    cmp w2, 't'
    b.ne .ipsr_no
    ldrb w2, [x0, 3]
    sub w2, w2, '0'
    cmp w2, 1
    b.hi .ipsr_no
    ldrb w2, [x0, 4]
    cbnz w2, .ipsr_no
    mov x0, 1
    ret
.ipsr_no:
    mov x0, 0
    ret

// ---- Parse `frame [save ...] [locals(...)] [align 16]` ----
// parse_open(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
//   Caller passes cond_depth at [sp+0] and out_fr* at [sp+8] (before call, so at [sp+176] and [sp+184] after prologue)
//   Returns x0=ok(1/0)
parse_open:
    mov x10, 0
    b parse_open_impl

parse_open_portable:
    mov x10, 1

parse_open_impl:
    stp x29, x30, [sp, -176]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Local slots:
    // [sp, 88]=mod, [sp, 96]=scope, [sp, 104]=bits, [sp, 112]=kw_line
    // [sp, 120]=seen_save, [sp, 128]=seen_save_d, [sp, 136]=want_call_align
    // [sp, 144]=fr* (ActiveFrame*), [sp, 152]=cond_depth, [sp, 160]=tmp_lname, [sp, 168]=is_portable
    str x10, [sp, 168]
    str x0, [sp, 88]
    str x1, [sp, 96]
    str x2, [sp, 104]
    str x7, [sp, 112]
    str xzr, [sp, 120]
    str xzr, [sp, 128]
    str xzr, [sp, 136]
    ldr x8, [sp, 176]           // cond_depth
    ldr x9, [sp, 184]           // out_fr*
    str x8, [sp, 152]
    str x9, [sp, 144]

    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file

    // Check 64-bit mode on x86 (ARCH_X86 == 0)
    ldr x10, [x28, sapphire.ST_ARCH]
    cbnz x10, .po_init
    ldr x11, [sp, 104]
    cmp x11, 64
    b.ne .err_bits64

.po_init:
    // Zero ActiveFrame struct (152 bytes = 19 u64s)
    mov x23, x9                 // fr*
    mov x10, 0
.po_zero:
    str xzr, [x23, x10]
    add x10, x10, 8
    cmp x10, FR_SIZE
    b.lt .po_zero

    ldr x10, [x28, sapphire.ST_NEXT_FRAME]
    add x10, x10, 1
    str x10, [x28, sapphire.ST_NEXT_FRAME]
    str x10, [x23, FR_ID]
    ldr x10, [sp, 152]
    str x10, [x23, FR_CDEPTH]
    ldr x10, [sp, 112]
    str x10, [x23, FR_LINE]

.po_clause_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .po_hdr_done
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x24, x0                 // tok*
    ldr x9, [x24, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_NEWLINE
    b.eq .po_hdr_done
    cbz x9, .po_hdr_done
    cmp x9, sapphire.TOK_COMMA
    b.ne .po_chk_ident
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    b .po_clause_lp

.po_chk_ident:
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_hdr
    ldr x25, [x24, sapphire.TK_TEXT] // clause text
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

    mov x0, x25
    adr x1, .kw_save
    bl sys.strcaseeq
    cbnz x0, .cl_save

    mov x0, x25
    adr x1, .kw_locals
    bl sys.strcaseeq
    cbnz x0, .cl_locals

    mov x0, x25
    adr x1, .kw_outargs
    bl sys.strcaseeq
    cbnz x0, .cl_outargs

    mov x0, x25
    adr x1, .kw_align
    bl sys.strcaseeq
    cbnz x0, .cl_align
    b .err_clause

// ---- save <reg>[..<reg2>], ... ----
.cl_save:
.sv_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_save_reg
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x24, x0
    ldr x9, [x24, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_save_reg
    ldr x25, [x24, sapphire.TK_TEXT]

    // Stop if next clause keyword ('locals', 'outargs', or 'align')
    mov x0, x25
    adr x1, .kw_locals
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    mov x0, x25
    adr x1, .kw_outargs
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    mov x0, x25
    adr x1, .kw_align
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp

    // Check abi.<role> inside `frame save` (e.g. abi.lr, abi.s0, abi.fs0)
    mov x0, x25
    adr x1, .kw_abi
    bl sys.streq
    cbz x0, .sv_phys
    ldr x8, [x21]
    add x10, x8, 2
    cmp x10, x20
    b.ge .sv_phys
    mov x0, x19
    add x1, x8, 1
    bl lexer.tok_ptr
    ldr x11, [x0, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_DOT
    b.ne .sv_phys
    mov x0, x19
    add x1, x8, 2
    bl lexer.tok_ptr
    ldr x11, [x0, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_IDENT
    b.ne .err_save_reg
    ldr x0, [x0, sapphire.TK_TEXT]
    add x8, x8, 3
    str x8, [x21]
    ldr x10, [sp, 168]          // is_portable
    cbz x10, .sv_abi_resolve
    mov x26, x0
    bl is_portable_save_role
    cbz x0, .err_port_role
    mov x0, x26
.sv_abi_resolve:
    bl core_abi.abi_resolve_role
    cbz x0, .err_save_reg
    cmp x0, 4                   // abi.lr on x86-64: 0-instruction no-op
    b.eq .sv_after_reg
    cmp x0, 1
    b.eq .sv_abi_gp
    cmp x0, 2
    b.ne .err_save_reg
    ldr x10, [sp, 168]
    cbnz x10, .err_port_role
    mov x26, x1
    mov x27, 1
    mov x9, x26
    b .sv_add_range
.sv_abi_gp:
    ldr x10, [sp, 168]          // is_portable
    cbz x10, .sv_abi_gp_ok
    // x26 = role name, x1 = resolved GP reg_num
    mov x27, x1
    ldr x0, [x28, sapphire.ST_ABI]
    bl core_abi.pin_find_by_reg
    cbz x0, .sv_abi_gp_unpinned
    ldr x4, [x0, core_abi.PIN_NAME]
    mov x0, x22
    ldr x1, [sp, 112]
    mov x2, x27
    mov x3, x26
    bl core_abi.err_pin_reserved
    b .fail_skip
.sv_abi_gp_unpinned:
    mov x1, x27
.sv_abi_gp_ok:
    mov x26, x1
    mov x27, 0
    mov x9, x26
    b .sv_add_range

.sv_phys:
    ldr x10, [sp, 168]
    cbz x10, .sv_phys_native
    mov x0, x25
    bl core_abi.pin_find
    cbz x0, .err_port_phys
    bl core_abi.pin_active_reg
    cmp x0, 0
    b.lt .sv_phys_pin_unmap
    mov x2, x0
    mov x0, x22
    ldr x1, [sp, 112]
    mov x3, 0
    mov x4, x25
    bl core_abi.err_pin_reserved
    b .fail_skip
.sv_phys_pin_unmap:
    mov x0, x22
    ldr x1, [sp, 112]
    mov x2, x25
    bl core_abi.err_pin_unmapped
    b .fail_skip
.sv_phys_native:
    mov x0, x25
    bl parse_save_reg
    cmp x0, 0
    b.lt .err_save_reg
    mov x26, x0                 // r_start
    mov x27, x1                 // is_dreg
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

    // Check optional `..reg2` (tokenized as TOK_DOT + TOK_DOT_IDENT)
    mov x9, x26                 // r_end = r_start
    add x10, x8, 1
    cmp x10, x20
    b.ge .sv_add_range
    stp x9, x8, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x11, [x0, sapphire.TK_KIND]
    ldp x9, x8, [sp], 16
    cmp x11, sapphire.TOK_DOT
    b.ne .sv_add_range
    stp x9, x8, [sp, -16]!
    mov x0, x19
    add x1, x8, 1
    bl lexer.tok_ptr
    mov x12, x0
    ldp x9, x8, [sp], 16
    ldr x11, [x12, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_DOT_IDENT
    b.ne .sv_add_range
    // Parse reg2 = text + 1
    ldr x0, [x12, sapphire.TK_TEXT]
    add x0, x0, 1
    bl parse_save_reg
    cmp x0, 0
    b.lt .err_save_rng
    cmp x1, x27
    b.ne .err_save_rng
    cmp x0, x26
    b.lt .err_save_rng
    mov x9, x0                  // r_end
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]

.sv_add_range:
    // Loop r = x26..x9
.sv_r_lp:
    cmp x26, x9
    b.gt .sv_after_reg
    mov x10, 1
    lsl x10, x10, x26
    cbnz x27, .sv_add_d
    ldr x11, [sp, 120]          // seen_save
    tst x11, x10
    b.ne .err_save_dup
    orr x11, x11, x10
    str x11, [sp, 120]
    ldr x12, [x23, FR_NSAVED]
    cmp x12, 32
    b.ge .err_save_reg
    add x13, x23, FR_SAVED
    strb w26, [x13, x12]
    add x12, x12, 1
    str x12, [x23, FR_NSAVED]
    b .sv_r_nx
.sv_add_d:
    ldr x11, [sp, 128]          // seen_save_d
    tst x11, x10
    b.ne .err_save_dup
    orr x11, x11, x10
    str x11, [sp, 128]
    ldr x12, [x23, FR_NSAVED_D]
    cmp x12, 32
    b.ge .err_save_reg
    add x13, x23, FR_SAVED_D
    strb w26, [x13, x12]
    add x12, x12, 1
    str x12, [x23, FR_NSAVED_D]
.sv_r_nx:
    add x26, x26, 1
    b .sv_r_lp

.sv_after_reg:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .po_clause_lp
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
    b.ne .po_clause_lp
    // Peek after comma: if 'locals' or 'align', consume comma and return to clause loop
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .po_clause_lp
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .sv_lp
    ldr x25, [x0, sapphire.TK_TEXT]
    mov x0, x25
    adr x1, .kw_locals
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    mov x0, x25
    adr x1, .kw_outargs
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    mov x0, x25
    adr x1, .kw_align
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    b .sv_lp

// ---- locals(name: type[count], ...) ----
.cl_locals:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_loc_lp
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_LPAREN
    b.ne .err_loc_lp
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

.loc_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_loc_rp
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x24, x0
    ldr x9, [x24, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_RPAREN
    b.eq .loc_done
    cmp x9, sapphire.TOK_NEWLINE
    b.eq .err_loc_rp
    cbz x9, .err_loc_rp
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_loc_syn
    ldr x10, [x24, sapphire.TK_TEXT]
    str x10, [sp, 160]          // lname
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_loc_syn
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COLON
    b.ne .err_loc_syn
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_loc_syn
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x24, x0
    ldr x9, [x24, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .err_loc_syn
    ldr x25, [x24, sapphire.TK_TEXT] // type name
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

    // Primitive types via shared core_decl.lookup_prim_type
    mov x0, x25
    ldr x1, [sp, 104]           // bits
    bl core_decl.lookup_prim_type
    cbnz x0, .lt_prim_ok

    // Struct type: TypeName or mod.TypeName -> lookup <TypeName>.SIZE
    ldr x26, [sp, 88]           // tmod = mod
    ldr x8, [x21]
    add x9, x8, 1
    cmp x9, x20
    b.ge .lt_struct_lu
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_DOT
    b.ne .lt_struct_lu
    mov x0, x19
    ldr x1, [x21]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_IDENT
    b.ne .lt_struct_lu
    ldr x27, [x0, sapphire.TK_TEXT] // nested type name
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    mov x0, x26
    mov x1, x25
    bl core.find_mod_in_scope
    cmp x0, 0
    b.lt .err_loc_type
    mov x26, x0
    mov x25, x27
.lt_struct_lu:
    mov x0, x25
    adr x1, .s_SIZE
    bl sys.str_join_dot
    mov x1, x0
    mov x0, x26
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .err_loc_type
    bl core.sym_ptr
    ldr x4, [x0, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_CONST
    b.ne .err_loc_type
    ldr x0, [x0, sapphire.SM_ADDR]
    mov x1, x26
    mov x2, -1
    bl core.eval_layout_int
    cbz x2, .fail_skip
    cbnz x1, .err_loc_type
    mov x26, x0                 // elem_sz
    b .lt_chk_arr

.lt_prim_ok:
    mov x26, x0

.lt_chk_arr:
    mov x27, 1                  // count = 1
    ldr x8, [x21]
    cmp x8, x20
    b.ge .lt_add
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_LBRACKET
    b.ne .lt_add
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail_skip
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    bl core.eval_layout_int
    cbz x2, .fail_skip
    cbnz x1, .err_loc_syn
    mov x27, x0                 // count
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_loc_syn
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_RBRACKET
    b.ne .err_loc_syn
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

.lt_add:
    ldr x0, [x23, FR_ID]
    ldr x1, [sp, 160]           // lname
    ldr x2, [x23, FR_LOCALS_SZ]
    bl add_const
    mul x9, x26, x27
    ldr x10, [x23, FR_LOCALS_SZ]
    add x10, x10, x9
    str x10, [x23, FR_LOCALS_SZ]

    ldr x8, [x21]
    cmp x8, x20
    b.ge .loc_lp
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
    b.ne .loc_lp
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    b .loc_lp

.loc_done:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    b .po_clause_lp

// ---- outargs <expr> ----
.cl_outargs:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail_skip
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    bl core.eval_layout_int
    cbz x2, .fail_skip
    cbnz x1, .err_outargs
    add x0, x0, 7
    and x0, x0, ~7
    str x0, [x23, FR_OUTARGS_SZ]
    b .po_clause_lp

// ---- align 16 ----
.cl_align:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .fail_skip
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    bl core.eval_layout_int
    cbz x2, .fail_skip
    cbnz x1, .err_align
    cmp x0, 16
    b.ne .err_align
    mov x9, 1
    str x9, [sp, 136]           // want_call_align = 1
    str x9, [x23, FR_CALL_ALIGN]
    b .po_clause_lp

// ---- Compute Layout & Emit Prologue ----
.po_hdr_done:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    // Shift local constants by outargs_size (clause-order independent)
    ldr x7, [x23, FR_OUTARGS_SZ]
    cbz x7, .lay_arch
    ldr x8, [x28, sapphire.ST_FRAME_CONSTS]
    cbz x8, .lay_arch
    ldr x9, [x28, sapphire.ST_FRAME_CONST_LEN]
    ldr x10, [x23, FR_ID]
    mov x11, 0
.oa_shift_lp:
    cmp x11, x9
    b.ge .lay_arch
    mov x12, FC_SIZE
    madd x13, x11, x12, x8
    ldr x14, [x13, FC_FID]
    cmp x14, x10
    b.ne .oa_shift_nx
    ldr x15, [x13, FC_VAL]
    add x15, x15, x7
    str x15, [x13, FC_VAL]
.oa_shift_nx:
    add x11, x11, 1
    b .oa_shift_lp

.lay_arch:
    ldr x6, [x28, sapphire.ST_ARCH]
    cmp x6, sapphire.ARCH_AARCH64
    b.ne .lay_x64

    // AArch64 layout: body_size = outargs_size + locals_size
    ldr x7, [x23, FR_OUTARGS_SZ]
    ldr x8, [x23, FR_LOCALS_SZ]
    add x7, x7, x8              // body_size
    add x8, x7, 7
    and x8, x8, ~7              // save_base
    str x8, [x23, FR_SAVE_BASE]
    ldr x9, [x23, FR_NSAVED]
    add x10, x8, x9, lsl 3      // dsave_base
    str x10, [x23, FR_DSAVE_BASE]
    ldr x11, [x23, FR_NSAVED_D]
    add x12, x10, x11, lsl 3    // raw_sz

    add x14, x9, x11            // total saved regs
    cbz x14, .lay_a64_single
    cmp x12, 504
    b.hi .lay_a64_split

.lay_a64_single:
    add x13, x12, 15
    and x13, x13, ~15           // frame_size
    str x13, [x23, FR_FRAME_SZ]
    str x13, [x23, FR_SAVE_AREA]
    str xzr, [x23, FR_SPLIT_SUB]
    // Validate add/sub imm: <= 4095 or (low12 == 0 && <= 4095<<12)
    cmp x13, 4095
    b.ls .lay_a64_s_ok
    tst x13, 0xFFF
    b.ne .err_a64_sz
    lsr x15, x13, 12
    cmp x15, 4095
    b.hi .err_a64_sz
.lay_a64_s_ok:
    mov x14, 0
    cbnz x7, .lay_a64_pre_st
    cmp x9, 2
    b.lt .lay_a64_pre_st
    cmp x13, 504
    b.hi .lay_a64_pre_st
    mov x14, 1
.lay_a64_pre_st:
    str x14, [x23, FR_A64_PRE]
    b .lay_consts

.lay_a64_split:
    // Automatic >504B split frame: save regs in upper save_area, then sub sp for body
    str xzr, [x23, FR_SAVE_BASE]
    lsl x10, x9, 3
    str x10, [x23, FR_DSAVE_BASE]
    lsl x15, x14, 3             // raw_save = (n_saved + n_saved_d) * 8
    add x15, x15, 15
    and x15, x15, ~15           // save_area
    add x16, x7, 15
    and x16, x16, ~15           // split_sub = align16(body_size)
    add x13, x15, x16           // frame_size = save_area + split_sub
    str x15, [x23, FR_SAVE_AREA]
    str x16, [x23, FR_SPLIT_SUB]
    str x13, [x23, FR_FRAME_SZ]
    // Validate split_sub as AArch64 add/sub imm
    cmp x16, 4095
    b.ls .lay_a64_sp_ok
    tst x16, 0xFFF
    b.ne .err_a64_sz
    lsr x17, x16, 12
    cmp x17, 4095
    b.hi .err_a64_sz
.lay_a64_sp_ok:
    mov x14, 0
    cmp x9, 2
    b.lt .lay_a64_sp_st
    cmp x15, 504
    b.hi .lay_a64_sp_st
    mov x14, 1
.lay_a64_sp_st:
    str x14, [x23, FR_A64_PRE]
    b .lay_consts

.lay_x64:
    ldr x7, [x23, FR_OUTARGS_SZ]
    ldr x8, [x23, FR_LOCALS_SZ]
    add x7, x7, x8              // body_size
    ldr x11, [x23, FR_NSAVED_D]
    cbz x11, .lay_x64_no_xmm
    add x12, x7, 15
    and x12, x12, ~15           // dsave_base = align16(body_size)
    str x12, [x23, FR_DSAVE_BASE]
    add x7, x12, x11, lsl 4     // total = dsave_base + n_saved_d * 16
.lay_x64_no_xmm:
    mov x8, 0                   // sub_b
    cbz x7, .lay_x64_al
    add x8, x7, 15
    and x8, x8, ~15
.lay_x64_al:
    ldr x9, [sp, 136]           // want_call_align
    cbz x9, .lay_x64_st
    ldr x10, [x23, FR_NSAVED]
    lsl x10, x10, 3
    add x10, x10, x8
    and x10, x10, 15
    cmp x10, 8
    b.eq .lay_x64_st
    add x8, x8, 8
.lay_x64_st:
    str x8, [x23, FR_FRAME_SZ]

.lay_consts:
    ldr x0, [x23, FR_ID]
    adr x1, .s_SIZE
    ldr x2, [x23, FR_FRAME_SZ]
    bl add_const
    ldr x0, [x23, FR_ID]
    adr x1, .s_LOCALS
    ldr x2, [x23, FR_LOCALS_SZ]
    bl add_const
    ldr x0, [x23, FR_ID]
    adr x1, .s_OUTARGS
    ldr x2, [x23, FR_OUTARGS_SZ]
    bl add_const

    mov x9, 1
    str x9, [x23, FR_ACTIVE]
    ldr x9, [x23, FR_ID]
    str x9, [x28, sapphire.ST_ACT_FRAME]

    mov x0, x23
    ldr x1, [sp, 88]            // mod
    ldr x2, [sp, 96]            // scope
    mov x3, x22                 // file
    ldr x4, [sp, 112]           // kw_line
    bl debug_info.record_frame
    mov x0, debug_info.EXP_FRAME
    mov x1, x22                 // file
    ldr x2, [sp, 112]           // kw_line
    mov x3, 0
    ldr x4, [x23, FR_ID]
    bl debug_info.push_exp

    ldr x0, [sp, 88]            // mod
    ldr x1, [sp, 96]            // scope
    ldr x2, [sp, 104]           // bits
    mov x3, x23                 // fr*
    mov x4, x22                 // file
    ldr x5, [sp, 112]           // kw_line
    bl emit_prologue
    mov x0, 1
    b .po_ret

.err_bits64:
    adr x2, .m_bits64
    b .err_emit
.err_hdr:
    adr x2, .m_hdr
    b .err_emit
.err_clause:
    adr x2, .m_clause
    b .err_emit
.err_save_reg:
    adr x2, .m_save_reg
    b .err_emit
.err_port_phys:
    adr x2, .m_port_phys
    b .err_emit
.err_port_role:
    adr x2, .m_port_role
    b .err_emit
.err_save_rng:
    adr x2, .m_save_rng
    b .err_emit
.err_save_dup:
    adr x2, .m_save_dup
    b .err_emit
.err_loc_lp:
    adr x2, .m_loc_lp
    b .err_emit
.err_loc_rp:
    adr x2, .m_loc_rp
    b .err_emit
.err_loc_syn:
    adr x2, .m_loc_syn
    b .err_emit
.err_loc_type:
    adr x2, .m_loc_type
    b .err_emit
.err_outargs:
    adr x2, .m_outargs
    b .err_emit
.err_align:
    adr x2, .m_align
    b .err_emit
.err_a64_sz:
    mov x0, x22
    ldr x1, [sp, 112]
    adr x2, .m_a64_sz
    bl sys.diag_err
    mov x0, 0
    b .po_ret
.err_emit:
    mov x0, x22
    ldr x1, [sp, 112]
    bl sys.diag_err
.fail_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
    mov x0, 0
.po_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 176
    ret

.kw_save:    byte "save", 0
.kw_locals:  byte "locals", 0
.kw_outargs: byte "outargs", 0
.kw_align:   byte "align", 0
.kw_abi:     byte "abi", 0
.s_SIZE:     byte "SIZE", 0
.s_LOCALS:   byte "LOCALS", 0
.s_OUTARGS:  byte "OUTARGS", 0
.m_bits64:   byte "'frame' requires 64-bit mode", 0
.m_hdr:      byte "unexpected token in 'frame' header", 0
.m_clause:   byte "unknown clause in 'frame' (expected save, locals, or align)", 0
.m_save_reg: byte "invalid register in 'frame save'", 0
.m_port_phys: byte "physical register not allowed in portable 'frame save'", 0
.m_port_role: byte "unavailable or unsupported ABI role in portable 'frame save'", 0
.m_save_rng: byte "invalid register range in 'frame save'", 0
.m_save_dup: byte "duplicate register in 'frame save'", 0
.m_loc_lp:   byte "expected '(' after 'locals' in 'frame'", 0
.m_loc_rp:   byte "expected ')' to close 'frame locals(...)'", 0
.m_loc_syn:  byte "malformed local declaration in 'frame locals(...)'", 0
.m_loc_type: byte "unknown type in 'frame locals(...)'", 0
.m_outargs:  byte "'frame outargs' requires a nonnegative integer size", 0
.m_align:    byte "'frame align' currently supports 'align 16'", 0
.m_a64_sz:   byte "AArch64 'frame' size exceeds single-instruction addressing range", 0

// ============================================================================
// Mechanical Instruction Expansions: addr, ldsym, movi
// ============================================================================

align 4
// buf_hex(x0=dst, x1=val) -> x0=new_dst (writes "0x" + lowercase hex)
buf_hex:
    stp x29, x30, [sp, -48]!
    mov w2, '0'
    strb w2, [x0], 1
    mov w2, 'x'
    strb w2, [x0], 1
    add x2, sp, 44
    mov x3, x2
.bh_lp:
    and x4, x1, 0xF
    cmp x4, 10
    b.lo .bh_dig
    add w4, w4, ('a' - 10)
    b .bh_st
.bh_dig:
    add w4, w4, '0'
.bh_st:
    strb w4, [x2, -1]!
    lsr x1, x1, 4
    cbnz x1, .bh_lp
.bh_cp:
    cmp x2, x3
    b.ge .bh_end
    ldrb w4, [x2], 1
    strb w4, [x0], 1
    b .bh_cp
.bh_end:
    strb wzr, [x0]
    ldp x29, x30, [sp], 48
    ret

align 4
// parse_mech_gp_reg(x0=name) -> x0=ok(1/0), x1=is64(1/0), x2=rnum
parse_mech_gp_reg:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    ldr x3, [x28, sapphire.ST_ARCH]
    cmp x3, sapphire.ARCH_AARCH64
    b.ne .pm_x86

    ldrb w4, [x19, 0]
    orr w5, w4, 32
    mov x20, 1                  // is64
    cmp w5, 'x'
    b.eq .pm_a64_num
    mov x20, 0
    cmp w5, 'w'
    b.ne .pm_no
.pm_a64_num:
    ldrb w4, [x19, 1]
    sub w6, w4, '0'
    cmp w6, 9
    b.hi .pm_no
    ldrb w4, [x19, 2]
    cbz w4, .pm_a64_ok
    sub w7, w4, '0'
    cmp w7, 9
    b.hi .pm_no
    ldrb w4, [x19, 3]
    cbnz w4, .pm_no
    mov w8, 10
    madd w6, w6, w8, w7
    cmp w6, 10
    b.lo .pm_no
    cmp w6, 30
    b.hi .pm_no
.pm_a64_ok:
    mov x0, 1
    mov x1, x20
    mov w2, w6
    b .pm_ret

.pm_x86:
    adr x20, mech_x64_r64_tbl
    mov x21, 0
.pm_x64_lp:
    cmp x21, 16
    b.ge .pm_x32_init
    ldr x1, [x20, x21, lsl 3]
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .pm_x64_hit
    add x21, x21, 1
    b .pm_x64_lp
.pm_x64_hit:
    mov x0, 1
    mov x1, 1
    mov x2, x21
    b .pm_ret
.pm_x32_init:
    adr x20, mech_x64_r32_tbl
    mov x21, 0
.pm_x32_lp:
    cmp x21, 16
    b.ge .pm_no
    ldr x1, [x20, x21, lsl 3]
    mov x0, x19
    bl sys.strcaseeq
    cbnz x0, .pm_x32_hit
    add x21, x21, 1
    b .pm_x32_lp
.pm_x32_hit:
    mov x0, 1
    mov x1, 0
    mov x2, x21
    b .pm_ret
.pm_no:
    mov x0, 0
    mov x1, 0
    mov x2, -1
.pm_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// format_tok_span(x0=toks, x1=start, x2=end, x3=buf, x4=cap) -> x0=ok(1/0)
format_tok_span:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // toks
    mov x20, x1                 // start
    mov x21, x2                 // end
    mov x22, x3                 // buf
    add x23, x3, x4
    sub x23, x23, 16            // safe limit
    mov x24, x3                 // cur
    strb wzr, [x24]
    mov x25, x20                // i = start
    mov x26, -1                 // prev_kind
.ft_lp:
    cmp x25, x21
    b.ge .ft_done
    cmp x24, x23
    b.hs .ft_fail
    mov x0, x19
    mov x1, x25
    bl lexer.tok_ptr
    mov x9, x0
    ldr x10, [x9, sapphire.TK_KIND]

    // Determine whether to prepend space
    mov x11, 0
    cmp x25, x20
    b.eq .ft_nosp
    cmp x10, sapphire.TOK_DOT
    b.eq .ft_nosp
    cmp x10, sapphire.TOK_RPAREN
    b.eq .ft_nosp
    cmp x26, sapphire.TOK_DOT
    b.eq .ft_nosp
    cmp x26, sapphire.TOK_LPAREN
    b.eq .ft_nosp
    mov w12, ' '
    strb w12, [x24], 1
.ft_nosp:
    mov x26, x10
    cmp x10, sapphire.TOK_IDENT
    b.eq .ft_txt
    cmp x10, sapphire.TOK_DOT_IDENT
    b.eq .ft_txt
    cmp x10, sapphire.TOK_INT
    b.eq .ft_int
    adr x1, mech_op_dot
    cmp x10, sapphire.TOK_DOT
    b.eq .ft_str
    adr x1, mech_op_dol
    cmp x10, sapphire.TOK_DOLLAR
    b.eq .ft_str
    adr x1, mech_op_lp
    cmp x10, sapphire.TOK_LPAREN
    b.eq .ft_str
    adr x1, mech_op_rp
    cmp x10, sapphire.TOK_RPAREN
    b.eq .ft_str
    adr x1, mech_op_plus
    cmp x10, sapphire.TOK_PLUS
    b.eq .ft_str
    adr x1, mech_op_minus
    cmp x10, sapphire.TOK_MINUS
    b.eq .ft_str
    adr x1, mech_op_star
    cmp x10, sapphire.TOK_STAR
    b.eq .ft_str
    adr x1, mech_op_tilde
    cmp x10, sapphire.TOK_TILDE
    b.eq .ft_str
    adr x1, mech_op_amp
    cmp x10, sapphire.TOK_AMP
    b.eq .ft_str
    adr x1, mech_op_caret
    cmp x10, sapphire.TOK_CARET
    b.eq .ft_str
    adr x1, mech_op_pipe
    cmp x10, sapphire.TOK_PIPE
    b.eq .ft_str
    adr x1, mech_op_shl
    cmp x10, sapphire.TOK_SHL
    b.eq .ft_str
    adr x1, mech_op_shr
    cmp x10, sapphire.TOK_SHR
    b.eq .ft_str
    b .ft_fail
.ft_txt:
    ldr x1, [x9, sapphire.TK_TEXT]
.ft_str:
    mov x0, x24
    bl buf_cstr
    mov x24, x0
    b .ft_nx
.ft_int:
    ldr x1, [x9, sapphire.TK_LO]
    mov x0, x24
    bl buf_u64
    mov x24, x0
.ft_nx:
    add x25, x25, 1
    b .ft_lp
.ft_done:
    strb wzr, [x24]
    cmp x24, x22
    cset x0, hi
    b .ft_ret
.ft_fail:
    mov x0, 0
.ft_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

align 4
// a64_fits_single_mov(x0=val, x1=is64) -> x0=1/0
a64_fits_single_mov:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x20, x1                 // is64
    mov x2, 0xFFFFFFFF
    mvn x4, xzr
    cmp x20, 0
    csel x3, x2, x4, eq         // mask
    and x19, x0, x3             // val
    mvn x5, x19
    and x5, x5, x3              // inv
    mov x6, 32
    mov x7, 64
    cmp x20, 0
    csel x6, x6, x7, eq         // bits = 32 or 64
    mov x7, 0                   // sh
.fsm_lp:
    cmp x7, x6
    b.ge .fsm_bm
    mov x8, 0xFFFF
    lsl x8, x8, x7
    bic x9, x19, x8
    cbz x9, .fsm_yes
    bic x9, x5, x8
    cbz x9, .fsm_yes
    add x7, x7, 16
    b .fsm_lp
.fsm_bm:
    mov x0, x19
    mov x1, x6
    bl a64_enc.encode_bitmask
    b .fsm_ret
.fsm_yes:
    mov x0, 1
.fsm_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
// try_eval_const_quiet(x0=expr, x1=mod, x2=scope) -> x0=lo, x1=hi, x2=ok(1/0)
try_eval_const_quiet:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    ldr x20, [x28, sapphire.ST_ERR_COUNT]
    str x1, [x28, sapphire.ST_CUR_MOD]
    str x2, [x28, sapphire.ST_CUR_SCOPE]
    mov x3, 1
    str x3, [x28, sapphire.ST_LAYOUT_ONLY]
    str x3, [x28, sapphire.ST_ALLOW_UNRES]
    str x3, [x28, sapphire.ST_DIAG_QUIET]
    ldr x3, [x28, sapphire.ST_PARSE_ORD]
    str x3, [x28, sapphire.ST_MAX_ORD]
    bl core.reset_const_caches
    mov x0, x19
    bl expr.eval
    str xzr, [x28, sapphire.ST_DIAG_QUIET]
    str xzr, [x28, sapphire.ST_LAYOUT_ONLY]
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    ldr x21, [x28, sapphire.ST_ERR_COUNT]
    cmp x21, x20
    b.ne .tcq_no
    cbz x3, .tcq_no
    tst x2, sapphire.EVF_UNRES | sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .tcq_no
    mov x2, 1
    b .tcq_ret
.tcq_no:
    str x20, [x28, sapphire.ST_ERR_COUNT]
    mov x0, 0
    mov x1, 0
    mov x2, 0
.tcq_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
// try_expand_mech_insn(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod, x5=scope, x6=bits) -> x0=handled(1/0)
try_expand_mech_insn:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    sub sp, sp, 1024            // [sp, 0..511]=expr_buf, [sp, 512..1023]=line_buf

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // mod
    mov x24, x5                 // scope
    mov x25, x6                 // bits

    ldr x7, [x21]
    cmp x7, x20
    b.ge .tm_no
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    mov x26, x0                 // kw tok
    ldr x8, [x26, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_IDENT
    b.ne .tm_no
    ldr x27, [x26, sapphire.TK_TEXT]

    // Match addr (1), ldsym (2), movi (3), call (4), tail (5), vcall (6)
    mov x0, x27
    adr x1, .kw_addr
    bl sys.strcaseeq
    cbnz x0, .tm_is_addr
    mov x0, x27
    adr x1, .kw_ldsym
    bl sys.strcaseeq
    cbnz x0, .tm_is_ldsym
    mov x0, x27
    adr x1, .kw_movi
    bl sys.strcaseeq
    cbnz x0, .tm_is_movi
    mov x0, x27
    adr x1, .kw_call
    bl sys.strcaseeq
    cbnz x0, .tm_is_call
    mov x0, x27
    adr x1, .kw_tail
    bl sys.strcaseeq
    cbnz x0, .tm_is_tail
    mov x0, x27
    adr x1, .kw_vcall
    bl sys.strcaseeq
    cbnz x0, .tm_is_vcall
    mov x0, x27
    adr x1, .kw_systrap
    bl sys.strcaseeq
    cbnz x0, .tm_do_systrap
    b .tm_no

.tm_is_addr:
    mov x27, 1
    b .tm_go
.tm_is_ldsym:
    mov x27, 2
    b .tm_go
.tm_is_movi:
    mov x27, 3
    b .tm_go
.tm_is_call:
    mov x27, 4
    b .tm_do_calltail
.tm_is_tail:
    mov x27, 5
    b .tm_do_calltail
.tm_is_vcall:
    mov x27, 6
    b .tm_do_vcall

.tm_go:
    // Save line in [sp, 1008]
    ldr x8, [x26, sapphire.TK_LINE]
    str x8, [sp, 1008]

    // Disambiguate GP `movi xN/wN, imm` from native AArch64 NEON `movi vN.T/dN, imm`
    cmp x27, 3
    b.ne .tm_chk_x86
    ldr x8, [x28, sapphire.ST_ARCH]
    cmp x8, sapphire.ARCH_AARCH64
    b.ne .tm_chk_x86
    ldr x7, [x21]
    add x7, x7, 1
    cmp x7, x20
    b.ge .tm_chk_x86
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_IDENT
    b.ne .tm_chk_x86
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_mech_gp_reg
    cbz x0, .tm_no

.tm_chk_x86:
    // x86 requires 64-bit mode
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_reg
    cmp x25, 64
    b.eq .tm_reg
    adr x2, .m_mech_64
    b .tm_err

.tm_reg:
    // Advance past keyword -> expect register ident
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    cmp x7, x20
    b.ge .tm_err_reg
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_IDENT
    b.ne .tm_err_reg
    ldr x0, [x0, sapphire.TK_TEXT]
    str x0, [sp, 984]           // reg_name
    bl parse_mech_gp_reg
    cbz x0, .tm_err_reg
    str x1, [sp, 992]           // is64
    str x2, [sp, 1000]          // rnum
    cmp x27, 1                  // addr requires 64-bit reg
    b.ne .tm_comma
    cbz x1, .tm_err_reg

.tm_comma:
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    cmp x7, x20
    b.ge .tm_err_syn
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_COMMA
    b.ne .tm_err_syn
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]

    // Optional '#' for movi
    cmp x27, 3
    b.ne .tm_span
    cmp x7, x20
    b.ge .tm_err_syn
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_HASH
    b.ne .tm_span
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]

.tm_span:
    ldr x8, [x21]               // expr_start
    mov x9, x8                  // expr_end
.tm_scan:
    cmp x9, x20
    b.ge .tm_scan_d
    mov x0, x19
    mov x1, x9
    stp x8, x9, [sp, -16]!
    bl lexer.tok_ptr
    ldp x8, x9, [sp], 16
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_NEWLINE
    b.eq .tm_scan_d
    cbz x10, .tm_scan_d
    add x9, x9, 1
    b .tm_scan
.tm_scan_d:
    cmp x9, x8
    b.eq .tm_err_syn
    str x9, [sp, 976]           // expr_end
    mov x0, x19
    mov x1, x8
    mov x2, x9
    mov x3, sp                  // expr_buf at [sp, 0]
    mov x4, 512
    bl format_tok_span
    cbz x0, .tm_err_syn

    cmp x27, 3
    b.eq .tm_do_movi

    // ---- addr (1) or ldsym (2) ----
    ldr x9, [sp, 976]
    str x9, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_a64_al

    // x86-64: lea/mov <reg>, [rip + <expr>]
    add x0, sp, 512
    adr x1, .s_lea_sp
    adr x2, .s_mov_sp
    cmp x27, 1
    csel x1, x1, x2, eq
    bl buf_cstr
    ldr x1, [sp, 984]
    bl buf_cstr
    adr x1, .s_rip_l
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rbr
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_a64_al:
    ldr x10, [x28, sapphire.ST_OUT_FMT]
    cmp x10, sapphire.FMT_ELF64_OBJ
    b.eq .tm_a64_obj

    // AArch64 RAW: adrp x<n>, <expr>
    add x0, sp, 512
    adr x1, .s_adrp_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str

    cmp x27, 1
    b.ne .tm_a64_ldraw
    // add x<n>, x<n>, (<expr>) & 0xFFF
    add x0, sp, 512
    adr x1, .s_add_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_and_fff
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_a64_ldraw:
    // ldr <w|x><n>, [x<n>, (<expr>) & 0xFFF]
    add x0, sp, 512
    ldr x9, [sp, 992]
    adr x1, .s_ldr_x
    adr x2, .s_ldr_w
    cmp x9, 0
    csel x1, x2, x1, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lbr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_and_fff_rb
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_a64_obj:
    // AArch64 ELF64_OBJ: adrp x<n>, <expr> (reloc R_AARCH64_ADR_PREL_PG_HI21)
    add x0, sp, 512
    adr x1, .s_adrp_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str

    cmp x27, 1
    b.ne .tm_a64_ldobj
    // add x<n>, x<n>, lo12(<expr>)
    add x0, sp, 512
    adr x1, .s_add_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lo12
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_a64_ldobj:
    // ldr <w|x><n>, [x<n>, lo12(<expr>)]
    add x0, sp, 512
    ldr x9, [sp, 992]
    adr x1, .s_ldr_x
    adr x2, .s_ldr_w
    cmp x9, 0
    csel x1, x2, x1, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lbr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lo12
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rp_rb
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

    // ---- movi <reg>, <expr> ----
.tm_do_movi:
    ldr x8, [x28, sapphire.ST_ARCH]
    cmp x8, sapphire.ARCH_X86
    b.ne .tm_movi_a64
    ldr x9, [sp, 976]
    str x9, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    add x0, sp, 512
    adr x1, .s_mov_sp
    bl buf_cstr
    ldr x1, [sp, 984]
    bl buf_cstr
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_movi_a64:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    mov x26, x0                 // Expr*
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    cbz x26, .tm_yes

    mov x0, x26
    mov x1, x23
    mov x2, x24
    bl try_eval_const_quiet
    cbz x2, .tm_movi_fwd

    // Constant value in x0; mask if 32-bit
    ldr x9, [sp, 992]           // is64
    mov x10, 0xFFFFFFFF
    mvn x11, xzr
    cmp x9, 0
    csel x10, x10, x11, eq
    and x26, x0, x10            // v

    mov x0, x26
    mov x1, x9
    bl a64_fits_single_mov
    cbz x0, .tm_movi_multi

    // Single-instruction mov <w|x><n>, 0x<hex>
    add x0, sp, 512
    ldr x9, [sp, 992]
    adr x1, .s_mov_x
    adr x2, .s_mov_w
    cmp x9, 0
    csel x1, x2, x1, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, x26
    bl buf_hex
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_movi_multi:
    // Count non-zero (x10) and non-0xFFFF (x11) chunks across nc = is64 ? 4 : 2
    ldr x9, [sp, 992]
    mov x12, 2
    mov x13, 4
    cmp x9, 0
    csel x12, x12, x13, eq      // nc
    mov x10, 0                  // nz
    mov x11, 0                  // nf
    mov x13, 0                  // i
.tm_cnt_lp:
    cmp x13, x12
    b.ge .tm_cnt_d
    lsl x14, x13, 4
    lsr x15, x26, x14
    and x15, x15, 0xFFFF
    cbz x15, .tm_cnt_f
    add x10, x10, 1
.tm_cnt_f:
    mov x17, 0xFFFF
    cmp x15, x17
    b.eq .tm_cnt_nx
    add x11, x11, 1
.tm_cnt_nx:
    add x13, x13, 1
    b .tm_cnt_lp
.tm_cnt_d:
    cmp x11, x10
    cset x14, lt                // use_movn
    str x14, [sp, 960]          // use_movn
    str x12, [sp, 968]          // nc
    mov x27, 1                  // first = 1
    mov x19, 0                  // i = 0 (safe to reuse x19 now!)
.tm_em_lp:
    ldr x12, [sp, 968]
    cmp x19, x12
    b.ge .tm_yes
    lsl x14, x19, 4
    lsr x15, x26, x14
    and x15, x15, 0xFFFF        // ch
    ldr x16, [sp, 960]          // use_movn
    cbnz x16, .tm_chk_nf
    cbz x15, .tm_em_nx
    b .tm_em_one
.tm_chk_nf:
    mov x17, 0xFFFF
    cmp x15, x17
    b.eq .tm_em_nx
.tm_em_one:
    str x15, [sp, 952]          // save ch
    add x0, sp, 512
    ldr x9, [sp, 992]           // is64
    cbz x27, .tm_em_k
    cbnz x16, .tm_em_n
    adr x1, .s_movz_x
    adr x2, .s_movz_w
    b .tm_em_pfx
.tm_em_n:
    adr x1, .s_movn_x
    adr x2, .s_movn_w
    ldr x15, [sp, 952]
    mvn x15, x15
    and x15, x15, 0xFFFF
    str x15, [sp, 952]
    b .tm_em_pfx
.tm_em_k:
    adr x1, .s_movk_x
    adr x2, .s_movk_w
.tm_em_pfx:
    cmp x9, 0
    csel x1, x2, x1, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    ldr x1, [sp, 952]
    bl buf_hex
    cbz x19, .tm_em_go
    adr x1, .s_cm_lsl
    bl buf_cstr
    lsl x1, x19, 4
    bl buf_u64
.tm_em_go:
    mov x27, 0                  // first = 0
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
.tm_em_nx:
    add x19, x19, 1
    b .tm_em_lp

.tm_movi_fwd:
    // Forward-label fallback: 2 insns (w) or 4 insns (x)
    ldr x9, [sp, 992]
    mov x12, 2
    mov x13, 4
    cmp x9, 0
    csel x12, x12, x13, eq
    str x12, [sp, 968]
    mov x19, 0                  // i = 0..nc-1
.tm_fwd_lp:
    ldr x12, [sp, 968]
    cmp x19, x12
    b.ge .tm_yes
    add x0, sp, 512
    ldr x9, [sp, 992]
    cbnz x19, .tm_fwd_k
    adr x1, .s_movz_x
    adr x2, .s_movz_w
    b .tm_fwd_pfx
.tm_fwd_k:
    adr x1, .s_movk_x
    adr x2, .s_movk_w
.tm_fwd_pfx:
    cmp x9, 0
    csel x1, x2, x1, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    cbnz x19, .tm_fwd_sh
    adr x1, .s_cm_lp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_and_ffff
    bl buf_cstr
    b .tm_fwd_em
.tm_fwd_sh:
    adr x1, .s_cm_lplp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_shr_sp
    bl buf_cstr
    lsl x1, x19, 4
    bl buf_u64
    adr x1, .s_and_ffff_lsl
    bl buf_cstr
    lsl x1, x19, 4
    bl buf_u64
.tm_fwd_em:
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    add x19, x19, 1
    b .tm_fwd_lp

.tm_do_calltail:
    // Save line in [sp, 1008]
    ldr x8, [x26, sapphire.TK_LINE]
    str x8, [sp, 1008]
    // Must be followed by '['
    ldr x7, [x21]
    add x7, x7, 1
    cmp x7, x20
    b.ge .tm_no
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_LBRACKET
    b.ne .tm_no
    // Scan from expr_start = pos+2 to matching ']'
    ldr x8, [x21]
    add x8, x8, 2               // expr_start
    mov x9, x8                  // rbr
.tm_ct_scan:
    cmp x9, x20
    b.ge .tm_ct_scand
    mov x0, x19
    mov x1, x9
    stp x8, x9, [sp, -16]!
    bl lexer.tok_ptr
    ldp x8, x9, [sp], 16
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_RBRACKET
    b.eq .tm_ct_scand
    cmp x10, sapphire.TOK_NEWLINE
    b.eq .tm_ct_scand
    cbz x10, .tm_ct_scand
    add x9, x9, 1
    b .tm_ct_scan
.tm_ct_scand:
    str x8, [sp, 968]           // expr_start
    str x9, [sp, 976]           // rbr
    // Check has_using = (rbr < ntoks && toks[rbr]==']' && rbr+1 < ntoks && toks[rbr+1]=="using")
    mov x11, 0                  // has_using
    cmp x9, x20
    b.ge .tm_ct_chkx
    mov x0, x19
    mov x1, x9
    bl lexer.tok_ptr
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_RBRACKET
    b.ne .tm_ct_chkx
    add x1, x9, 1
    cmp x1, x20
    b.ge .tm_ct_chkx
    mov x0, x19
    bl lexer.tok_ptr
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_IDENT
    b.ne .tm_ct_chkx
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_using
    bl sys.strcaseeq
    mov x11, x0
.tm_ct_chkx:
    str x11, [sp, 960]          // has_using
    // On x86, `call [...]` without `using` must fall through to raw x86 `call [rax]`
    cmp x27, 4
    b.ne .tm_ct_m64
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_ct_m64
    cbz x11, .tm_no
.tm_ct_m64:
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_ct_vbr
    cmp x25, 64
    b.eq .tm_ct_vbr
    adr x2, .m_mech_64
    b .tm_err
.tm_ct_vbr:
    ldr x8, [sp, 968]           // expr_start
    ldr x9, [sp, 976]           // rbr
    cmp x9, x20
    b.ge .tm_err_syn
    cmp x9, x8
    b.eq .tm_err_syn
    mov x0, x19
    mov x1, x9
    bl lexer.tok_ptr
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_RBRACKET
    b.ne .tm_err_syn
    // Format expr_start..rbr into [sp, 0]
    mov x0, x19
    ldr x1, [sp, 968]
    ldr x2, [sp, 976]
    mov x3, sp
    mov x4, 512
    bl format_tok_span
    cbz x0, .tm_err_syn
    // Keep the original expression for contract-aware mechanical call analysis.
    ldr x8, [sp, 968]
    str x8, [sp, 944]
    mov x0, x19
    mov x1, x20
    add x2, sp, 944
    mov x3, x22
    bl expr.parse
    str x0, [sp, 952]
    ldr x8, [sp, 944]
    ldr x9, [sp, 976]
    cmp x8, x9
    b.ne .tm_err_syn
    // Advance pos to rbr + 1
    ldr x9, [sp, 976]
    add x9, x9, 1
    str x9, [x21]
    ldr x11, [sp, 960]          // has_using
    cbnz x11, .tm_ct_parse_u
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_err_reg        // AArch64 requires `using xN`
    b .tm_ct_eol
.tm_ct_parse_u:
    add x9, x9, 1               // consume 'using'
    str x9, [x21]
    cmp x9, x20
    b.ge .tm_err_reg
    mov x0, x19
    mov x1, x9
    bl lexer.tok_ptr
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_IDENT
    b.ne .tm_err_reg
    ldr x0, [x0, sapphire.TK_TEXT]
    bl parse_mech_gp_reg
    cbz x0, .tm_err_reg
    cbz x1, .tm_err_reg         // must be 64-bit reg
    str x2, [sp, 1000]          // rnum
    ldr x9, [x21]
    add x9, x9, 1
    str x9, [x21]
.tm_ct_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_ct_a64
    // x86-64: call/jmp qword [rel <expr>]
    add x0, sp, 512
    adr x1, .s_call_qrel
    adr x2, .s_jmp_qrel
    cmp x27, 4
    csel x1, x1, x2, eq
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rbr
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    mov x9, x0
    mov x0, 16
    bl sys.alloc
    mov x1, 2
    cmp x27, 4
    mov x2, 1
    csel x1, x2, x1, eq
    str x1, [x0]
    ldr x2, [sp, 952]
    str x2, [x0, 8]
    str x0, [x9, sapphire.SN_MECH_CALL]
    b .tm_yes
.tm_ct_a64:
    // AArch64: adrp x<r>, <expr>
    add x0, sp, 512
    adr x1, .s_adrp_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    // ldr x<r>, [x<r>, (<expr>) & 0xFFF]  OR  lo12(<expr>)
    add x0, sp, 512
    adr x1, .s_ldr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lbr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    ldr x10, [x28, sapphire.ST_OUT_FMT]
    cmp x10, sapphire.FMT_ELF64_OBJ
    b.eq .tm_ct_lo12
    adr x1, .s_cm_lp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_and_fff_rb
    bl buf_cstr
    b .tm_ct_emldr
.tm_ct_lo12:
    adr x1, .s_cm_lo12
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rp_rb
    bl buf_cstr
.tm_ct_emldr:
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    // blr x<r> or br x<r>
    add x0, sp, 512
    adr x1, .s_blr_x
    adr x2, .s_br_x
    cmp x27, 4
    csel x1, x1, x2, eq
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    mov x9, x0
    mov x0, 16
    bl sys.alloc
    mov x1, 2
    cmp x27, 4
    mov x2, 1
    csel x1, x2, x1, eq
    str x1, [x0]
    ldr x2, [sp, 952]
    str x2, [x0, 8]
    str x0, [x9, sapphire.SN_MECH_CALL]
    b .tm_yes

.tm_do_vcall:
    ldr x8, [x26, sapphire.TK_LINE]
    str x8, [sp, 1008]
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_vc_obj
    cmp x25, 64
    b.eq .tm_vc_obj
    adr x2, .m_mech_64
    b .tm_err
.tm_vc_obj:
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    cmp x7, x20
    b.ge .tm_err_reg
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_IDENT
    b.ne .tm_err_reg
    ldr x0, [x0, sapphire.TK_TEXT]
    str x0, [sp, 984]           // obj_name
    bl parse_mech_gp_reg
    cbz x0, .tm_err_reg
    cbz x1, .tm_err_reg
    str x2, [sp, 992]           // obj_num
    // Expect ','
    ldr x7, [x21]
    add x7, x7, 1
    str x7, [x21]
    cmp x7, x20
    b.ge .tm_err_syn
    mov x0, x19
    mov x1, x7
    bl lexer.tok_ptr
    ldr x8, [x0, sapphire.TK_KIND]
    cmp x8, sapphire.TOK_COMMA
    b.ne .tm_err_syn
    ldr x8, [x21]
    add x8, x8, 1               // expr_start
    str x8, [x21]
    str x8, [sp, 968]
    mov x9, x8                  // using_pos
.tm_vc_scan:
    cmp x9, x20
    b.ge .tm_err_syn
    mov x0, x19
    mov x1, x9
    stp x8, x9, [sp, -16]!
    bl lexer.tok_ptr
    ldp x8, x9, [sp], 16
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_NEWLINE
    b.eq .tm_err_syn
    cbz x10, .tm_err_syn
    cmp x10, sapphire.TOK_IDENT
    b.ne .tm_vc_nx
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_using
    stp x8, x9, [sp, -16]!
    bl sys.strcaseeq
    ldp x8, x9, [sp], 16
    cbnz x0, .tm_vc_found
.tm_vc_nx:
    add x9, x9, 1
    b .tm_vc_scan
.tm_vc_found:
    cmp x9, x8
    b.eq .tm_err_syn
    str x9, [sp, 976]           // using_pos
    mov x0, x19
    mov x1, x8
    mov x2, x9
    mov x3, sp
    mov x4, 512
    bl format_tok_span
    cbz x0, .tm_err_syn
    // Parse scratch reg after 'using'
    ldr x9, [sp, 976]
    add x9, x9, 1
    str x9, [x21]
    cmp x9, x20
    b.ge .tm_err_reg
    mov x0, x19
    mov x1, x9
    bl lexer.tok_ptr
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_IDENT
    b.ne .tm_err_reg
    ldr x0, [x0, sapphire.TK_TEXT]
    str x0, [sp, 960]           // scr_name
    bl parse_mech_gp_reg
    cbz x0, .tm_err_reg
    cbz x1, .tm_err_reg
    str x2, [sp, 1000]          // scr_num
    ldr x9, [x21]
    add x9, x9, 1
    str x9, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_vc_a64
    // x86-64: mov <scr>, qword [<obj>]  ;  call qword [<scr> + (<expr>)]
    add x0, sp, 512
    adr x1, .s_mov_sp
    bl buf_cstr
    ldr x1, [sp, 960]
    bl buf_cstr
    adr x1, .s_cm_qlbr
    bl buf_cstr
    ldr x1, [sp, 984]
    bl buf_cstr
    adr x1, .s_rbr
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    add x0, sp, 512
    adr x1, .s_call_qlbr
    bl buf_cstr
    ldr x1, [sp, 960]
    bl buf_cstr
    adr x1, .s_plus_lp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rp_rb
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes
.tm_vc_a64:
    // AArch64: ldr x<snum>, [x<onum>]
    add x0, sp, 512
    adr x1, .s_ldr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lbr_x
    bl buf_cstr
    ldr x1, [sp, 992]
    bl buf_u64
    adr x1, .s_rbr
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    // ldr x<snum>, [x<snum>, <expr>]
    add x0, sp, 512
    adr x1, .s_ldr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_lbr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    adr x1, .s_cm_sp
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    adr x1, .s_rbr
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    // blr x<snum>
    add x0, sp, 512
    adr x1, .s_blr_x
    bl buf_cstr
    ldr x1, [sp, 1000]
    bl buf_u64
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_do_systrap:
    // sys_trap <syscall_num_expr> -> AArch64: mov x8, <expr> ; svc 0 | x86-64: mov eax, <expr> ; syscall
    ldr x8, [x26, sapphire.TK_LINE]
    str x8, [sp, 1008]
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_st_scan_init
    cmp x25, 64
    b.eq .tm_st_scan_init
    adr x2, .m_mech_64
    b .tm_err
.tm_st_scan_init:
    ldr x8, [x21]
    add x8, x8, 1               // expr_start
    mov x9, x8                  // expr_end
.tm_st_scan:
    cmp x9, x20
    b.ge .tm_st_scand
    mov x0, x19
    mov x1, x9
    stp x8, x9, [sp, -16]!
    bl lexer.tok_ptr
    ldp x8, x9, [sp], 16
    ldr x10, [x0, sapphire.TK_KIND]
    cmp x10, sapphire.TOK_NEWLINE
    b.eq .tm_st_scand
    cbz x10, .tm_st_scand
    add x9, x9, 1
    b .tm_st_scan
.tm_st_scand:
    cmp x9, x8
    b.eq .tm_err_syn
    stp x8, x9, [sp, -16]!
    mov x0, x19
    mov x1, x8
    mov x2, x9
    mov x3, sp
    add x3, x3, 16              // expr_buf at original sp
    mov x4, 512
    bl format_tok_span
    ldp x8, x9, [sp], 16
    cbz x0, .tm_err_syn
    str x9, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol
    ldr x8, [x28, sapphire.ST_ARCH]
    cbnz x8, .tm_st_a64
    // x86-64: mov eax, <expr> ; syscall
    add x0, sp, 512
    adr x1, .s_mov_eax
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    adr x0, .s_syscall
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes
.tm_st_a64:
    // AArch64: mov x8, <expr> ; svc 0
    add x0, sp, 512
    adr x1, .s_mov_x8
    bl buf_cstr
    mov x1, sp
    bl buf_cstr
    add x0, sp, 512
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    adr x0, .s_svc0
    mov x1, x23
    mov x2, x24
    mov x3, x25
    mov x4, x22
    ldr x5, [sp, 1008]
    bl emit_synth_str
    b .tm_yes

.tm_err_reg:
    adr x2, .m_mech_reg
    b .tm_err
.tm_err_syn:
    adr x2, .m_mech_syn
.tm_err:
    mov x0, x22
    ldr x1, [sp, 1008]
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl core.skip_eol
.tm_yes:
    mov x0, 1
    b .tm_ret
.tm_no:
    mov x0, 0
.tm_ret:
    add sp, sp, 1024
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

.kw_addr:       byte "addr", 0
.kw_ldsym:      byte "ldsym", 0
.kw_movi:       byte "movi", 0
.kw_call:       byte "call", 0
.kw_tail:       byte "tail", 0
.kw_vcall:      byte "vcall", 0
.kw_systrap:    byte "sys_trap", 0
.kw_using:      byte "using", 0
.s_mov_eax:     byte "mov eax, ", 0
.s_syscall:     byte "syscall", 0
.s_mov_x8:      byte "mov x8, ", 0
.s_svc0:        byte "svc 0", 0
.s_call_qrel:   byte "call qword [rel ", 0
.s_jmp_qrel:    byte "jmp qword [rel ", 0
.s_call_qlbr:   byte "call qword [", 0
.s_cm_qlbr:     byte ", qword [", 0
.s_plus_lp:     byte " + (", 0
.s_blr_x:       byte "blr x", 0
.s_br_x:        byte "br x", 0
.s_lea_sp:      byte "lea ", 0
.s_mov_sp:      byte "mov ", 0
.s_rip_l:       byte ", [rel ", 0
.s_rbr:         byte "]", 0
.s_adrp_x:      byte "adrp x", 0
.s_add_x:       byte "add x", 0
.s_ldr_x:       byte "ldr x", 0
.s_ldr_w:       byte "ldr w", 0
.s_mov_x:       byte "mov x", 0
.s_mov_w:       byte "mov w", 0
.s_movz_x:      byte "movz x", 0
.s_movz_w:      byte "movz w", 0
.s_movn_x:      byte "movn x", 0
.s_movn_w:      byte "movn w", 0
.s_movk_x:      byte "movk x", 0
.s_movk_w:      byte "movk w", 0
.s_cm_sp:       byte ", ", 0
.s_cm_x:        byte ", x", 0
.s_cm_lp:       byte ", (", 0
.s_cm_lplp:     byte ", ((", 0
.s_cm_lbr_x:    byte ", [x", 0
.s_cm_page:     byte ", page(", 0
.s_cm_lo12:     byte ", lo12(", 0
.s_cm_lsl:      byte ", lsl ", 0
.s_rp:          byte ")", 0
.s_rp_rb:       byte ")]", 0
.s_and_fff:     byte ") & 0xFFF", 0
.s_and_fff_rb:  byte ") & 0xFFF]", 0
.s_and_ffff:    byte ") & 0xFFFF", 0
.s_shr_sp:      byte ") >> ", 0
.s_and_ffff_lsl: byte ") & 0xFFFF, lsl ", 0
.m_mech_64:     byte "addr/ldsym/movi requires 64-bit mode on x86", 0
.m_mech_reg:    byte "invalid destination register in addr/ldsym/movi", 0
.m_mech_syn:    byte "malformed addr/ldsym/movi statement", 0

mech_op_dot:    byte ".", 0
mech_op_dol:    byte "$", 0
mech_op_lp:     byte "(", 0
mech_op_rp:     byte ")", 0
mech_op_plus:   byte "+", 0
mech_op_minus:  byte "-", 0
mech_op_star:   byte "*", 0
mech_op_tilde:  byte "~", 0
mech_op_amp:    byte "&", 0
mech_op_caret:  byte "^", 0
mech_op_pipe:   byte "|", 0
mech_op_shl:    byte "<<", 0
mech_op_shr:    byte ">>", 0

mech_xr_rax: byte "rax",0
mech_xr_rcx: byte "rcx",0
mech_xr_rdx: byte "rdx",0
mech_xr_rbx: byte "rbx",0
mech_xr_rsp: byte "rsp",0
mech_xr_rbp: byte "rbp",0
mech_xr_rsi: byte "rsi",0
mech_xr_rdi: byte "rdi",0
mech_xr_r8:  byte "r8",0
mech_xr_r9:  byte "r9",0
mech_xr_r10: byte "r10",0
mech_xr_r11: byte "r11",0
mech_xr_r12: byte "r12",0
mech_xr_r13: byte "r13",0
mech_xr_r14: byte "r14",0
mech_xr_r15: byte "r15",0
mech_xr_eax: byte "eax",0
mech_xr_ecx: byte "ecx",0
mech_xr_edx: byte "edx",0
mech_xr_ebx: byte "ebx",0
mech_xr_esp: byte "esp",0
mech_xr_ebp: byte "ebp",0
mech_xr_rsi_e: byte "esi",0
mech_xr_rdi_e: byte "edi",0
mech_xr_r8d: byte "r8d",0
mech_xr_r9d: byte "r9d",0
mech_xr_r10d: byte "r10d",0
mech_xr_r11d: byte "r11d",0
mech_xr_r12d: byte "r12d",0
mech_xr_r13d: byte "r13d",0
mech_xr_r14d: byte "r14d",0
mech_xr_r15d: byte "r15d",0
align 8
mech_x64_r64_tbl:
    qword mech_xr_rax,mech_xr_rcx,mech_xr_rdx,mech_xr_rbx,mech_xr_rsp,mech_xr_rbp,mech_xr_rsi,mech_xr_rdi
    qword mech_xr_r8,mech_xr_r9,mech_xr_r10,mech_xr_r11,mech_xr_r12,mech_xr_r13,mech_xr_r14,mech_xr_r15
mech_x64_r32_tbl:
    qword mech_xr_eax,mech_xr_ecx,mech_xr_edx,mech_xr_ebx,mech_xr_esp,mech_xr_ebp,mech_xr_rsi_e,mech_xr_rdi_e
    qword mech_xr_r8d,mech_xr_r9d,mech_xr_r10d,mech_xr_r11d,mech_xr_r12d,mech_xr_r13d,mech_xr_r14d,mech_xr_r15d
