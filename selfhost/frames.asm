// Structured Stack Frame Blocks (`frame save ... locals(...) align 16 ... end`)
// Deterministic prologue/epilogue expansion matching C17 src/asm_core.c byte-for-byte.

FRAME_CONST_MAX = 4096

struct ActiveFrame
    active:      u64
    frame_id:    u64
    cond_depth:  u64
    open_line:   u64
    n_saved:     u64
    n_saved_d:   u64
    locals_size: u64
    save_base:   u64
    dsave_base:  u64
    frame_size:  u64
    a64_preidx:  u64
    save_regs:   u8[32]
    save_dregs:  u8[32]
end
assert ActiveFrame.SIZE == 152

FR_ACTIVE     = ActiveFrame.active
FR_ID         = ActiveFrame.frame_id
FR_CDEPTH     = ActiveFrame.cond_depth
FR_LINE       = ActiveFrame.open_line
FR_NSAVED     = ActiveFrame.n_saved
FR_NSAVED_D   = ActiveFrame.n_saved_d
FR_LOCALS_SZ  = ActiveFrame.locals_size
FR_SAVE_BASE  = ActiveFrame.save_base
FR_DSAVE_BASE = ActiveFrame.dsave_base
FR_FRAME_SZ   = ActiveFrame.frame_size
FR_A64_PRE    = ActiveFrame.a64_preidx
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

    ldr x4, [x28, kyogre.ST_FRAME_CONSTS]
    cbnz x4, .ac_have
    mov x0, FRAME_CONST_MAX * FC_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_FRAME_CONSTS]
    mov x4, x0
.ac_have:
    ldr x5, [x28, kyogre.ST_FRAME_CONST_LEN]
    cmp x5, FRAME_CONST_MAX
    b.ge .ac_done
    mov x6, FC_SIZE
    madd x7, x5, x6, x4
    str x19, [x7, FC_FID]
    str x20, [x7, FC_NAME]
    str x21, [x7, FC_VAL]
    add x5, x5, 1
    str x5, [x28, kyogre.ST_FRAME_CONST_LEN]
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
    ldr x21, [x28, kyogre.ST_FRAME_CONSTS]
    ldr x22, [x28, kyogre.ST_FRAME_CONST_LEN]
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

    ldr x6, [x28, kyogre.ST_ARCH]
    cmp x6, kyogre.ARCH_AARCH64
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
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_AARCH64
    b.eq .psr_a64
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP64
    b.ne .psr_bad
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

    ldr x6, [x28, kyogre.ST_ARCH]
    cmp x6, kyogre.ARCH_AARCH64
    b.ne .pr_x64

    // AArch64 prologue
    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .pr_ret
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
    cbz x22, .pr_ret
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
    b.eq .pr_ret
    sub x23, x22, 1
    adr x0, s_str
    mov x1, 'd'
    add x8, x19, FR_SAVED_D
    ldrb w2, [x8, x23]
    add x3, x24, x23, lsl 3
    mov x4, x20
    bl emit_a64_single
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

    ldr x6, [x28, kyogre.ST_ARCH]
    cmp x6, kyogre.ARCH_AARCH64
    b.ne .ep_x64

    ldr x21, [x19, FR_FRAME_SZ]
    cbz x21, .ep_ret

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

// ---- Parse `frame [save ...] [locals(...)] [align 16]` ----
// parse_open(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
//   Caller passes cond_depth at [sp+0] and out_fr* at [sp+8] (before call, so at [sp+176] and [sp+184] after prologue)
//   Returns x0=ok(1/0)
parse_open:
    stp x29, x30, [sp, -176]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Local slots:
    // [sp, 88]=mod, [sp, 96]=scope, [sp, 104]=bits, [sp, 112]=kw_line
    // [sp, 120]=seen_save, [sp, 128]=seen_save_d, [sp, 136]=want_call_align
    // [sp, 144]=fr* (ActiveFrame*), [sp, 152]=cond_depth, [sp, 160]=tmp_lname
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
    ldr x10, [x28, kyogre.ST_ARCH]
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

    ldr x10, [x28, kyogre.ST_NEXT_FRAME]
    add x10, x10, 1
    str x10, [x28, kyogre.ST_NEXT_FRAME]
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
    ldr x9, [x24, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_NEWLINE
    b.eq .po_hdr_done
    cbz x9, .po_hdr_done
    cmp x9, kyogre.TOK_COMMA
    b.ne .po_chk_ident
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    b .po_clause_lp

.po_chk_ident:
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_hdr
    ldr x25, [x24, kyogre.TK_TEXT] // clause text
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
    ldr x9, [x24, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_save_reg
    ldr x25, [x24, kyogre.TK_TEXT]

    // Stop if next clause keyword ('locals' or 'align')
    mov x0, x25
    adr x1, .kw_locals
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp
    mov x0, x25
    adr x1, .kw_align
    bl sys.strcaseeq
    cbnz x0, .po_clause_lp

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
    ldr x11, [x0, kyogre.TK_KIND]
    ldp x9, x8, [sp], 16
    cmp x11, kyogre.TOK_DOT
    b.ne .sv_add_range
    stp x9, x8, [sp, -16]!
    mov x0, x19
    add x1, x8, 1
    bl lexer.tok_ptr
    mov x12, x0
    ldp x9, x8, [sp], 16
    ldr x11, [x12, kyogre.TK_KIND]
    cmp x11, kyogre.TOK_DOT_IDENT
    b.ne .sv_add_range
    // Parse reg2 = text + 1
    ldr x0, [x12, kyogre.TK_TEXT]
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
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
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
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .sv_lp
    ldr x25, [x0, kyogre.TK_TEXT]
    mov x0, x25
    adr x1, .kw_locals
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
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_LPAREN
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
    ldr x9, [x24, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_RPAREN
    b.eq .loc_done
    cmp x9, kyogre.TOK_NEWLINE
    b.eq .err_loc_rp
    cbz x9, .err_loc_rp
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_loc_syn
    ldr x10, [x24, kyogre.TK_TEXT]
    str x10, [sp, 160]          // lname
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_loc_syn
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COLON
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
    ldr x9, [x24, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_loc_syn
    ldr x25, [x24, kyogre.TK_TEXT] // type name
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]

    // Primitive types
    mov x0, x25
    adr x1, .t_u8
    bl sys.streq
    cbnz x0, .lt_1
    mov x0, x25
    adr x1, .t_i8
    bl sys.streq
    cbnz x0, .lt_1
    mov x0, x25
    adr x1, .t_u16
    bl sys.streq
    cbnz x0, .lt_2
    mov x0, x25
    adr x1, .t_i16
    bl sys.streq
    cbnz x0, .lt_2
    mov x0, x25
    adr x1, .t_u32
    bl sys.streq
    cbnz x0, .lt_4
    mov x0, x25
    adr x1, .t_i32
    bl sys.streq
    cbnz x0, .lt_4
    mov x0, x25
    adr x1, .t_f32
    bl sys.streq
    cbnz x0, .lt_4
    mov x0, x25
    adr x1, .t_u64
    bl sys.streq
    cbnz x0, .lt_8
    mov x0, x25
    adr x1, .t_i64
    bl sys.streq
    cbnz x0, .lt_8
    mov x0, x25
    adr x1, .t_f64
    bl sys.streq
    cbnz x0, .lt_8

    // Struct type: TypeName or mod.TypeName -> lookup <TypeName>.SIZE
    ldr x26, [sp, 88]           // tmod = mod
    ldr x8, [x21]
    add x9, x8, 1
    cmp x9, x20
    b.ge .lt_struct_lu
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_DOT
    b.ne .lt_struct_lu
    mov x0, x19
    ldr x1, [x21]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .lt_struct_lu
    ldr x27, [x0, kyogre.TK_TEXT] // nested type name
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    mov x0, x25
    bl core.find_mod_by_name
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
    ldr x4, [x0, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_CONST
    b.ne .err_loc_type
    ldr x0, [x0, kyogre.SM_ADDR]
    mov x1, x26
    mov x2, -1
    bl core.eval_layout_int
    cbz x2, .fail_skip
    cbnz x1, .err_loc_type
    mov x26, x0                 // elem_sz
    b .lt_chk_arr

.lt_1: mov x26, 1
    b .lt_chk_arr
.lt_2: mov x26, 2
    b .lt_chk_arr
.lt_4: mov x26, 4
    b .lt_chk_arr
.lt_8: mov x26, 8

.lt_chk_arr:
    mov x27, 1                  // count = 1
    ldr x8, [x21]
    cmp x8, x20
    b.ge .lt_add
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_LBRACKET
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
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_RBRACKET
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
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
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
    b .po_clause_lp

// ---- Compute Layout & Emit Prologue ----
.po_hdr_done:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl core.expect_eol

    ldr x6, [x28, kyogre.ST_ARCH]
    cmp x6, kyogre.ARCH_AARCH64
    b.ne .lay_x64

    // AArch64 layout
    ldr x7, [x23, FR_LOCALS_SZ]
    add x8, x7, 7
    and x8, x8, ~7              // save_base
    str x8, [x23, FR_SAVE_BASE]
    ldr x9, [x23, FR_NSAVED]
    add x10, x8, x9, lsl 3      // dsave_base
    str x10, [x23, FR_DSAVE_BASE]
    ldr x11, [x23, FR_NSAVED_D]
    add x12, x10, x11, lsl 3    // raw_sz
    add x13, x12, 15
    and x13, x13, ~15           // frame_size
    str x13, [x23, FR_FRAME_SZ]

    cmp x13, 4096
    b.hi .err_a64_sz
    add x14, x9, x11
    cbz x14, .lay_a64_pre
    cmp x12, 504
    b.hi .err_a64_sz
.lay_a64_pre:
    mov x14, 0
    cbnz x7, .lay_a64_pre_st
    cmp x9, 2
    b.lt .lay_a64_pre_st
    cmp x13, 512
    b.hi .lay_a64_pre_st
    mov x14, 1
.lay_a64_pre_st:
    str x14, [x23, FR_A64_PRE]
    b .lay_consts

.lay_x64:
    ldr x7, [x23, FR_LOCALS_SZ]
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

    mov x9, 1
    str x9, [x23, FR_ACTIVE]
    ldr x9, [x23, FR_ID]
    str x9, [x28, kyogre.ST_ACT_FRAME]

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

.kw_save:   byte "save", 0
.kw_locals: byte "locals", 0
.kw_align:  byte "align", 0
.s_SIZE:    byte "SIZE", 0
.s_LOCALS:  byte "LOCALS", 0
.t_u8:      byte "u8", 0
.t_i8:      byte "i8", 0
.t_u16:     byte "u16", 0
.t_i16:     byte "i16", 0
.t_u32:     byte "u32", 0
.t_i32:     byte "i32", 0
.t_f32:     byte "f32", 0
.t_u64:     byte "u64", 0
.t_i64:     byte "i64", 0
.t_f64:     byte "f64", 0
.m_bits64:   byte "'frame' requires 64-bit mode", 0
.m_hdr:      byte "unexpected token in 'frame' header", 0
.m_clause:   byte "unknown clause in 'frame' (expected save, locals, or align)", 0
.m_save_reg: byte "invalid register in 'frame save'", 0
.m_save_rng: byte "invalid register range in 'frame save'", 0
.m_save_dup: byte "duplicate register in 'frame save'", 0
.m_loc_lp:   byte "expected '(' after 'locals' in 'frame'", 0
.m_loc_rp:   byte "expected ')' to close 'frame locals(...)'", 0
.m_loc_syn:  byte "malformed local declaration in 'frame locals(...)'", 0
.m_loc_type: byte "unknown type in 'frame locals(...)'", 0
.m_align:    byte "'frame align' currently supports 'align 16'", 0
.m_a64_sz:   byte "AArch64 'frame' size exceeds single-instruction addressing range", 0
