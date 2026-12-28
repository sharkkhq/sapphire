// Sapphire Assembler Core — Layout, Branch Relaxation, Emission, --map, --list & --expand

align 4
// ---- Multi-pass Layout, Branch Relaxation, and Final Emission ----
// assemble_file(x0=root_path) -> x0=ok(1/0)
assemble_file:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                 // root_path

    // Allocate core tables
    mov x0, core.MOD_MAX * sapphire.MOD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_MODS]
    movi x0, core.SYM_MAX * sapphire.SM_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SYMS]
    movi x0, core.STMT_MAX * sapphire.SN_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_STMTS]
    movi x0, core.REG_MAX * sapphire.RG_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_REGIONS]
    mov x0, shdr.SHADER_INIT * shdr.SD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SHADERS]
    str xzr, [x28, sapphire.ST_SHADER_LEN]
    mov x0, shdr.SHADER_INIT
    str x0, [x28, sapphire.ST_SHADER_CAP]
    movz x0, (4096 * sapphire.ED_SIZE) & 0xffff
    movk x0, (4096 * sapphire.ED_SIZE) >> 16, lsl 16
    bl sys.alloc
    str x0, [x28, sapphire.ST_EXPORTS]
    mov x0, core.SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, sapphire.ST_SYM_HT]
    mov x0, core.SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, sapphire.ST_LOC_HT]
    mov x0, -1
    str x0, [x28, sapphire.ST_ACT_REG]
    str x0, [x28, sapphire.ST_EMIT_REG]
    str x0, [x28, sapphire.ST_EV_RSYM]
    str x0, [x28, sapphire.ST_EV_RREG]

    // Parse root file (default bits = 64)
    mov x0, x19
    mov x1, x19
    mov x2, 0
    mov x3, 64
    mov x4, 1
    bl core.parse_include
    cbz x0, .fail
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .fail
    bl ext.validate_port_checks
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .fail

    ldr x0, [x28, sapphire.ST_OUT_FMT]
    cmp x0, sapphire.FMT_ELF64_OBJ
    b.ne .raw_layout
    bl layout_and_emit_obj
    b .ret
.raw_layout:
    ldr x0, [x28, sapphire.ST_GC_ENABLED]
    cbz x0, .raw_no_gc
    bl core_gc.run_gc
.raw_no_gc:

    // ---- Layout & Relaxation Passes ----
    mov x19, 0                  // pass = 0
.pass_loop:
    cmp x19, 64
    b.ge .err_conv
    bl core.reset_const_caches
    cmp x19, 0
    cset x0, eq
    str x0, [x28, sapphire.ST_ALLOW_UNRES]

    mov x20, 0                  // cur_off
    mov x21, 0                  // any_changed
    mov x22, 0                  // i = 0
    ldr x23, [x28, sapphire.ST_STMT_LEN]
.lay_stmt:
    cmp x22, x23
    b.ge .lay_after
    mov x0, x22
    bl core.stmt_ptr
    mov x24, x0                 // Stmt*
    ldr x1, [x24, sapphire.SN_SRC_REG]
    str x1, [x28, sapphire.ST_EVAL_REGION]
    ldr x2, [x24, sapphire.SN_KIND]
    cbnz x2, .lay_pre_off
    add x3, x22, 1
    cmp x3, x23
    b.ge .lay_pre_off
    mov x0, x3
    bl core.stmt_ptr
    ldr x4, [x0, sapphire.SN_KIND]
    cmp x4, sapphire.STMT_RESERVE
    b.ne .lay_pre_off
    ldr x4, [x0, sapphire.SN_ARG2]
    ldr x5, [x28, sapphire.ST_ORG]
    add x5, x5, x20
    sub x6, x4, 1
    and x6, x5, x6
    cbz x6, .lay_pre_off
    sub x6, x4, x6
    add x20, x20, x6
.lay_pre_off:
    ldr x1, [x24, sapphire.SN_OFFSET]
    cmp x1, x20
    b.eq .off_same
    str x20, [x24, sapphire.SN_OFFSET]
    mov x21, 1
.off_same:
    ldr x2, [x24, sapphire.SN_KIND]
    mov x25, 0                  // sz

    cmp x2, sapphire.STMT_LABEL
    b.eq .l_label
    cmp x2, sapphire.STMT_ANCHOR
    b.eq .l_sz_done
    cmp x2, sapphire.STMT_DATA
    b.eq .l_data
    cmp x2, sapphire.STMT_FILL
    b.eq .l_fill
    cmp x2, sapphire.STMT_ALIGN
    b.eq .l_align
    cmp x2, sapphire.STMT_PADTO
    b.eq .l_padto
    cmp x2, sapphire.STMT_RESERVE
    b.eq .l_reserve
    // STMT_INSN
    ldr x3, [x28, sapphire.ST_ARCH]
    cmp x3, sapphire.ARCH_AARCH64
    b.ne .l_x86_insn
    mov x25, 4
    b .l_sz_done
.l_x86_insn:
    ldrsw x3, [x24, sapphire.SN_FRAME_ID]
    str x3, [x28, sapphire.ST_EVAL_FRAME]
    mov x0, x24
    mov x1, 0                   // emit_mode = 0 (size only)
    bl x86_enc.encode_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    cbz x1, .fail               // x1 = ok
    mov x25, x0                 // x0 = size
    b .l_sz_done

.l_label:
    ldr x0, [x24, sapphire.SN_ARG1]
    bl core.sym_ptr
    ldr x3, [x28, sapphire.ST_ORG]
    add x3, x3, x20
    ldr x4, [x0, sapphire.SM_ADDR_DEF]
    cbz x4, .lbl_upd
    ldr x5, [x0, sapphire.SM_ADDR]
    cmp x5, x3
    b.eq .l_sz_done
.lbl_upd:
    str x3, [x0, sapphire.SM_ADDR]
    mov x4, 1
    str x4, [x0, sapphire.SM_ADDR_DEF]
    mov x21, 1
    b .l_sz_done

.l_data:
    ldr x3, [x24, sapphire.SN_ARG1] // width
    ldr x4, [x24, sapphire.SN_ARG2] // items
    ldr x5, [x24, sapphire.SN_ARG3] // count
    mov x6, 0
.ld_loop:
    cmp x6, x5
    b.ge .l_sz_done
    mov x7, sapphire.DI_SIZE
    madd x7, x6, x7, x4
    ldr x8, [x7, sapphire.DI_KIND]
    cbnz x8, .ld_str
    add x25, x25, x3
    b .ld_nx
.ld_str:
    ldr x8, [x7, sapphire.DI_LEN]
    add x25, x25, x8
.ld_nx:
    add x6, x6, 1
    b .ld_loop

.l_fill:
    ldr x25, [x24, sapphire.SN_ARG1]
    b .l_sz_done

.l_align:
    ldr x3, [x24, sapphire.SN_ARG1]
    ldr x4, [x28, sapphire.ST_ORG]
    add x4, x4, x20
    sub x5, x3, 1
    and x6, x4, x5
    cbz x6, .l_sz_done
    sub x25, x3, x6
    b .l_sz_done

.l_padto:
    ldr x3, [x24, sapphire.SN_ARG1]
    cmp x20, x3
    b.hi .l_sz_done
    sub x25, x3, x20
    b .l_sz_done

.l_reserve:
    ldr x3, [x24, sapphire.SN_ARG2]
    ldr x4, [x28, sapphire.ST_ORG]
    add x4, x4, x20
    sub x5, x3, 1
    and x6, x4, x5
    cbz x6, .lr_sz
    sub x6, x3, x6
.lr_sz:
    ldr x25, [x24, sapphire.SN_ARG1]
    add x25, x25, x6

.l_sz_done:
    ldr x1, [x24, sapphire.SN_SIZE_B]
    cmp x1, x25
    b.eq .sz_same
    str x25, [x24, sapphire.SN_SIZE_B]
    mov x21, 1
.sz_same:
    add x20, x20, x25
    add x22, x22, 1
    b .lay_stmt

.lay_after:
    bl core.layout_address_regions
    cbz x0, .fail
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .fail

    // For AArch64, all sizes are fixed so pass 0 already placed every label!
    ldr x0, [x28, sapphire.ST_ARCH]
    cmp x0, sapphire.ARCH_AARCH64
    b.eq .emit_pass

    // For x86: check ALL automatic short branches against THIS SAME layout and widen overflowing ones
    bl core.reset_const_caches
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    mov x26, 0                  // any_widened
    mov x22, 0
.widen_loop:
    cmp x22, x23
    b.ge .widen_done
    mov x0, x22
    bl core.stmt_ptr
    mov x24, x0
    ldr x2, [x24, sapphire.SN_KIND]
    cmp x2, sapphire.STMT_INSN
    b.ne .w_nx
    ldr x2, [x24, sapphire.SN_ARG2] // relaxed_wide
    cbnz x2, .w_nx
    ldrsw x3, [x24, sapphire.SN_FRAME_ID]
    str x3, [x28, sapphire.ST_EVAL_FRAME]
    mov x0, x24
    mov x1, 0                   // emit_mode = 0
    bl x86_enc.encode_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    // returns x0=size, x1=ok, x2=needs_widen
    cbz x1, .fail
    cbz x2, .w_nx
    mov x3, 1
    str x3, [x24, sapphire.SN_ARG2]
    mov x26, 1
.w_nx:
    add x22, x22, 1
    b .widen_loop

.widen_done:
    cbz x19, .next_pass
    orr x0, x21, x26
    cbz x0, .emit_pass
.next_pass:
    add x19, x19, 1
    b .pass_loop

.err_conv:
    mov x0, 0
    mov x1, 0
    adr x2, .m_conv
    bl sys.diag_err
    b .fail

// ---- Final Emission Pass ----
.emit_pass:
    bl core.reset_const_caches
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    str xzr, [x28, sapphire.ST_OUT_LEN]

    mov x27, 0                  // seen_nobits = 0
    mov x22, 0
    ldr x23, [x28, sapphire.ST_STMT_LEN]
.em_loop:
    cmp x22, x23
    b.ge .em_check_consts
    mov x0, x22
    bl core.stmt_ptr
    mov x24, x0
    ldr x3, [x28, sapphire.ST_OUT_LEN]
    str x3, [sp, -16]!          // save off_before for --defogger
    ldr x3, [x24, sapphire.SN_SRC_REG]
    str x3, [x28, sapphire.ST_EVAL_REGION]
    ldrsw x4, [x24, sapphire.SN_FRAME_ID]
    str x4, [x28, sapphire.ST_EVAL_FRAME]
    cmp x3, 0
    b.lt .em_not_nb
    mov x0, x3
    bl core.reg_ptr
    ldr x4, [x0, sapphire.RG_ATTRS]
    tbz x4, 3, .em_not_nb
    ldr x5, [x24, sapphire.SN_SIZE_B]
    cbz x5, .em_nx
    mov x27, 1
    b .em_nx
.em_not_nb:
    cbz x27, .em_do_emit
    ldr x5, [x24, sapphire.SN_SIZE_B]
    cbz x5, .em_do_emit
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, .m_after_nobits
    bl sys.diag_err
    b .em_nx
.em_do_emit:
    do native
        let stmt @ x24, kind @ x2, arch @ x3
        kind = mem64[stmt + sapphire.Stmt.kind]
        match kind
        when 0, sapphire.StmtKind.ANCHOR goto .em_nx
        when sapphire.StmtKind.DATA goto .em_data
        when sapphire.StmtKind.FILL goto .em_fill
        when sapphire.StmtKind.ALIGN goto .em_align
        when sapphire.StmtKind.PADTO goto .em_padto
        when sapphire.StmtKind.RESERVE goto .em_nx
        end

        // STMT_INSN
        arch = mem64[x28 + sapphire.State.arch]
        match arch
        when sapphire.ARCH_AARCH64 goto .em_a64
        end
    end
    mov x0, x24
    mov x1, 1                   // emit_mode = 1
    bl x86_enc.encode_stmt
    b .em_nx
.em_a64:
    mov x0, x24
    bl a64_enc.encode_stmt
    b .em_nx

.em_data:
    ldr x3, [x24, sapphire.SN_MOD]
    str x3, [x28, sapphire.ST_CUR_MOD]
    ldr x3, [x24, sapphire.SN_SCOPE]
    str x3, [x28, sapphire.ST_CUR_SCOPE]
    ldr x3, [x28, sapphire.ST_ORG]
    ldr x4, [x28, sapphire.ST_OUT_LEN]
    add x3, x3, x4
    str x3, [x28, sapphire.ST_CUR_DOLLAR]

    ldr x19, [x24, sapphire.SN_ARG1] // width
    ldr x20, [x24, sapphire.SN_ARG2] // items
    ldr x21, [x24, sapphire.SN_ARG3] // count
    mov x25, 0
.emd_loop:
    cmp x25, x21
    b.ge .em_nx
    mov x26, sapphire.DI_SIZE
    madd x26, x25, x26, x20
    ldr x0, [x26, sapphire.DI_KIND]
    cbnz x0, .emd_str
    ldr x0, [x26, sapphire.DI_PTR]
    bl expr.eval
    cbz x3, .emd_nx
    lsl x2, x19, 3              // wbits = width * 8
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_data_width
    mov x4, x0
    ldp x0, x1, [sp], 16
    cbz x4, .emd_ovf
    cmp x19, 1
    b.eq .emd_b1
    cmp x19, 2
    b.eq .emd_b2
    cmp x19, 4
    b.eq .emd_b4
    bl sys.out_push_u64
    b .emd_nx
.emd_b1:
    bl sys.out_push_byte
    b .emd_nx
.emd_b2:
    bl sys.out_push_u16
    b .emd_nx
.emd_b4:
    bl sys.out_push_u32
    b .emd_nx
.emd_ovf:
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x26, sapphire.DI_LINE]
    adr x2, .m_data_ovf
    bl sys.diag_err
    b .emd_nx
.emd_str:
    ldr x0, [x26, sapphire.DI_PTR]
    ldr x1, [x26, sapphire.DI_LEN]
    bl sys.out_bytes
.emd_nx:
    add x25, x25, 1
    b .emd_loop

.em_fill:
    ldr x0, [x24, sapphire.SN_ARG2]
    ldr x1, [x24, sapphire.SN_ARG1]
    bl sys.out_fill
    b .em_nx

.em_align:
    ldr x3, [x24, sapphire.SN_ARG1]
    ldr x4, [x28, sapphire.ST_ORG]
    ldr x5, [x28, sapphire.ST_OUT_LEN]
    add x4, x4, x5
    sub x6, x3, 1
    and x7, x4, x6
    cbz x7, .em_nx
    sub x1, x3, x7
    ldr x0, [x24, sapphire.SN_ARG2]
    bl sys.out_fill
    b .em_nx

.em_padto:
    ldr x3, [x24, sapphire.SN_ARG1]
    ldr x4, [x28, sapphire.ST_OUT_LEN]
    cmp x4, x3
    b.hi .em_pad_ov
    sub x1, x3, x4
    ldr x0, [x24, sapphire.SN_ARG2]
    bl sys.out_fill
    b .em_nx
.em_pad_ov:
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, .m_pad_ov
    bl sys.diag_err

.em_nx:
    ldr x1, [sp], 16            // off_before
    ldr x2, [x28, sapphire.ST_OUT_LEN]
    mov x0, x24
    bl debug_info.record_raw_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    add x22, x22, 1
    b .em_loop

.em_check_consts:
    // Validate unused constants for cycles/unresolved refs
    mov x22, 0
    ldr x23, [x28, sapphire.ST_SYM_LEN]
.cc_loop:
    cmp x22, x23
    b.ge .em_done
    mov x0, x22
    bl core.sym_ptr
    mov x24, x0
    ldr x1, [x24, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_CONST
    b.ne .cc_nx
    ldr x1, [x24, sapphire.SM_EVAL_ST]
    cbnz x1, .cc_nx
    ldr x1, [x28, sapphire.ST_GC_ENABLED]
    cbz x1, .cc_chk_reg
    ldr x1, [x24, sapphire.SM_MOD]
    cbz x1, .cc_chk_reg
    ldr x1, [x24, sapphire.SM_OBJ_META]
    tbz x1, 0, .cc_nx
.cc_chk_reg:
    ldr x1, [x24, sapphire.SM_REG_IDX]
    cmp x1, 0
    b.lt .cc_do
    mov x0, x1
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .cc_nx
.cc_do:
    mov x1, 1
    str x1, [x24, sapphire.SM_EVAL_ST]
    ldr x1, [x24, sapphire.SM_MOD]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x24, sapphire.SM_PARENT]
    str x1, [x28, sapphire.ST_CUR_SCOPE]
    ldr x0, [x24, sapphire.SM_ADDR_DEF]
    cmp x0, 0
    b.lt .cc_nodol
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_OFFSET]
    ldr x2, [x28, sapphire.ST_ORG]
    add x1, x1, x2
    str x1, [x28, sapphire.ST_CUR_DOLLAR]
    b .cc_eval
.cc_nodol:
    mov x1, 1
    str x1, [x28, sapphire.ST_DOLLAR_INV]
.cc_eval:
    ldr x0, [x24, sapphire.SM_ADDR]
    bl expr.eval
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    cbz x3, .cc_fail
    str x0, [x24, sapphire.SM_CACHE_LO]
    str x1, [x24, sapphire.SM_CACHE_HI]
    str x2, [x24, sapphire.SM_CACHE_FLG]
    mov x4, 2
    str x4, [x24, sapphire.SM_EVAL_ST]
    b .cc_nx
.cc_fail:
    str xzr, [x24, sapphire.SM_EVAL_ST]
.cc_nx:
    add x22, x22, 1
    b .cc_loop

.em_done:
    bl validate_match_cases
    bl core_decl.validate_asserts
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cmp x0, 0
    cset x0, eq
    b .ret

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

.m_conv:     byte "layout did not converge", 0
.m_data_ovf: byte "data value out of range for directive width", 0
.m_pad_ov:       byte "'padto' overrun: current file offset exceeds target offset", 0
.m_after_nobits: byte "cannot emit bytes after a 'nobits' region in flat-binary output", 0

align 4
// ---- Relocatable ELF64 Object Layout & Emission (--format elf64-obj) ----
apply_exports:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]

    mov x19, 0                  // i
    ldr x20, [x28, sapphire.ST_EXPORT_LEN]
.ae_lp:
    cmp x19, x20
    b.ge .ae_done
    ldr x21, [x28, sapphire.ST_EXPORTS]
    mov x4, sapphire.ED_SIZE
    madd x21, x19, x4, x21      // ExportDecl*
    ldr x0, [x21, sapphire.ED_MOD]
    ldr x1, [x21, sapphire.ED_NAME]
    bl core.find_ordinary_sym
    cmp x0, 0
    b.lt .ae_undef
    bl core.sym_ptr
    mov x22, x0                 // Symbol*
    ldr x4, [x22, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_EXTERN
    b.eq .ae_ext
    ldr x5, [x22, sapphire.SM_OBJ_META]
    ldr x6, [x21, sapphire.ED_META]
    tbz x5, 0, .ae_set
    // Repeated export: check bind(1..2), vis(3), explicit type(4..5 if both bit6)
    and x7, x5, 0x0e
    and x8, x6, 0x0e
    cmp x7, x8
    b.ne .ae_conf
    tbz x5, 6, .ae_set
    tbz x6, 6, .ae_set
    and x7, x5, 0x30
    and x8, x6, 0x30
    cmp x7, x8
    b.ne .ae_conf
.ae_set:
    // Preserve existing explicit type if new decl has none
    orr x7, x6, 1               // exported = 1
    tbnz x6, 6, .ae_st
    tbz x5, 6, .ae_st
    and x8, x5, 0x70
    orr x7, x7, x8
.ae_st:
    str x7, [x22, sapphire.SM_OBJ_META]
    b .ae_nx
.ae_undef:
    ldr x0, [x21, sapphire.ED_FILE]
    ldr x1, [x21, sapphire.ED_LINE]
    adr x2, .m_exp_undef
    bl sys.diag_err
    b .ae_nx
.ae_ext:
    ldr x0, [x21, sapphire.ED_FILE]
    ldr x1, [x21, sapphire.ED_LINE]
    adr x2, .m_exp_ext
    bl sys.diag_err
    b .ae_nx
.ae_conf:
    ldr x0, [x21, sapphire.ED_FILE]
    ldr x1, [x21, sapphire.ED_LINE]
    adr x2, .m_exp_conf
    bl sys.diag_err
.ae_nx:
    add x19, x19, 1
    b .ae_lp
.ae_done:
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cmp x0, 0
    cset x0, eq
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.m_exp_undef: byte "exported symbol is not defined", 0
.m_exp_ext:   byte "cannot 'export' symbol declared as 'extern'", 0
.m_exp_conf:  byte "conflicting attributes in repeated 'export' declaration", 0

align 4
layout_and_emit_obj:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88]=pass, [sp, 96]=any_changed, [sp, 104]=cur_off

    bl apply_exports
    cbz x0, .lo_fail

    // Mark all non-imported regions as emitted ELF sections
    mov x19, 0
    ldr x20, [x28, sapphire.ST_REG_LEN]
.lo_mrk:
    cmp x19, x20
    b.ge .lo_chk_syms
    mov x0, x19
    bl core.reg_ptr
    ldr x4, [x0, sapphire.RG_FROM_IMP]
    cbnz x4, .lo_mrk_nx
    mov x4, 1
    str x4, [x0, sapphire.RG_EMITTED]
.lo_mrk_nx:
    add x19, x19, 1
    b .lo_mrk

.lo_chk_syms:
    ldr x4, [x28, sapphire.ST_GC_ENABLED]
    cbz x4, .lo_no_gc
    bl core_gc.run_gc
.lo_no_gc:
    // Validate exported labels live in emitted regions
    mov x19, 0
    ldr x20, [x28, sapphire.ST_SYM_LEN]
.lo_cs:
    cmp x19, x20
    b.ge .lo_chk_bits
    mov x0, x19
    bl core.sym_ptr
    mov x21, x0
    ldr x4, [x21, sapphire.SM_OBJ_META]
    tbz x4, 0, .lo_cs_nx
    ldr x4, [x21, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_ALIAS
    b.ne .lo_cs_chk_lbl
    mov x0, x19
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .lo_cs_err
    bl core.sym_ptr
    mov x21, x0
    ldr x4, [x21, sapphire.SM_KIND]
.lo_cs_chk_lbl:
    cbnz x4, .lo_cs_nx          // SYM_LABEL == 0
    ldr x5, [x21, sapphire.SM_REG_IDX]
    cmp x5, 0
    b.lt .lo_cs_err
    mov x0, x5
    bl core.reg_ptr
    ldr x6, [x0, sapphire.RG_EMITTED]
    cbnz x6, .lo_cs_nx
.lo_cs_err:
    ldr x0, [x21, sapphire.SM_FILE]
    ldr x1, [x21, sapphire.SM_LINE]
    adr x2, .m_exp_unem
    bl sys.diag_err
.lo_cs_nx:
    add x19, x19, 1
    b .lo_cs

.lo_chk_bits:
    mov x19, 0
    ldr x20, [x28, sapphire.ST_REG_LEN]
.lo_cb_r:
    cmp x19, x20
    b.ge .lo_chk_err
    mov x0, x19
    bl core.reg_ptr
    ldr x4, [x0, sapphire.RG_EMITTED]
    cbz x4, .lo_cb_rnx
    ldr x21, [x0, sapphire.RG_STMTS]
    ldr x22, [x0, sapphire.RG_STMT_LEN]
    mov x23, 0
.lo_cb_s:
    cmp x23, x22
    b.ge .lo_cb_rnx
    mov x4, sapphire.SN_SIZE
    madd x24, x23, x4, x21
    ldr x5, [x24, sapphire.SN_KIND]
    cmp x5, sapphire.STMT_INSN
    b.ne .lo_cb_snx
    ldr x5, [x24, sapphire.SN_BITS]
    cmp x5, 64
    b.eq .lo_cb_snx
    ldr x0, [x24, sapphire.SN_FILE]
    ldr x1, [x24, sapphire.SN_LINE]
    adr x2, .m_obj_64
    bl sys.diag_err
.lo_cb_snx:
    add x23, x23, 1
    b .lo_cb_s
.lo_cb_rnx:
    add x19, x19, 1
    b .lo_cb_r

.lo_chk_err:
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .lo_fail

    // ---- Multi-pass layout across emitted regions ----
    str xzr, [sp, 88]           // pass = 0
.lo_pass:
    ldr x4, [sp, 88]
    cmp x4, 64
    b.ge .lo_err_conv
    bl core.reset_const_caches
    ldr x4, [sp, 88]
    cmp x4, 0
    cset x0, eq
    str x0, [x28, sapphire.ST_ALLOW_UNRES]
    str xzr, [sp, 96]           // any_changed = 0

    mov x19, 0                  // ri
    ldr x20, [x28, sapphire.ST_REG_LEN]
.lo_rlp:
    cmp x19, x20
    b.ge .lo_after_lay
    mov x0, x19
    bl core.reg_ptr
    mov x21, x0                 // RegRec*
    ldr x4, [x21, sapphire.RG_EMITTED]
    cbz x4, .lo_rnx
    str x19, [x28, sapphire.ST_EMIT_REG]
    mov x22, 0                  // cur_off
    mov x23, 0                  // i
    ldr x24, [x21, sapphire.RG_STMT_LEN]
.lo_slp:
    cmp x23, x24
    b.ge .lo_rnx
    ldr x4, [x21, sapphire.RG_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x25, x23, x5, x4       // Stmt*
    ldr x6, [x25, sapphire.SN_SRC_REG]
    str x6, [x28, sapphire.ST_EVAL_REGION]
    ldr x6, [x25, sapphire.SN_KIND]
    cbnz x6, .lo_pre_off
    add x7, x23, 1
    cmp x7, x24
    b.ge .lo_pre_off
    mov x8, sapphire.SN_SIZE
    ldr x9, [x21, sapphire.RG_STMTS]
    madd x9, x7, x8, x9
    ldr x8, [x9, sapphire.SN_KIND]
    cmp x8, sapphire.STMT_RESERVE
    b.ne .lo_pre_off
    ldr x8, [x9, sapphire.SN_ARG2]
    sub x9, x8, 1
    and x9, x22, x9
    cbz x9, .lo_pre_off
    sub x22, x22, x9
    add x22, x22, x8
.lo_pre_off:
    ldr x6, [x25, sapphire.SN_OFFSET]
    cmp x6, x22
    b.eq .lo_osame
    str x22, [x25, sapphire.SN_OFFSET]
    mov x6, 1
    str x6, [sp, 96]
.lo_osame:
    ldr x6, [x25, sapphire.SN_KIND]
    mov x26, 0                  // sz
    cbz x6, .lo_slbl
    cmp x6, sapphire.STMT_ANCHOR
    b.eq .lo_sanc
    cmp x6, sapphire.STMT_DATA
    b.eq .lo_sdat
    cmp x6, sapphire.STMT_FILL
    b.eq .lo_sfil
    cmp x6, sapphire.STMT_ALIGN
    b.eq .lo_saln
    cmp x6, sapphire.STMT_PADTO
    b.eq .lo_spad
    cmp x6, sapphire.STMT_RESERVE
    b.eq .lo_sreserve
    // STMT_INSN
    ldr x7, [x28, sapphire.ST_ARCH]
    cmp x7, sapphire.ARCH_AARCH64
    b.ne .lo_sx86
    mov x26, 4
    b .lo_szd
.lo_sx86:
    ldrsw x7, [x25, sapphire.SN_FRAME_ID]
    str x7, [x28, sapphire.ST_EVAL_FRAME]
    mov x0, x25
    mov x1, 0
    bl x86_enc.encode_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    cbz x1, .lo_fail_clr
    mov x26, x0
    b .lo_szd
.lo_slbl:
    add x1, x23, 1
    cmp x1, x24
    b.ge .lo_slbl_set
    mov x2, sapphire.SN_SIZE
    ldr x3, [x21, sapphire.RG_STMTS]
    madd x3, x1, x2, x3
    ldr x4, [x3, sapphire.SN_KIND]
    cmp x4, sapphire.STMT_RESERVE
    b.ne .lo_slbl_set
    ldr x4, [x3, sapphire.SN_ARG2]
    sub x5, x4, 1
    and x5, x22, x5
    cbz x5, .lo_slbl_set
    sub x22, x22, x5
    add x22, x22, x4
    str x22, [x25, sapphire.SN_OFFSET]
.lo_slbl_set:
    ldr x0, [x25, sapphire.SN_ARG1]
    bl core.sym_ptr
    str x19, [x0, sapphire.SM_REG_IDX]
    ldr x7, [x0, sapphire.SM_ADDR_DEF]
    cbz x7, .lo_lu
    ldr x8, [x0, sapphire.SM_ADDR]
    cmp x8, x22
    b.eq .lo_szd
.lo_lu:
    str x22, [x0, sapphire.SM_ADDR]
    mov x7, 1
    str x7, [x0, sapphire.SM_ADDR_DEF]
    str x7, [sp, 96]
    b .lo_szd
.lo_sanc:
    ldr x0, [x25, sapphire.SN_ARG1]
    cmp x0, 0
    b.lt .lo_szd
    bl core.sym_ptr
    str x19, [x0, sapphire.SM_REG_IDX]
    b .lo_szd
.lo_sdat:
    ldr x7, [x25, sapphire.SN_ARG1]
    ldr x8, [x25, sapphire.SN_ARG2]
    ldr x9, [x25, sapphire.SN_ARG3]
    mov x10, 0
.lo_sdl:
    cmp x10, x9
    b.ge .lo_szd
    mov x11, sapphire.DI_SIZE
    madd x11, x10, x11, x8
    ldr x12, [x11, sapphire.DI_KIND]
    cbnz x12, .lo_sds
    add x26, x26, x7
    b .lo_sdn
.lo_sds:
    ldr x12, [x11, sapphire.DI_LEN]
    add x26, x26, x12
.lo_sdn:
    add x10, x10, 1
    b .lo_sdl
.lo_sfil:
    ldr x26, [x25, sapphire.SN_ARG1]
    b .lo_szd
.lo_saln:
    ldr x7, [x25, sapphire.SN_ARG1]
    ldr x8, [x21, sapphire.RG_ALIGN]
    cmp x7, x8
    b.ls .lo_sa_ok
    str x7, [x21, sapphire.RG_ALIGN]
.lo_sa_ok:
    sub x8, x7, 1
    and x9, x22, x8
    cbz x9, .lo_szd
    sub x26, x7, x9
    b .lo_szd
.lo_sreserve:
    ldr x7, [x25, sapphire.SN_ARG2]
    sub x8, x7, 1
    and x8, x22, x8
    cbz x8, .lo_sr_size
    sub x8, x7, x8
    b .lo_sr_pad
.lo_sr_size:
    mov x8, 0
.lo_sr_pad:
    ldr x26, [x25, sapphire.SN_ARG1]
    add x26, x26, x8
    b .lo_szd
.lo_spad:
    ldr x7, [x25, sapphire.SN_ARG1]
    cmp x22, x7
    b.hi .lo_szd
    sub x26, x7, x22
.lo_szd:
    ldr x7, [x25, sapphire.SN_SIZE_B]
    cmp x7, x26
    b.eq .lo_szs
    str x26, [x25, sapphire.SN_SIZE_B]
    mov x7, 1
    str x7, [sp, 96]
.lo_szs:
    add x22, x22, x26
    add x23, x23, 1
    b .lo_slp
.lo_rnx:
    add x19, x19, 1
    b .lo_rlp

.lo_after_lay:
    bl core.layout_address_regions
    cbz x0, .lo_fail
    mov x0, -1
    str x0, [x28, sapphire.ST_EMIT_REG]
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .lo_fail

    // AArch64 converges on pass 0
    ldr x4, [x28, sapphire.ST_ARCH]
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .lo_emit

    // x86 branch relaxation across emitted regions
    bl core.reset_const_caches
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    mov x27, 0                  // any_widened
    mov x19, 0
    ldr x20, [x28, sapphire.ST_REG_LEN]
.lo_wr:
    cmp x19, x20
    b.ge .lo_wdone
    mov x0, x19
    bl core.reg_ptr
    mov x21, x0
    ldr x4, [x21, sapphire.RG_EMITTED]
    cbz x4, .lo_wr_nx
    str x19, [x28, sapphire.ST_EMIT_REG]
    mov x23, 0
    ldr x24, [x21, sapphire.RG_STMT_LEN]
.lo_ws:
    cmp x23, x24
    b.ge .lo_wr_nx
    ldr x4, [x21, sapphire.RG_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x25, x23, x5, x4
    ldr x6, [x25, sapphire.SN_KIND]
    cmp x6, sapphire.STMT_INSN
    b.ne .lo_ws_nx
    ldr x6, [x25, sapphire.SN_ARG2]
    cbnz x6, .lo_ws_nx
    ldrsw x7, [x25, sapphire.SN_FRAME_ID]
    str x7, [x28, sapphire.ST_EVAL_FRAME]
    mov x0, x25
    mov x1, 0
    bl x86_enc.encode_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    cbz x1, .lo_fail_clr
    cbz x2, .lo_ws_nx
    mov x6, 1
    str x6, [x25, sapphire.SN_ARG2]
    mov x27, 1
.lo_ws_nx:
    add x23, x23, 1
    b .lo_ws
.lo_wr_nx:
    add x19, x19, 1
    b .lo_wr

.lo_wdone:
    mov x0, -1
    str x0, [x28, sapphire.ST_EMIT_REG]
    ldr x4, [sp, 88]
    cbz x4, .lo_nxp
    ldr x5, [sp, 96]
    orr x5, x5, x27
    cbz x5, .lo_emit
.lo_nxp:
    add x4, x4, 1
    str x4, [sp, 88]
    b .lo_pass

.lo_err_conv:
    mov x0, 0
    mov x1, 0
    adr x2, .m_lo_conv
    bl sys.diag_err
    b .lo_fail

    // ---- Final Emission Pass per Emitted Region ----
.lo_emit:
    bl core.reset_const_caches
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    mov x19, 0                  // ri
    ldr x20, [x28, sapphire.ST_REG_LEN]
.lo_er:
    cmp x19, x20
    b.ge .lo_after_emit
    mov x0, x19
    bl core.reg_ptr
    mov x21, x0                 // RegRec*
    ldr x4, [x21, sapphire.RG_EMITTED]
    cbz x4, .lo_er_nx
    str x19, [x28, sapphire.ST_EMIT_REG]
    str xzr, [x28, sapphire.ST_OUT_LEN]
    str xzr, [x21, sapphire.RG_RELOC_LEN]
    str xzr, [x21, sapphire.RG_DATA_LEN]
    str xzr, [x21, sapphire.RG_DATA_BUF]
    mov x22, 0                  // cur_off
    mov x23, 0                  // i
    ldr x24, [x21, sapphire.RG_STMT_LEN]
.lo_es:
    cmp x23, x24
    b.ge .lo_er_fin
    ldr x4, [x21, sapphire.RG_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x25, x23, x5, x4       // Stmt*
    ldr x6, [x25, sapphire.SN_SRC_REG]
    str x6, [x28, sapphire.ST_EVAL_REGION]
    str x22, [x28, sapphire.ST_CUR_STMT_OFF]
    ldrsw x6, [x25, sapphire.SN_FRAME_ID]
    str x6, [x28, sapphire.ST_EVAL_FRAME]
    ldr x6, [x25, sapphire.SN_KIND]
    cbz x6, .lo_es_nx           // STMT_LABEL == 0
    cmp x6, sapphire.STMT_ANCHOR
    b.eq .lo_es_nx
    cmp x6, sapphire.STMT_DATA
    b.eq .lo_edat
    cmp x6, sapphire.STMT_FILL
    b.eq .lo_efil
    cmp x6, sapphire.STMT_ALIGN
    b.eq .lo_ealn
    cmp x6, sapphire.STMT_PADTO
    b.eq .lo_epad
    cmp x6, sapphire.STMT_RESERVE
    b.eq .lo_eres
    // STMT_INSN
    ldr x7, [x28, sapphire.ST_ARCH]
    cmp x7, sapphire.ARCH_AARCH64
    b.eq .lo_ea64
    mov x0, x25
    mov x1, 1
    bl x86_enc.encode_stmt
    add x22, x22, x0
    b .lo_es_nx
.lo_ea64:
    mov x0, x25
    bl a64_enc.encode_stmt
    add x22, x22, 4
    b .lo_es_nx

.lo_edat:
    ldr x6, [x25, sapphire.SN_MOD]
    str x6, [x28, sapphire.ST_CUR_MOD]
    ldr x6, [x25, sapphire.SN_SCOPE]
    str x6, [x28, sapphire.ST_CUR_SCOPE]
    str x22, [x28, sapphire.ST_CUR_DOLLAR]
    ldr x26, [x25, sapphire.SN_ARG1] // width
    ldr x27, [x25, sapphire.SN_ARG2] // items
    ldr x6,  [x25, sapphire.SN_ARG3] // count
    str x6,  [sp, 96]
    str xzr, [sp, 104]          // j = 0
.lo_edl:
    ldr x6, [sp, 104]
    ldr x7, [sp, 96]
    cmp x6, x7
    b.ge .lo_es_nx
    mov x8, sapphire.DI_SIZE
    madd x8, x6, x8, x27        // DataItem*
    ldr x9, [x8, sapphire.DI_KIND]
    cbnz x9, .lo_ed_str
    str x8, [sp, -16]!
    ldr x0, [x8, sapphire.DI_PTR]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .lo_ed_nx
    // Check reloc operator / relocatable symbol
    ldr x9, [x28, sapphire.ST_EV_ROP]
    cbnz x9, .lo_ed_rop_err
    ldr x9, [x28, sapphire.ST_EV_RSYM]
    cmp x9, 0
    b.lt .lo_ed_lit
    // Data relocation: require width 4 or 8
    cmp x26, 4
    b.eq .lo_ed_rel4
    cmp x26, 8
    b.ne .lo_ed_rw_err
    ldr x10, [x28, sapphire.ST_ARCH]
    mov x1, elf64_obj.R_X86_64_64
    mov x11, elf64_obj.R_AARCH64_ABS64
    cmp x10, sapphire.ARCH_AARCH64
    csel x1, x11, x1, eq
    mov x0, x22
    mov x2, x9
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    bl sys.out_push_u64
    add x22, x22, 8
    b .lo_ed_nx
.lo_ed_rel4:
    ldr x10, [x28, sapphire.ST_ARCH]
    mov x1, elf64_obj.R_X86_64_32
    mov x11, elf64_obj.R_AARCH64_ABS32
    cmp x10, sapphire.ARCH_AARCH64
    csel x1, x11, x1, eq
    mov x0, x22
    mov x2, x9
    ldr x3, [x28, sapphire.ST_EV_RADD]
    bl core.emit_obj_reloc
    mov x0, 0
    bl sys.out_push_u32
    add x22, x22, 4
    b .lo_ed_nx
.lo_ed_rop_err:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x8, sapphire.DI_LINE]
    adr x2, .m_dat_rop
    bl sys.diag_err
    b .lo_ed_nx
.lo_ed_rw_err:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x8, sapphire.DI_LINE]
    adr x2, .m_dat_rw
    bl sys.diag_err
    b .lo_ed_nx
.lo_ed_lit:
    lsl x2, x26, 3
    stp x0, x1, [sp, -32]!
    str x8, [sp, 16]
    bl sys.i128_fits_data_width
    mov x4, x0
    ldr x8, [sp, 16]
    ldp x0, x1, [sp], 32
    cbz x4, .lo_ed_ovf
    cmp x26, 1
    b.eq .lo_ed_b1
    cmp x26, 2
    b.eq .lo_ed_b2
    cmp x26, 4
    b.eq .lo_ed_b4
    bl sys.out_push_u64
    b .lo_ed_adv
.lo_ed_b1: bl sys.out_push_byte
    b .lo_ed_adv
.lo_ed_b2: bl sys.out_push_u16
    b .lo_ed_adv
.lo_ed_b4: bl sys.out_push_u32
.lo_ed_adv:
    add x22, x22, x26
    b .lo_ed_nx
.lo_ed_ovf:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x8, sapphire.DI_LINE]
    adr x2, .m_lo_ovf
    bl sys.diag_err
    b .lo_ed_nx
.lo_ed_str:
    ldr x0, [x8, sapphire.DI_PTR]
    ldr x1, [x8, sapphire.DI_LEN]
    add x22, x22, x1
    bl sys.out_bytes
.lo_ed_nx:
    ldr x6, [sp, 104]
    add x6, x6, 1
    str x6, [sp, 104]
    b .lo_edl

.lo_efil:
    ldr x6, [x25, sapphire.SN_ARG1]
    ldr x7, [x21, sapphire.RG_ATTRS]
    tbnz x7, 3, .lo_ef_nb
    ldr x0, [x25, sapphire.SN_ARG2]
    mov x1, x6
    bl sys.out_fill
.lo_ef_nb:
    add x22, x22, x6
    b .lo_es_nx

.lo_ealn:
    ldr x6, [x25, sapphire.SN_ARG1]
    sub x7, x6, 1
    and x8, x22, x7
    cbz x8, .lo_es_nx
    sub x9, x6, x8
    ldr x7, [x21, sapphire.RG_ATTRS]
    tbnz x7, 3, .lo_ea_nb
    ldr x0, [x25, sapphire.SN_ARG2]
    mov x1, x9
    str x9, [sp, -16]!
    bl sys.out_fill
    ldr x9, [sp], 16
.lo_ea_nb:
    add x22, x22, x9
    b .lo_es_nx

.lo_epad:
    ldr x6, [x25, sapphire.SN_ARG1]
    cmp x22, x6
    b.hi .lo_epad_ov
    sub x9, x6, x22
    ldr x7, [x21, sapphire.RG_ATTRS]
    tbnz x7, 3, .lo_ep_nb
    ldr x0, [x25, sapphire.SN_ARG2]
    mov x1, x9
    str x9, [sp, -16]!
    bl sys.out_fill
    ldr x9, [sp], 16
.lo_ep_nb:
    add x22, x22, x9
    b .lo_es_nx
.lo_epad_ov:
    ldr x0, [x25, sapphire.SN_FILE]
    ldr x1, [x25, sapphire.SN_LINE]
    adr x2, .m_lo_pad
    bl sys.diag_err

.lo_eres:
    ldr x6, [x25, sapphire.SN_OFFSET]
    cmp x22, x6
    csel x22, x6, x22, lt
    ldr x6, [x25, sapphire.SN_ARG1]
    add x22, x22, x6
.lo_es_nx:
    mov x0, x19                 // reg_idx
    mov x1, x25                 // Stmt*
    ldr x2, [x28, sapphire.ST_CUR_STMT_OFF] // off_before
    mov x3, x22                 // off_after
    bl debug_info.record_obj_stmt
    str xzr, [x28, sapphire.ST_EVAL_FRAME]
    add x23, x23, 1
    b .lo_es

.lo_er_fin:
    // Save region payload (copy ST_OUT_BUF[0..len) into arena if non-nobits, else store cur_off)
    ldr x4, [x21, sapphire.RG_ATTRS]
    tbnz x4, 3, .lo_fin_nb
    ldr x5, [x28, sapphire.ST_OUT_LEN]
    str x5, [x21, sapphire.RG_DATA_LEN]
    cbz x5, .lo_sym_sz
    mov x0, x5
    bl sys.alloc
    str x0, [x21, sapphire.RG_DATA_BUF]
    ldr x1, [x28, sapphire.ST_OUT_BUF]
    ldr x2, [x21, sapphire.RG_DATA_LEN]
    mov x3, 0
.lo_cp:
    cmp x3, x2
    b.ge .lo_sym_sz
    ldrb w4, [x1, x3]
    strb w4, [x0, x3]
    add x3, x3, 1
    b .lo_cp
.lo_fin_nb:
    str x22, [x21, sapphire.RG_DATA_LEN]

.lo_sym_sz:
    // Compute per-symbol byte size within this region
    mov x23, 0
.lo_ss_i:
    cmp x23, x24
    b.ge .lo_er_nx
    ldr x4, [x21, sapphire.RG_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x25, x23, x5, x4
    ldr x6, [x25, sapphire.SN_KIND]
    cmp x6, sapphire.STMT_LABEL
    b.ne .lo_ss_inx
    ldr x0, [x25, sapphire.SN_ARG1]
    bl core.sym_ptr
    mov x26, x0                 // Symbol*
    ldr x6, [x26, sapphire.SM_KIND]
    cbnz x6, .lo_ss_inx         // SYM_LABEL == 0
    ldr x27, [x25, sapphire.SN_OFFSET] // st_off
    mov x9, x22                 // next_off = cur_off
    add x10, x23, 1             // j = i + 1
.lo_ss_j:
    cmp x10, x24
    b.ge .lo_ss_set
    ldr x4, [x21, sapphire.RG_STMTS]
    mov x5, sapphire.SN_SIZE
    madd x11, x10, x5, x4
    ldr x6, [x11, sapphire.SN_KIND]
    cmp x6, sapphire.STMT_LABEL
    b.ne .lo_ss_jnx
    ldr x0, [x11, sapphire.SN_ARG1]
    stp x9, x10, [sp, -32]!
    str x11, [sp, 16]
    bl core.sym_ptr
    ldr x11, [sp, 16]
    ldp x9, x10, [sp], 32
    ldr x6, [x0, sapphire.SM_KIND]
    cbnz x6, .lo_ss_jnx         // SYM_LABEL == 0
    ldr x12, [x11, sapphire.SN_OFFSET]
    cmp x12, x27
    b.ls .lo_ss_jnx
    mov x9, x12
    b .lo_ss_set
.lo_ss_jnx:
    add x10, x10, 1
    b .lo_ss_j
.lo_ss_set:
    sub x12, x9, x27
    str x12, [x26, sapphire.SM_SYM_SIZE]
.lo_ss_inx:
    add x23, x23, 1
    b .lo_ss_i

.lo_er_nx:
    add x19, x19, 1
    b .lo_er

.lo_after_emit:
    mov x0, -1
    str x0, [x28, sapphire.ST_EMIT_REG]

    // Evaluate remaining SYM_CONST (including exported constants)
    mov x19, 0
    ldr x20, [x28, sapphire.ST_SYM_LEN]
.lo_cc:
    cmp x19, x20
    b.ge .lo_asrt
    mov x0, x19
    bl core.sym_ptr
    mov x21, x0
    ldr x4, [x21, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_CONST
    b.ne .lo_cc_nx
    ldr x4, [x21, sapphire.SM_EVAL_ST]
    cbnz x4, .lo_cc_nx
    ldr x4, [x28, sapphire.ST_GC_ENABLED]
    cbz x4, .lo_cc_chk_reg
    ldr x4, [x21, sapphire.SM_MOD]
    cbz x4, .lo_cc_chk_reg
    ldr x4, [x21, sapphire.SM_OBJ_META]
    tbz x4, 0, .lo_cc_nx
.lo_cc_chk_reg:
    ldr x5, [x21, sapphire.SM_REG_IDX]
    cmp x5, 0
    b.lt .lo_cc_go
    mov x0, x5
    bl core.reg_ptr
    ldr x6, [x0, sapphire.RG_EMITTED]
    cbz x6, .lo_cc_nx
.lo_cc_go:
    mov x4, 1
    str x4, [x21, sapphire.SM_EVAL_ST]
    ldr x4, [x21, sapphire.SM_MOD]
    str x4, [x28, sapphire.ST_CUR_MOD]
    ldr x4, [x21, sapphire.SM_PARENT]
    str x4, [x28, sapphire.ST_CUR_SCOPE]
    mov x4, 1
    str x4, [x28, sapphire.ST_DOLLAR_INV]
    ldr x0, [x21, sapphire.SM_ADDR]
    bl expr.eval
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    cbz x3, .lo_cc_fl
    str x0, [x21, sapphire.SM_CACHE_LO]
    str x1, [x21, sapphire.SM_CACHE_HI]
    str x2, [x21, sapphire.SM_CACHE_FLG]
    mov x4, 2
    str x4, [x21, sapphire.SM_EVAL_ST]
    b .lo_cc_nx
.lo_cc_fl:
    str xzr, [x21, sapphire.SM_EVAL_ST]
.lo_cc_nx:
    add x19, x19, 1
    b .lo_cc

.lo_asrt:
    bl core_decl.validate_asserts
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    cbnz x0, .lo_fail
    bl elf64_obj.write_object
    b .lo_ret

.lo_fail_clr:
    mov x0, -1
    str x0, [x28, sapphire.ST_EMIT_REG]
.lo_fail:
    mov x0, 0
.lo_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
.m_exp_unem: byte "exported symbol belongs to an unemitted region", 0
.m_obj_64:   byte "'--format elf64-obj' only supports 64-bit instructions", 0
.m_dat_rop:  byte "relocation operator is not supported inside a data directive", 0
.m_dat_rw:   byte "relocatable symbol in data directive requires 'dword' or 'qword'", 0
.m_lo_conv:  byte "object layout did not converge", 0
.m_lo_ovf:   byte "data value out of range for directive width", 0
.m_lo_pad:   byte "'padto' overrun in region", 0

align 4
// next_match_id() -> x0=unique match_id (1, 2, ...)
next_match_id:
    ldr x0, [x28, sapphire.ST_NEXT_MID]
    add x0, x0, 1
    str x0, [x28, sapphire.ST_NEXT_MID]
    ret

// record_match_case(x0=mid, x1=mod, x2=scope, x3=is_zero, x4=expr, x5=line, x6=file)
record_match_case:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    mov x25, x6

    // Determine target base & offsets: Region* if ST_ACT_REG >= 0, else State*
    ldr x0, [x28, sapphire.ST_ACT_REG]
    cmp x0, 0
    b.lt .mc_main_sink
    bl core.reg_ptr
    mov x26, x0                 // Region*
    ldr x7, [x26, sapphire.RG_MCASE_LEN]
    ldr x8, [x26, sapphire.RG_MCASE_CAP]
    cmp x7, x8
    b.lt .mc_reg_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x26, sapphire.RG_MCASES]
    ldr x2, [x26, sapphire.RG_MCASE_LEN]
    lsl x2, x2, 6
    cbz x2, .mc_reg_nocopy
    mov x3, x11
.mc_reg_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .mc_reg_cpy
.mc_reg_nocopy:
    str x11, [x26, sapphire.RG_MCASES]
    str x9,  [x26, sapphire.RG_MCASE_CAP]
.mc_reg_have:
    ldr x7, [x26, sapphire.RG_MCASE_LEN]
    ldr x8, [x26, sapphire.RG_MCASES]
    add x8, x8, x7, lsl 6
    str x19, [x8, sapphire.MC_MID]
    str x20, [x8, sapphire.MC_MOD]
    str x21, [x8, sapphire.MC_SCOPE]
    str x22, [x8, sapphire.MC_IS_ZERO]
    str x23, [x8, sapphire.MC_EXPR]
    str x24, [x8, sapphire.MC_LINE]
    str x25, [x8, sapphire.MC_FILE]
    ldr x9,  [x26, sapphire.RG_STMT_LEN]
    str x9,  [x8, sapphire.MC_STMT_IDX]
    add x7, x7, 1
    str x7, [x26, sapphire.RG_MCASE_LEN]
    b .mc_ret

.mc_main_sink:
    ldr x7, [x28, sapphire.ST_MCASE_LEN]
    ldr x8, [x28, sapphire.ST_MCASE_CAP]
    cmp x7, x8
    b.lt .mc_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6               // new_cap * 64
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x28, sapphire.ST_MCASES]
    ldr x2, [x28, sapphire.ST_MCASE_LEN]
    lsl x2, x2, 6
    cbz x2, .mc_nocopy
    mov x3, x11
.mc_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .mc_cpy
.mc_nocopy:
    str x11, [x28, sapphire.ST_MCASES]
    str x9,  [x28, sapphire.ST_MCASE_CAP]
.mc_have:
    ldr x7, [x28, sapphire.ST_MCASE_LEN]
    ldr x8, [x28, sapphire.ST_MCASES]
    add x8, x8, x7, lsl 6
    str x19, [x8, sapphire.MC_MID]
    str x20, [x8, sapphire.MC_MOD]
    str x21, [x8, sapphire.MC_SCOPE]
    str x22, [x8, sapphire.MC_IS_ZERO]
    str x23, [x8, sapphire.MC_EXPR]
    str x24, [x8, sapphire.MC_LINE]
    str x25, [x8, sapphire.MC_FILE]
    ldr x9,  [x28, sapphire.ST_STMT_LEN]
    str x9,  [x8, sapphire.MC_STMT_IDX]
    add x7, x7, 1
    str x7, [x28, sapphire.ST_MCASE_LEN]

.mc_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// validate_match_cases(): reject relocatable/label-dependent and duplicate case constants
validate_match_cases:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    ldr x19, [x28, sapphire.ST_MCASE_LEN]
    cbz x19, .vmc_ret
    ldr x20, [x28, sapphire.ST_MCASES]
    lsl x0, x19, 5              // len * 32 bytes ({lo(0), hi(8), valid(16)})
    bl sys.alloc
    mov x21, x0                 // vals_arr

    mov x22, 0                  // i = 0
.vmc_loop:
    cmp x22, x19
    b.ge .vmc_ret
    add x23, x20, x22, lsl 6    // mc = &mcases[i]
    ldr x4, [x23, sapphire.MC_IS_ZERO]
    cbz x4, .vmc_eval
    mov x24, 0                  // lo = 0
    mov x25, 0                  // hi = 0
    b .vmc_chk_dup

.vmc_eval:
    ldr x1, [x23, sapphire.MC_MOD]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x23, sapphire.MC_SCOPE]
    str x1, [x28, sapphire.ST_CUR_SCOPE]
    ldr x1, [x23, sapphire.MC_FILE]
    str x1, [x28, sapphire.ST_CUR_FILE]
    ldr x0, [x23, sapphire.MC_STMT_IDX]
    ldr x2, [x28, sapphire.ST_STMT_LEN]
    ldr x3, [x28, sapphire.ST_ORG]
    cmp x0, x2
    b.ge .vmc_set_dol
    bl core.stmt_ptr
    ldr x4, [x0, sapphire.SN_OFFSET]
    add x3, x3, x4
.vmc_set_dol:
    str x3, [x28, sapphire.ST_CUR_DOLLAR]
    ldr x0, [x23, sapphire.MC_EXPR]
    bl expr.eval
    cbz x3, .vmc_nx
    tst x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.eq .vmc_ev_ok
    ldr x0, [x23, sapphire.MC_FILE]
    ldr x1, [x23, sapphire.MC_LINE]
    adr x2, .m_mc_reloc
    bl sys.diag_err
    b .vmc_nx
.vmc_ev_ok:
    mov x24, x0                 // lo
    mov x25, x1                 // hi

.vmc_chk_dup:
    ldr x26, [x23, sapphire.MC_MID]
    mov x5, 0                   // j = 0
.vmc_dup_loop:
    cmp x5, x22
    b.ge .vmc_store
    add x6, x21, x5, lsl 5
    ldr x7, [x6, 16]            // valid[j]
    cbz x7, .vmc_dup_nx
    add x8, x20, x5, lsl 6
    ldr x9, [x8, sapphire.MC_MID]
    cmp x9, x26
    b.ne .vmc_dup_nx
    ldr x10, [x6]               // vals[j].lo
    ldr x11, [x6, 8]            // vals[j].hi
    cmp x10, x24
    b.ne .vmc_dup_nx
    cmp x11, x25
    b.ne .vmc_dup_nx
    ldr x0, [x23, sapphire.MC_FILE]
    ldr x1, [x23, sapphire.MC_LINE]
    adr x2, .m_mc_dup
    bl sys.diag_err
    b .vmc_nx
.vmc_dup_nx:
    add x5, x5, 1
    b .vmc_dup_loop

.vmc_store:
    add x6, x21, x22, lsl 5
    str x24, [x6]
    str x25, [x6, 8]
    mov x7, 1
    str x7, [x6, 16]
.vmc_nx:
    add x22, x22, 1
    b .vmc_loop

.vmc_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

.m_mc_reloc: byte "relocatable or label-dependent expression is not allowed as a 'match' case constant", 0
.m_mc_dup:   byte "duplicate case constant in 'match' block", 0

align 4
// out_cpu_features(x0=mask) — append "asimd" / "sse2+avx2+fma3" / "none" to ST_OUT_BUF
out_cpu_features:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, 0                  // emitted_any
    cbnz x19, .ocf_bits
    adr x0, .s_none
    bl sys.out_cstr
    b .ocf_ret
.ocf_bits:
    tst x19, sapphire.CPU_FEAT_ASIMD
    b.eq .ocf_sse2
    adr x0, core_decl.kf_asimd
    bl sys.out_cstr
    mov x20, 1
.ocf_sse2:
    tst x19, sapphire.CPU_FEAT_SSE2
    b.eq .ocf_sse41
    cbz x20, .ocf_sse2_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_sse2_p:
    adr x0, core_decl.kf_sse2
    bl sys.out_cstr
    mov x20, 1
.ocf_sse41:
    tst x19, sapphire.CPU_FEAT_SSE41
    b.eq .ocf_avx
    cbz x20, .ocf_sse41_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_sse41_p:
    adr x0, core_decl.kf_sse41
    bl sys.out_cstr
    mov x20, 1
.ocf_avx:
    tst x19, sapphire.CPU_FEAT_AVX
    b.eq .ocf_avx2
    cbz x20, .ocf_avx_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_avx_p:
    adr x0, core_decl.kf_avx
    bl sys.out_cstr
    mov x20, 1
.ocf_avx2:
    tst x19, sapphire.CPU_FEAT_AVX2
    b.eq .ocf_fma3
    cbz x20, .ocf_avx2_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_avx2_p:
    adr x0, core_decl.kf_avx2
    bl sys.out_cstr
    mov x20, 1
.ocf_fma3:
    tst x19, sapphire.CPU_FEAT_FMA3
    b.eq .ocf_shani
    cbz x20, .ocf_fma3_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_fma3_p:
    adr x0, core_decl.kf_fma3
    bl sys.out_cstr
    mov x20, 1
.ocf_shani:
    tst x19, sapphire.CPU_FEAT_SHANI
    b.eq .ocf_ret
    cbz x20, .ocf_shani_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_shani_p:
    adr x0, core_decl.kf_shani
    bl sys.out_cstr
.ocf_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.s_none: byte "none", 0

align 4
// write_map_file(x0=map_path) -> x0=0 on success, -1 on error
write_map_file:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]

    mov x19, x0                         // map_path
    ldr x20, [x28, sapphire.ST_OUT_LEN]   // total binary bytes
    str xzr, [x28, sapphire.ST_OUT_LEN]   // reuse ST_OUT_BUF for map text

    // Accumulate breakdown: x21=code, x22=data, x23=fill, x24=align, x25=padto
    mov x21, 0
    mov x22, 0
    mov x23, 0
    mov x24, 0
    mov x25, 0
    mov x26, 0
    ldr x27, [x28, sapphire.ST_STMT_LEN]
.wm_cnt:
    cmp x26, x27
    b.ge .wm_hdr
    mov x0, x26
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_KIND]
    ldr x2, [x0, sapphire.SN_SIZE_B]
    cmp x1, sapphire.STMT_INSN
    b.eq .wm_c_code
    cmp x1, sapphire.STMT_DATA
    b.eq .wm_c_data
    cmp x1, sapphire.STMT_FILL
    b.eq .wm_c_fill
    cmp x1, sapphire.STMT_ALIGN
    b.eq .wm_c_align
    cmp x1, sapphire.STMT_PADTO
    b.eq .wm_c_padto
    b .wm_c_nx
.wm_c_code:  add x21, x21, x2
    b .wm_c_nx
.wm_c_data:  add x22, x22, x2
    b .wm_c_nx
.wm_c_fill:  add x23, x23, x2
    b .wm_c_nx
.wm_c_align: add x24, x24, x2
    b .wm_c_nx
.wm_c_padto: add x25, x25, x2
.wm_c_nx:
    add x26, x26, 1
    b .wm_cnt

.wm_hdr:
    adr x0, .wm_s_hdr
    bl sys.out_cstr
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.eq .wm_arch_a64
    adr x0, .wm_s_x86
    b .wm_arch_p
.wm_arch_a64:
    adr x0, .wm_s_a64
.wm_arch_p:
    bl sys.out_cstr
    ldr x1, [x28, sapphire.ST_ABI]
    cbz x1, .wm_no_abi
    adr x0, .wm_s_abi
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_ABI_NAME]
    bl sys.out_cstr
    mov w0, '\n'
    bl sys.out_push_byte
    // Emit active pins line if any pin is bound for ST_ABI
    ldr x26, [x28, sapphire.ST_PIN_LEN]
    cbz x26, .wm_no_abi
    sub sp, sp, 16
    str xzr, [sp]               // [sp] = any_pin (0/1)
    mov x27, 0                  // index
.wm_pin_lp:
    cmp x27, x26
    b.ge .wm_pin_end
    ldr x0, [x28, sapphire.ST_PINS]
    add x0, x0, x27, lsl 6
    str x0, [sp, 8]             // [sp, 8] = PinRec*
    bl core_abi.pin_active_reg
    cmp x0, 0
    b.lt .wm_pin_nx
    stp x0, xzr, [sp, -16]!     // save reg_num
    ldr x1, [sp, 16]            // any_pin
    cbnz x1, .wm_pin_cm
    adr x0, .wm_s_pins
    bl sys.out_cstr
    b .wm_pin_nm
.wm_pin_cm:
    adr x0, .wm_s_cmsp
    bl sys.out_cstr
.wm_pin_nm:
    ldr x11, [sp, 24]           // PinRec*
    ldr x0, [x11, core_abi.PIN_NAME]
    bl sys.out_cstr
    mov w0, '='
    bl sys.out_push_byte
    ldp x1, xzr, [sp], 16       // restore reg_num into x1
    ldr x0, [x28, sapphire.ST_ABI]
    bl core_abi.abi_phys_reg_name
    bl sys.out_cstr
    mov x1, 1
    str x1, [sp]                // any_pin = 1
.wm_pin_nx:
    add x27, x27, 1
    b .wm_pin_lp
.wm_pin_end:
    ldr x1, [sp]
    add sp, sp, 16
    cbz x1, .wm_no_abi
    mov w0, '\n'
    bl sys.out_push_byte
.wm_no_abi:
    ldr x1, [x28, sapphire.ST_GPU]
    cbz x1, .wm_no_gpu
    adr x0, .wm_s_gpu
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_GPU_NAME]
    bl sys.out_cstr
    mov w0, '\n'
    bl sys.out_push_byte
.wm_no_gpu:
    adr x0, .wm_s_org
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_ORG]
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wm_s_req
    bl sys.out_cstr

    // Aggregate requires across all emitted regions
    mov x26, 0
    mov x27, 0                          // emitted_feats
    ldr x10, [x28, sapphire.ST_REG_LEN]
.wm_rf_lp:
    cmp x26, x10
    b.ge .wm_rf_done
    mov x0, x26
    bl core.reg_ptr
    ldr x1, [x0, sapphire.RG_EMITTED]
    cbz x1, .wm_rf_nx
    ldr x2, [x0, sapphire.RG_REQS]
    orr x27, x27, x2
.wm_rf_nx:
    add x26, x26, 1
    ldr x10, [x28, sapphire.ST_REG_LEN]
    b .wm_rf_lp
.wm_rf_done:
    mov x0, x27
    bl out_cpu_features

    adr x0, .wm_s_tot
    bl sys.out_cstr
    mov x0, x20
    bl sys.out_dec
    adr x0, .wm_s_acc
    bl sys.out_cstr
    add x0, x21, x22
    add x0, x0, x23
    add x0, x0, x24
    add x0, x0, x25
    bl sys.out_dec
    adr x0, .wm_s_bk1
    bl sys.out_cstr
    mov x0, x21
    bl sys.out_dec
    adr x0, .wm_s_bk2
    bl sys.out_cstr
    mov x0, x22
    bl sys.out_dec
    adr x0, .wm_s_bk3
    bl sys.out_cstr
    mov x0, x23
    bl sys.out_dec
    adr x0, .wm_s_bk4
    bl sys.out_cstr
    mov x0, x24
    bl sys.out_dec
    adr x0, .wm_s_bk5
    bl sys.out_cstr
    mov x0, x25
    bl sys.out_dec

    ldr x1, [x28, sapphire.ST_GC_ENABLED]
    cbz x1, .wm_no_gc
    adr x0, .wm_s_gc1
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_GC_KEPT]
    bl sys.out_dec
    mov w0, '/'
    bl sys.out_push_byte
    ldr x0, [x28, sapphire.ST_GC_KEPT]
    ldr x1, [x28, sapphire.ST_GC_PRUNED]
    add x0, x0, x1
    bl sys.out_dec
    adr x0, .wm_s_gc2
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_GC_PRUNED]
    bl sys.out_dec
    adr x0, .wm_s_gc3
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_GC_STMTS_RM]
    bl sys.out_dec
    adr x0, .wm_s_gc4
    bl sys.out_cstr
.wm_no_gc:

    // ## Modules & Regions
    adr x0, .wm_s_mods
    bl sys.out_cstr
    mov x21, 0                          // mod_idx
    ldr x22, [x28, sapphire.ST_MOD_LEN]
.wm_mod_lp:
    cmp x21, x22
    b.ge .wm_syms
    // Sum bytes for mod x21
    mov x23, 0                          // mbytes
    mov x24, 0
    ldr x25, [x28, sapphire.ST_STMT_LEN]
.wm_mb_lp:
    cmp x24, x25
    b.ge .wm_mb_done
    mov x0, x24
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_MOD]
    cmp x1, x21
    b.ne .wm_mb_nx
    ldr x2, [x0, sapphire.SN_SIZE_B]
    add x23, x23, x2
.wm_mb_nx:
    add x24, x24, 1
    b .wm_mb_lp
.wm_mb_done:
    adr x0, .wm_s_mod
    bl sys.out_cstr
    mov x0, x21
    bl core.mod_ptr
    mov x26, x0
    ldr x0, [x26, sapphire.MOD_NAME]
    bl sys.out_cstr
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    mov x0, x23
    bl sys.out_dec
    adr x0, .wm_s_bop
    bl sys.out_cstr
    ldr x0, [x26, sapphire.MOD_PATH]
    bl debug_info.map_path
    bl sys.out_cstr
    adr x0, .wm_s_cln
    bl sys.out_cstr

    // Regions belonging to mod x21
    mov x24, 0
    ldr x25, [x28, sapphire.ST_REG_LEN]
.wm_reg_lp:
    cmp x24, x25
    b.ge .wm_mod_nx
    mov x0, x24
    bl core.reg_ptr
    mov x26, x0
    ldr x1, [x26, sapphire.RG_MOD]
    cmp x1, x21
    b.ne .wm_reg_nx
    // Sum bytes for region x24 (address-only regions use their reservation cursor).
    mov x23, 0
    ldr x1, [x26, sapphire.RG_ATTRS]
    tst x1, sapphire.REG_ATTR_ADDRESS
    b.eq .wm_rb_init
    ldr x23, [x26, sapphire.RG_DATA_LEN]
    b .wm_rb_done
.wm_rb_init:
    mov x27, 0
    ldr x10, [x28, sapphire.ST_STMT_LEN]
.wm_rb_lp:
    cmp x27, x10
    b.ge .wm_rb_done
    mov x0, x27
    bl core.stmt_ptr
    ldr x1, [x0, sapphire.SN_SRC_REG]
    cmp x1, x24
    b.ne .wm_rb_nx
    ldr x2, [x0, sapphire.SN_SIZE_B]
    add x23, x23, x2
.wm_rb_nx:
    add x27, x27, 1
    ldr x10, [x28, sapphire.ST_STMT_LEN]
    b .wm_rb_lp
.wm_rb_done:
    adr x0, .wm_s_reg
    bl sys.out_cstr
    ldr x0, [x26, sapphire.RG_NAME]
    bl sys.out_cstr
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    mov x0, x23
    bl sys.out_dec
    ldr x1, [x26, sapphire.RG_ATTRS]
    tst x1, sapphire.REG_ATTR_ADDRESS
    b.eq .wm_reg_emit_state
    adr x0, .wm_s_address
    b .wm_reg_ep
.wm_reg_emit_state:
    ldr x1, [x26, sapphire.RG_EMITTED]
    cbz x1, .wm_reg_unem
    adr x0, .wm_s_em
    b .wm_reg_ep
.wm_reg_unem:
    adr x0, .wm_s_unem
.wm_reg_ep:
    bl sys.out_cstr
    ldr x27, [x26, sapphire.RG_REQS]
    cbz x27, .wm_reg_nl
    adr x0, .wm_s_rreq
    bl sys.out_cstr
    mov x0, x27
    bl out_cpu_features
.wm_reg_nl:
    mov w0, '\n'
    bl sys.out_push_byte
.wm_reg_nx:
    add x24, x24, 1
    b .wm_reg_lp
.wm_mod_nx:
    add x21, x21, 1
    b .wm_mod_lp

.wm_syms:
    adr x0, .wm_s_syms
    bl sys.out_cstr
    mov x21, 0
    ldr x22, [x28, sapphire.ST_SYM_LEN]
.wm_sym_lp:
    cmp x21, x22
    b.ge .wm_write
    mov x0, x21
    bl core.sym_ptr
    mov x23, x0
    ldr x1, [x23, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_ALIAS
    b.eq .wm_sym_alias
    cmp x1, sapphire.SYM_LABEL
    b.ne .wm_sym_nx
    mov x24, x23
    b .wm_sym_emit
.wm_sym_alias:
    mov x0, x21
    bl core.resolve_alias_sym
    cmp x0, 0
    b.lt .wm_sym_nx
    bl core.sym_ptr
    mov x24, x0
    ldr x1, [x24, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_LABEL
    b.ne .wm_sym_nx
.wm_sym_emit:
    ldr x1, [x24, sapphire.SM_ADDR_DEF]
    cbz x1, .wm_sym_nx
    adr x0, .wm_s_0x
    bl sys.out_cstr
    ldr x0, [x24, sapphire.SM_ADDR]
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    ldr x0, [x23, sapphire.SM_MOD]
    bl core.mod_ptr
    ldr x0, [x0, sapphire.MOD_NAME]
    bl sys.out_cstr
    mov w0, '.'
    bl sys.out_push_byte
    ldr x0, [x23, sapphire.SM_NAME]
    bl sys.out_cstr
    mov w0, '\n'
    bl sys.out_push_byte
.wm_sym_nx:
    add x21, x21, 1
    b .wm_sym_lp

.wm_write:
    mov x0, x19
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    bl sys.write_file
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.wm_s_hdr:  byte "# Sapphire Binary Map\narch:       ", 0
.wm_s_a64:  byte "aarch64\n", 0
.wm_s_x86:  byte "x86\n", 0
.wm_s_abi:  byte "abi:        ", 0
.wm_s_pins: byte "pins:       ", 0
.wm_s_cmsp: byte ", ", 0
.wm_s_gpu:  byte "gpu:        ", 0
.wm_s_org:  byte "org:        0x", 0
.wm_s_req:  byte "\nrequires:   ", 0
.wm_s_tot:  byte "\ntotal:      ", 0
.wm_s_acc:  byte " bytes (accounted: ", 0
.wm_s_bk1:  byte " bytes)\nbreakdown:  code=", 0
.wm_s_bk2:  byte "  data=", 0
.wm_s_bk3:  byte "  fill=", 0
.wm_s_bk4:  byte "  align-pad=", 0
.wm_s_bk5:  byte "  padto-pad=", 0
.wm_s_gc1:  byte "\ngc:         kept ", 0
.wm_s_gc2:  byte " imported routines, pruned ", 0
.wm_s_gc3:  byte " (", 0
.wm_s_gc4:  byte " stmts)", 0
.wm_s_mods: byte "\n\n## Modules & Regions\n", 0
.wm_s_mod:  byte "module ", 0
.wm_s_sp2:  byte "  ", 0
.wm_s_bop:  byte " bytes  (", 0
.wm_s_cln:  byte ")\n", 0
.wm_s_reg:  byte "  region ", 0
.wm_s_em:   byte " bytes  [emitted]", 0
.wm_s_unem: byte " bytes  [unemitted]", 0
.wm_s_address: byte " bytes  [address-only]", 0
.wm_s_rreq: byte "  requires=", 0
.wm_s_syms: byte "\n## Symbols\n", 0
.wm_s_0x:   byte "0x", 0

align 4
// ---- Makefile Dependency File (`--depfile <file>`) ----
// out_dep_escaped(x0=cstr) — emits path with Make-special characters escaped
out_dep_escaped:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
.ode_lp:
    ldrb w0, [x19], 1
    cbz w0, .ode_ret
    cmp w0, ' '
    b.eq .ode_bs
    cmp w0, '#'
    b.eq .ode_bs
    cmp w0, '$'
    b.eq .ode_dlr
    bl sys.out_push_byte
    b .ode_lp
.ode_bs:
    str x0, [sp, -16]!
    mov w0, '\\'
    bl sys.out_push_byte
    ldr x0, [sp], 16
    bl sys.out_push_byte
    b .ode_lp
.ode_dlr:
    mov w0, '$'
    bl sys.out_push_byte
    mov w0, '$'
    bl sys.out_push_byte
    b .ode_lp
.ode_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// write_depfile(x0=dep_path, x1=out_path) -> x0=0 on success, -1 on error
write_depfile:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]

    mov x19, x0                         // dep_path
    mov x20, x1                         // out_path
    str xzr, [x28, sapphire.ST_OUT_LEN]   // reuse ST_OUT_BUF for depfile text

    // Emit "<out_path>:"
    mov x0, x20
    bl out_dep_escaped
    mov w0, ':'
    bl sys.out_push_byte

    // Emit " <dep>" for each recorded input file
    ldr x21, [x28, sapphire.ST_DEP_LIST]
    ldr x22, [x28, sapphire.ST_DEP_LEN]
    mov x23, 0
.wd_lp1:
    cmp x23, x22
    b.ge .wd_nl1
    mov w0, ' '
    bl sys.out_push_byte
    ldr x0, [x21, x23, lsl 3]
    bl out_dep_escaped
    add x23, x23, 1
    b .wd_lp1
.wd_nl1:
    mov w0, '\n'
    bl sys.out_push_byte

    // Emit empty phony rules "<dep>:\n" (like gcc -MP) so deleted/renamed deps don't break make
    mov x23, 0
.wd_lp2:
    cmp x23, x22
    b.ge .wd_write
    ldr x0, [x21, x23, lsl 3]
    bl out_dep_escaped
    mov w0, ':'
    bl sys.out_push_byte
    mov w0, '\n'
    bl sys.out_push_byte
    add x23, x23, 1
    b .wd_lp2

.wd_write:
    mov x0, x19
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    bl sys.write_file

    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
// ---- Expanded Assembly Listing (`--list <file>`) ----
// out_origin(x0=mod_idx, x1=reg_idx) — emits "<mod>" or "<mod>.<reg>"
out_origin:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl core.mod_ptr
    ldr x0, [x0, sapphire.MOD_NAME]
    bl sys.out_cstr
    cmp x20, 0
    b.lt .oo_ret
    mov w0, '.'
    bl sys.out_push_byte
    mov x0, x20
    bl core.reg_ptr
    ldr x0, [x0, sapphire.RG_NAME]
    bl sys.out_cstr
.oo_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// out_src_line(x0=mod_idx, x1=line_num, x2=file_path) — emits "; <file>:<line> | <src>\n" if found
out_src_line:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1                 // target line (1-based)
    mov x21, x2                 // file_path
    cmp x20, 0
    b.le .osl_ret
    cmp x19, 0
    b.lt .osl_ret
    ldr x3, [x28, sapphire.ST_MOD_LEN]
    cmp x19, x3
    b.ge .osl_ret
    bl core.mod_ptr
    ldr x22, [x0, sapphire.MOD_SRC]
    cbz x22, .osl_ret
    // Advance x22 to line x20
    mov x4, 1
.osl_find:
    cmp x4, x20
    b.eq .osl_found
    ldrb w5, [x22]
    cbz w5, .osl_ret
    add x22, x22, 1
    cmp w5, '\n'
    b.ne .osl_find
    add x4, x4, 1
    b .osl_find
.osl_found:
    // Measure line length up to \r, \n, or NUL (cap 255)
    mov x4, 0
.osl_len:
    cmp x4, 255
    b.ge .osl_emit
    ldrb w5, [x22, x4]
    cbz w5, .osl_emit
    cmp w5, '\n'
    b.eq .osl_emit
    cmp w5, '\r'
    b.eq .osl_emit
    add x4, x4, 1
    b .osl_len
.osl_emit:
    str x4, [sp, 48]
    adr x0, .osl_pfx
    bl sys.out_cstr
    mov x0, x21
    bl debug_info.map_path
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    mov x0, x20
    bl sys.out_dec
    adr x0, .osl_bar
    bl sys.out_cstr
    mov x0, x22
    ldr x1, [sp, 48]
    bl sys.out_bytes
    mov w0, '\n'
    bl sys.out_push_byte
.osl_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.osl_pfx: byte "; ", 0
.osl_bar: byte " | ", 0

align 4
// out_pad_to(x0=col_start_out_len, x1=target_width)
out_pad_to:
    stp x29, x30, [sp, -16]!
    ldr x2, [x28, sapphire.ST_OUT_LEN]
    sub x2, x2, x0
    cmp x2, x1
    b.ge .opt_ret
    sub x1, x1, x2
    mov w0, ' '
    bl sys.out_fill
.opt_ret:
    ldp x29, x30, [sp], 16
    ret

// we_emit_one_stmt(x0=Stmt*, x1=data_buf, x2=data_len, x3=base_org)
we_emit_one_stmt:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // Stmt*
    mov x20, x1                 // data_buf
    mov x21, x2                 // data_len
    mov x22, x3                 // base_org
    ldr x4, [x19, sapphire.SN_SUGAR]
    cbz x4, .weo_ret
    ldr x5, [x19, sapphire.SN_KIND]
    cbz x5, .weo_lbl            // STMT_LABEL (0)
    cmp x5, sapphire.STMT_INSN
    b.ne .weo_ret
    ldr x23, [x19, sapphire.SN_SIZE_B]
    cbz x23, .weo_ret
    cbz x20, .weo_ret
    ldr x24, [x19, sapphire.SN_OFFSET]
    add x8, x24, x23
    cmp x8, x21
    b.hi .weo_ret
    ldr x9, [x28, sapphire.ST_ARCH]
    cmp x9, sapphire.ARCH_AARCH64
    b.ne .weo_go
    cmp x23, 4
    b.ne .weo_ret
.weo_go:
    mov w0, '\t'
    bl sys.out_push_byte
    ldr x25, [x28, sapphire.ST_OUT_LEN]       // col_start
    add x26, x22, x24                       // addr
    ldr x9, [x28, sapphire.ST_ARCH]
    cmp x9, sapphire.ARCH_AARCH64
    b.eq .weo_a64
    add x0, x20, x24
    mov x1, x23
    mov x2, x26
    ldr x3, [x19, sapphire.SN_BITS]
    bl x86_dis.disasm_one
    b .weo_pad
.weo_a64:
    ldr w0, [x20, x24]
    mov x1, x26
    bl a64_dis.disasm_one
.weo_pad:
    mov x0, x25
    mov x1, 28
    bl out_pad_to
    adr x0, .we_cmt
    bl sys.out_cstr
    ldr x0, [x19, sapphire.SN_FILE]
    adr x1, .we_mem
    cbnz x0, .weo_hf
    mov x0, x1
    b .weo_pf
.weo_hf:
    bl debug_info.map_path
.weo_pf:
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x19, sapphire.SN_LINE]
    bl sys.out_dec
    mov w0, '\n'
    bl sys.out_push_byte
    b .weo_ret
.weo_lbl:
    adr x0, .we_lpfx
    bl sys.out_cstr
    ldr x0, [x19, sapphire.SN_ARG1]
    bl sys.out_dec
    adr x0, .we_lsfx
    bl sys.out_cstr
.weo_ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.we_cmt:  byte " // ", 0
.we_mem:  byte "<mem>", 0
.we_lpfx: byte ".L", 0
.we_lsfx: byte ":\n", 0
align 4

// write_expand_stdout()
// Prints all sugar/mechanical expanded labels & concrete instructions (`--expand`) to stdout.
// Supports both flat binary (`raw`) and relocatable ELF64 object (`elf64-obj`) modes.
// Preserves ST_OUT_BUF bytes & ST_OUT_LEN so subsequent --list / --map work identically.
write_expand_stdout:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // [sp, 88]=bin_copy_ptr, [sp, 96]=bin_len
    ldp x19, x20, [x28, sapphire.ST_OUT_BUF]  // x19=out_buf, x20=bin_len
    str x20, [sp, 96]

    // Snapshot binary bytes into arena before reusing ST_OUT_BUF for stdout text
    mov x0, x20
    bl sys.alloc
    str x0, [sp, 88]
    mov x1, x19
    mov x2, x20
    mov x3, x0
.we_cp8:
    cmp x2, 8
    b.lo .we_cp1
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    b .we_cp8
.we_cp1:
    cbz x2, .we_cp_done
    ldrb w4, [x1], 1
    strb w4, [x3], 1
    sub x2, x2, 1
    b .we_cp1
.we_cp_done:
    str xzr, [x28, sapphire.ST_OUT_LEN]

    ldr x8, [x28, sapphire.ST_OUT_FMT]
    cmp x8, sapphire.FMT_ELF64_OBJ
    b.eq .we_obj

    // Flat binary mode: walk ST_STMTS[0..ST_STMT_LEN)
    mov x22, 0
    ldr x23, [x28, sapphire.ST_STMT_LEN]
.we_lp:
    cmp x22, x23
    b.ge .we_flush
    mov x0, x22
    bl core.stmt_ptr
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    ldr x3, [x28, sapphire.ST_ORG]
    bl we_emit_one_stmt
    add x22, x22, 1
    b .we_lp

    // ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN)
.we_obj:
    mov x22, 0
    ldr x23, [x28, sapphire.ST_REG_LEN]
.we_rlp:
    cmp x22, x23
    b.ge .we_flush
    mov x0, x22
    bl core.reg_ptr
    mov x24, x0
    ldr x4, [x24, sapphire.RG_EMITTED]
    cbz x4, .we_rnx
    ldr x25, [x24, sapphire.RG_STMTS]
    ldr x26, [x24, sapphire.RG_STMT_LEN]
    mov x27, 0
.we_rslp:
    cmp x27, x26
    b.ge .we_rnx
    mov x1, sapphire.SN_SIZE
    madd x0, x27, x1, x25
    ldr x1, [x24, sapphire.RG_DATA_BUF]
    ldr x2, [x24, sapphire.RG_DATA_LEN]
    mov x3, 0
    bl we_emit_one_stmt
    add x27, x27, 1
    b .we_rslp
.we_rnx:
    add x22, x22, 1
    b .we_rlp

.we_flush:
    mov x0, 1                               // stdout
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    cbz x2, .we_restore
    bl sys.write_fd
.we_restore:
    // Restore original binary bytes into ST_OUT_BUF & ST_OUT_LEN for --list / --map
    ldr x1, [sp, 88]                        // bin_copy
    ldr x2, [sp, 96]                        // bin_len
    ldr x3, [x28, sapphire.ST_OUT_BUF]
    str x2, [x28, sapphire.ST_OUT_LEN]
.we_rcp8:
    cmp x2, 8
    b.lo .we_rcp1
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    b .we_rcp8
.we_rcp1:
    cbz x2, .we_ret
    ldrb w4, [x1], 1
    strb w4, [x3], 1
    sub x2, x2, 1
    b .we_rcp1
.we_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret
align 4

// write_list_file(x0=list_path) -> x0=0 on success, -1 on error
// Preserves ST_OUT_LEN = bin_len on return so subsequent --map sees exact binary size.
write_list_file:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Local stack slots:
    // [sp, 88]=list_path, [sp, 96]=bin_copy_ptr, [sp, 104]=bin_len
    // [sp, 112]=last_reg, [sp, 120]=last_file, [sp, 128]=last_line, [sp, 136]=last_mod
    str x0, [sp, 88]
    ldp x19, x20, [x28, sapphire.ST_OUT_BUF]  // x19=out_buf, x20=bin_len
    str x20, [sp, 104]

    // Copy binary bytes into arena before reusing ST_OUT_BUF
    mov x0, x20
    bl sys.alloc
    str x0, [sp, 96]
    mov x1, x19
    mov x2, x20
    mov x3, x0
.wl_cpy:
    cmp x2, 8
    b.lo .wl_cpy1
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    b .wl_cpy
.wl_cpy1:
    cbz x2, .wl_cpy_done
    ldrb w4, [x1], 1
    strb w4, [x3], 1
    sub x2, x2, 1
    b .wl_cpy1
.wl_cpy_done:
    str xzr, [x28, sapphire.ST_OUT_LEN]

    // Header
    adr x0, .wl_hdr1
    bl sys.out_cstr
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
    b.eq .wl_ha64
    adr x0, .wl_x86
    b .wl_harch
.wl_ha64:
    adr x0, .wl_a64
.wl_harch:
    bl sys.out_cstr
    adr x0, .wl_hdr2
    bl sys.out_cstr
    ldr x0, [x28, sapphire.ST_ORG]
    bl sys.out_hex_raw
    adr x0, .wl_hdr3
    bl sys.out_cstr
    ldr x0, [sp, 104]
    bl sys.out_dec
    adr x0, .wl_hdr4
    bl sys.out_cstr

    mov x4, -2
    str x4, [sp, 112]           // last_reg = -2
    str xzr, [sp, 120]          // last_file = NULL
    mov x4, -1
    str x4, [sp, 128]           // last_line = -1
    str x4, [sp, 136]           // last_mod = -1

    mov x19, 0                  // i = 0
    ldr x20, [x28, sapphire.ST_STMT_LEN]
.wl_lp:
    cmp x19, x20
    b.ge .wl_finish
    mov x0, x19
    bl core.stmt_ptr
    mov x21, x0                 // Stmt* st
    ldr x22, [x21, sapphire.SN_KIND]
    cmp x22, sapphire.STMT_ANCHOR
    b.eq .wl_nx

    // Check region transition
    ldr x23, [x21, sapphire.SN_SRC_REG]
    ldr x4, [sp, 112]
    cmp x23, x4
    b.eq .wl_chk_src
    cmp x23, 0
    b.lt .wl_reg_end
    adr x0, .wl_remit
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_MOD]
    mov x1, x23
    bl out_origin
    adr x0, .wl_sp_lp
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_MOD]
    bl core.mod_ptr
    ldr x0, [x0, sapphire.MOD_PATH]
    bl debug_info.map_path
    bl sys.out_cstr
    adr x0, .wl_rend2
    bl sys.out_cstr
    b .wl_reg_upd
.wl_reg_end:
    cmp x4, 0
    b.lt .wl_reg_upd
    adr x0, .wl_regend
    bl sys.out_cstr
.wl_reg_upd:
    str x23, [sp, 112]
    mov x4, -1
    str x4, [sp, 128]

.wl_chk_src:
    ldr x24, [x21, sapphire.SN_FILE]
    cbz x24, .wl_stmt
    ldr x25, [x21, sapphire.SN_LINE]
    ldr x26, [x21, sapphire.SN_MOD]
    ldr x4, [sp, 120]
    cmp x24, x4
    b.ne .wl_emit_src
    ldr x4, [sp, 128]
    cmp x25, x4
    b.ne .wl_emit_src
    ldr x4, [sp, 136]
    cmp x26, x4
    b.eq .wl_stmt
.wl_emit_src:
    mov x0, x26
    mov x1, x25
    mov x2, x24
    bl out_src_line
    str x24, [sp, 120]
    str x25, [sp, 128]
    str x26, [sp, 136]

.wl_stmt:
    ldr x24, [x28, sapphire.ST_ORG]
    ldr x25, [x21, sapphire.SN_OFFSET]
    add x24, x24, x25           // addr = org + st->offset

    cmp x22, sapphire.STMT_LABEL
    b.eq .wl_label
    cmp x22, sapphire.STMT_INSN
    b.eq .wl_insn
    cmp x22, sapphire.STMT_DATA
    b.eq .wl_data
    // STMT_FILL / STMT_ALIGN / STMT_PADTO
    mov x0, x24
    mov x1, 16
    bl sys.out_hex_pad
    mov w0, ' '
    mov x1, 28
    bl sys.out_fill
    cmp x22, sapphire.STMT_FILL
    b.eq .wl_pf
    cmp x22, sapphire.STMT_ALIGN
    b.eq .wl_pa
    adr x0, .wl_s_padto
    b .wl_pp
.wl_pf:
    adr x0, .wl_s_fill
    b .wl_pp
.wl_pa:
    adr x0, .wl_s_align
.wl_pp:
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_SIZE_B]
    bl sys.out_dec
    adr x0, .wl_s_bhex
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_ARG2]
    and x0, x0, 0xff
    mov x1, 2
    bl sys.out_hex_pad
    adr x0, .wl_s_padt
    bl sys.out_cstr
    b .wl_trail_loc

.wl_label:
    mov x0, x24
    mov x1, 16
    bl sys.out_hex_pad
    mov w0, ' '
    mov x1, 28
    bl sys.out_fill
    ldr x0, [x21, sapphire.SN_ARG1]
    bl core.sym_ptr
    mov x26, x0
    ldr x4, [x26, sapphire.SM_KIND]
    cmp x4, sapphire.SYM_PRIVATE_LABEL
    b.eq .wl_priv_lbl
    ldr x0, [x26, sapphire.SM_NAME]
    bl sys.out_cstr
    adr x0, .wl_s_lcol
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_MOD]
    ldr x1, [x21, sapphire.SN_SRC_REG]
    bl out_origin
    mov w0, '\n'
    bl sys.out_push_byte
    b .wl_nx
.wl_priv_lbl:
    adr x0, .wl_s_dotL
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_ARG1]
    bl sys.out_dec
    adr x0, .wl_s_lext
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_MOD]
    ldr x1, [x21, sapphire.SN_SRC_REG]
    bl out_origin
    mov w0, '\n'
    bl sys.out_push_byte
    b .wl_nx

.wl_insn:
    mov x0, x24
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wl_sp2
    bl sys.out_cstr
    ldr x26, [x28, sapphire.ST_OUT_LEN]   // hex_col_start
    ldr x27, [x21, sapphire.SN_SIZE_B]    // sz
    mov x4, 10
    cmp x27, x4
    csel x4, x27, x4, le                // show = min(sz, 10)
    mov x5, 0
    ldr x6, [sp, 96]                    // bin_copy_ptr
    ldr x7, [sp, 104]                   // bin_len
.wl_ih_lp:
    cmp x5, x4
    b.ge .wl_ih_dot
    add x8, x25, x5
    cmp x8, x7
    b.ge .wl_ih_dot
    stp x4, x5, [sp, -16]!
    ldrb w0, [x6, x8]
    mov x1, 2
    bl sys.out_hex_pad
    mov w0, ' '
    bl sys.out_push_byte
    ldp x4, x5, [sp], 16
    ldr x6, [sp, 96]
    ldr x7, [sp, 104]
    add x5, x5, 1
    b .wl_ih_lp
.wl_ih_dot:
    cmp x27, 10
    b.le .wl_ih_pad
    adr x0, .wl_dots
    bl sys.out_cstr
.wl_ih_pad:
    mov x0, x26
    mov x1, 26
    bl out_pad_to
    ldr x26, [x28, sapphire.ST_OUT_LEN]   // dis_col_start
    ldr x4, [x28, sapphire.ST_ARCH]
    ldr x6, [sp, 96]
    ldr x7, [sp, 104]
    add x8, x25, x27
    cmp x8, x7
    b.hi .wl_dis_inv
    cmp x4, sapphire.ARCH_AARCH64
    b.eq .wl_dis_a64
    add x0, x6, x25
    mov x1, x27
    mov x2, x24
    ldr x3, [x21, sapphire.SN_BITS]
    bl x86_dis.disasm_one
    b .wl_dis_pad
.wl_dis_a64:
    cmp x27, 4
    b.ne .wl_dis_inv
    ldr w0, [x6, x25]
    mov x1, x24
    bl a64_dis.disasm_one
    b .wl_dis_pad
.wl_dis_inv:
    adr x0, .wl_inv
    bl sys.out_cstr
.wl_dis_pad:
    mov x0, x26
    mov x1, 33
    bl out_pad_to
    ldr x4, [x21, sapphire.SN_SUGAR]
    cbnz x4, .wl_tag_ext
    adr x0, .wl_s_raw
    b .wl_tag_p
.wl_tag_ext:
    adr x0, .wl_s_ext
.wl_tag_p:
    bl sys.out_cstr
    b .wl_trail_loc

.wl_data:
    mov x0, x24
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wl_sp2
    bl sys.out_cstr
    ldr x26, [x28, sapphire.ST_OUT_LEN]
    ldr x27, [x21, sapphire.SN_SIZE_B]
    mov x4, 8
    cmp x27, x4
    csel x4, x27, x4, le
    mov x5, 0
    ldr x6, [sp, 96]
    ldr x7, [sp, 104]
.wl_dh_lp:
    cmp x5, x4
    b.ge .wl_dh_dot
    add x8, x25, x5
    cmp x8, x7
    b.ge .wl_dh_dot
    stp x4, x5, [sp, -16]!
    ldrb w0, [x6, x8]
    mov x1, 2
    bl sys.out_hex_pad
    mov w0, ' '
    bl sys.out_push_byte
    ldp x4, x5, [sp], 16
    ldr x6, [sp, 96]
    ldr x7, [sp, 104]
    add x5, x5, 1
    b .wl_dh_lp
.wl_dh_dot:
    cmp x27, 8
    b.le .wl_dh_pad
    adr x0, .wl_dots
    bl sys.out_cstr
.wl_dh_pad:
    mov x0, x26
    mov x1, 26
    bl out_pad_to
    ldr x4, [x21, sapphire.SN_ARG1]
    cmp x4, 1
    b.eq .wl_dw1
    cmp x4, 2
    b.eq .wl_dw2
    cmp x4, 4
    b.eq .wl_dw4
    adr x0, .wl_s_qword
    b .wl_dwp
.wl_dw1: adr x0, .wl_s_byte
    b .wl_dwp
.wl_dw2: adr x0, .wl_s_word
    b .wl_dwp
.wl_dw4: adr x0, .wl_s_dword
.wl_dwp:
    bl sys.out_cstr
    mov x0, x27
    bl sys.out_dec
    adr x0, .wl_s_dat
    bl sys.out_cstr

.wl_trail_loc:
    ldr x0, [x21, sapphire.SN_MOD]
    ldr x1, [x21, sapphire.SN_SRC_REG]
    bl out_origin
    adr x0, .wl_sp_lp
    bl sys.out_cstr
    ldr x0, [x21, sapphire.SN_FILE]
    cbnz x0, .wl_tl_m
    adr x0, .wl_s_mem
    b .wl_tl_f
.wl_tl_m:
    bl debug_info.map_path
.wl_tl_f:
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x21, sapphire.SN_LINE]
    bl sys.out_dec
    adr x0, .wl_s_rpn
    bl sys.out_cstr

.wl_nx:
    add x19, x19, 1
    b .wl_lp

.wl_finish:
    ldr x0, [sp, 88]
    ldp x1, x2, [x28, sapphire.ST_OUT_BUF]
    bl sys.write_file
    // Restore ST_OUT_LEN = bin_len so --map sees exact binary byte count
    ldr x1, [sp, 104]
    str x1, [x28, sapphire.ST_OUT_LEN]
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

.wl_hdr1:    byte "; Sapphire Expanded Assembly Listing (arch=", 0
.wl_a64:     byte "aarch64", 0
.wl_x86:     byte "x86", 0
.wl_hdr2:    byte ", org=0x", 0
.wl_hdr3:    byte ", size=", 0
.wl_hdr4:    byte " bytes)\n", 0
.wl_remit:   byte "\n; === emit ", 0
.wl_sp_lp:   byte " (", 0
.wl_rend2:   byte ") ===\n", 0
.wl_regend:  byte "; === end region ===\n", 0
.wl_sp2:     byte "  ", 0
.wl_dots:    byte "...", 0
.wl_inv:     byte "<invalid>", 0
.wl_s_lcol:  byte ":  ; ", 0
.wl_s_dotL:  byte ".L", 0
.wl_s_lext:  byte ":  ; [ext] ", 0
.wl_s_raw:   byte "; [raw] ", 0
.wl_s_ext:   byte "; [ext] ", 0
.wl_s_byte:  byte "byte     (", 0
.wl_s_word:  byte "word     (", 0
.wl_s_dword: byte "dword    (", 0
.wl_s_qword: byte "qword    (", 0
.wl_s_dat:   byte " bytes)  ; [data] ", 0
.wl_s_fill:  byte "fill       ", 0
.wl_s_align: byte "align      ", 0
.wl_s_padto: byte "padto      ", 0
.wl_s_bhex:  byte " bytes (0x", 0
.wl_s_padt:  byte ")  ; [pad] ", 0
.wl_s_mem:   byte "<mem>", 0
.wl_s_rpn:   byte ")\n", 0

