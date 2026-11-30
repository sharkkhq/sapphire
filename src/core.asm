// Module manager, symbol table, directive/statement parser, layout & relaxation engine

MOD_MAX     = 256
SYM_MAX     = 16384
STMT_MAX    = 131072
REG_MAX     = 512
SYM_HT_CAP  = 32768
SYM_HT_MASK = 32767

align 4
// fatal_limit(x0=msg_cstr) — abort with diagnostic on fixed-table overflow
fatal_limit:
    mov x1, x0
    mov x0, 2
    bl sys.write_cstr
    mov x0, 2
    b sys.exit
s_lim_mod_max:  byte "fatal: module table capacity exceeded\n", 0
s_lim_sym_max:  byte "fatal: symbol table capacity exceeded\n", 0
s_lim_stmt_max: byte "fatal: statement table capacity exceeded\n", 0
s_lim_reg_max:  byte "fatal: region table capacity exceeded\n", 0

contract mod_ptr
    inputs    x0, x28
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end
contract sym_ptr
    inputs    x0, x28
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end
contract stmt_ptr
    inputs    x0, x28
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end
contract reg_ptr
    inputs    x0, x28
    outputs   x0
    clobbers  x1, x2
    stack_max 0
    stack_net 0
end
contract find_ordinary_sym
    inputs    x0, x1, x28
    outputs   x0
    clobbers  x2..x6, x8..x15, flags
    stack_max 0
    stack_net 0
end
contract find_local_sym
    inputs    x0, x1, x28
    outputs   x0
    clobbers  x2..x6, x8..x15, flags
    stack_max 0
    stack_net 0
end

align 4
// ---- Array pointer helpers ----
mod_ptr:
    ldr x1, [x28, kyogre.ST_MODS]
    mov x2, kyogre.MOD_SIZE
    madd x0, x0, x2, x1
    ret

sym_ptr:
    ldr x1, [x28, kyogre.ST_SYMS]
    mov x2, kyogre.SM_SIZE
    madd x0, x0, x2, x1
    ret

stmt_ptr:
    ldr x1, [x28, kyogre.ST_STMTS]
    mov x2, kyogre.SN_SIZE
    madd x0, x0, x2, x1
    ret

reg_ptr:
    ldr x1, [x28, kyogre.ST_REGIONS]
    mov x2, kyogre.RG_SIZE
    madd x0, x0, x2, x1
    ret

cur_stmt_count:
    ldr x1, [x28, kyogre.ST_ACT_REG]
    cmp x1, 0
    b.lt .csc_main
    mov x0, x1
    ldr x2, [x28, kyogre.ST_REGIONS]
    mov x3, kyogre.RG_SIZE
    madd x0, x0, x3, x2
    ldr x0, [x0, kyogre.RG_STMT_LEN]
    ret
.csc_main:
    ldr x0, [x28, kyogre.ST_STMT_LEN]
    ret

// cur_stmt_ptr(x0=idx) -> x0=Stmt* in active region or main ST_STMTS
cur_stmt_ptr:
    ldr x1, [x28, kyogre.ST_ACT_REG]
    cmp x1, 0
    b.lt stmt_ptr
    ldr x2, [x28, kyogre.ST_REGIONS]
    mov x3, kyogre.RG_SIZE
    madd x2, x1, x3, x2
    ldr x1, [x2, kyogre.RG_STMTS]
    mov x2, kyogre.SN_SIZE
    madd x0, x0, x2, x1
    ret

mark_org_blocked:
    ldr x6, [x28, kyogre.ST_ACT_REG]
    cmp x6, 0
    b.ge .mob_skip
    mov x6, 1
    str x6, [x28, kyogre.ST_ORG_BLOCKED]
.mob_skip:
    ret

// emit_obj_reloc(x0=offset, x1=r_type, x2=sym_idx, x3=addend)
emit_obj_reloc:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .eor_ret
    ldr x5, [x28, kyogre.ST_EMIT_REG]
    cmp x5, 0
    b.lt .eor_ret
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x5
    bl reg_ptr
    mov x6, x0                  // RegRec*
    ldr x7, [x6, kyogre.RG_RELOCS]
    cbnz x7, .eor_have
    str x6, [sp, -16]!
    mov x0, 16384 * kyogre.OR_SIZE
    bl sys.alloc
    mov x7, x0
    ldr x6, [sp], 16
    str x7, [x6, kyogre.RG_RELOCS]
.eor_have:
    ldr x8, [x6, kyogre.RG_RELOC_LEN]
    add x9, x8, 1
    str x9, [x6, kyogre.RG_RELOC_LEN]
    mov x9, kyogre.OR_SIZE
    madd x7, x8, x9, x7
    str x19, [x7, kyogre.OR_OFFSET]
    str x20, [x7, kyogre.OR_TYPE]
    str x21, [x7, kyogre.OR_SYM]
    str x22, [x7, kyogre.OR_ADDEND]
.eor_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// symbol_needs_reloc(x0=sym_idx, x1=is_pc_rel) -> x0=1/0
symbol_needs_reloc:
    ldr x2, [x28, kyogre.ST_OUT_FMT]
    cmp x2, kyogre.FMT_ELF64_OBJ
    b.ne .snr_no
    cmp x0, 0
    b.lt .snr_no
    ldr x2, [x28, kyogre.ST_SYM_LEN]
    cmp x0, x2
    b.ge .snr_no
    ldr x2, [x28, kyogre.ST_SYMS]
    mov x3, kyogre.SM_SIZE
    madd x2, x0, x3, x2         // Symbol*
    ldr x3, [x2, kyogre.SM_KIND]
    cmp x3, kyogre.SYM_EXTERN
    b.eq .snr_yes
    cbz x1, .snr_yes            // !is_pc_rel -> always needs reloc
    ldr x3, [x2, kyogre.SM_REG_IDX]
    ldr x4, [x28, kyogre.ST_EMIT_REG]
    cmp x3, x4
    b.ne .snr_yes
    ldr x3, [x2, kyogre.SM_OBJ_META]
    tbz x3, 0, .snr_no          // not exported
    tbnz x3, 3, .snr_no         // hidden visibility -> no interposition
.snr_yes:
    mov x0, 1
    ret
.snr_no:
    mov x0, 0
    ret

// ---- Reserved name checks ----
// is_directive(x0=name) -> x0=1/0
is_directive:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    do
        let name @ x19, tbl @ x20, entry @ x1, res @ x0
        name = res
        adr x20, .dir_tbl
        entry = mem64[tbl]
        if entry ~= 0 then
            repeat
                res = name
                bl sys.strcaseeq
                if res ~= 0 then
                    mov x0, 1
                    goto .ret
                end
                tbl = tbl + 8
                entry = mem64[tbl]
            until entry == 0
        end
        mov x0, 0
    .ret:
    end
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.d_bits:    byte "bits", 0
.d_org:     byte "org", 0
.d_byte:    byte "byte", 0
.d_cstr:    byte "cstr", 0
.d_word:    byte "word", 0
.d_dword:   byte "dword", 0
.d_qword:   byte "qword", 0
.d_f32:     byte "f32", 0
.d_f64:     byte "f64", 0
.d_fill:       byte "fill", 0
.d_align:      byte "align", 0
.d_padto:      byte "padto", 0
.d_reserve:    byte "reserve", 0
.d_include:    byte "include", 0
.d_import:     byte "import", 0
.d_region:     byte "region", 0
.d_emit:       byte "emit", 0
.d_struct:     byte "struct", 0
.d_enum:       byte "enum", 0
.d_assert:     byte "assert", 0
.d_contract:   byte "contract", 0
.d_frame:      byte "frame", 0
.d_shader:     byte "shader", 0
.d_if_arch:    byte "if_arch", 0
.d_eif_arch:   byte "elseif_arch", 0
.d_if_abi:     byte "if_abi", 0
.d_eif_abi:    byte "elseif_abi", 0
.d_if_const:   byte "if_const", 0
.d_eif_const:  byte "elseif_const", 0
.d_export:     byte "export", 0
.d_extern:     byte "extern", 0
.d_alias:      byte "alias", 0
.d_dll_imp:    byte "dll_import", 0
align 8
.dir_tbl:
    qword .d_bits, .d_org, .d_byte, .d_cstr, .d_word, .d_dword
    qword .d_qword, .d_f32, .d_f64, .d_fill, .d_align, .d_padto, .d_reserve, .d_include
    qword .d_import, .d_region, .d_emit
    qword .d_struct, .d_enum, .d_assert, .d_contract, .d_frame, .d_shader
    qword .d_if_arch, .d_eif_arch, .d_if_abi, .d_eif_abi, .d_if_const, .d_eif_const
    qword .d_export, .d_extern, .d_alias, .d_dll_imp, 0

align 4
// is_reserved(x0=name) -> x0=1/0
is_reserved:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl is_directive
    cbnz x0, .ret
    mov x0, x19
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.eq .a64
    bl x86_enc.is_reg
    b .ret
.a64:
    bl a64_enc.is_reg
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// ---- Lookup helpers ----
// find_mod_by_name(x0=name) -> x0=idx or -1
find_mod_by_name:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    do
        let name @ x19, idx @ x20, rem @ x21, res @ x0
        name = res
        mov x20, 0
        ldr x21, [x28, kyogre.ST_MOD_LEN]
        if rem ~= 0 then
            repeat
                res = idx
                bl mod_ptr
                ldr x1, [x0, kyogre.MOD_NAME]
                res = name
                bl sys.streq
                if res ~= 0 then
                    res = idx
                    goto .ret
                end
                idx = idx + 1
                rem = rem - 1
            until rem == 0
        end
        mov x0, -1
    .ret:
    end
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_ordinary_sym(x0=mod_idx, x1=name) -> x0=sym_idx or -1 (O(1) FNV-1a open-addressed leaf)
find_ordinary_sym:
    ldr x10, [x28, kyogre.ST_SYM_HT]
    ldr x11, [x28, kyogre.ST_SYMS]
    movz w13, 0x0193
    movk w13, 0x0100, lsl 16
    movz w12, 0x9dc5
    movk w12, 0x811c, lsl 16
    eor w12, w12, w0
    mul w12, w12, w13
    mov x14, x1
.h_lp:
    ldrb w15, [x14], 1
    cbz w15, .h_go
    eor w12, w12, w15
    mul w12, w12, w13
    b .h_lp
.h_go:
    and w12, w12, SYM_HT_MASK
    mov x9, kyogre.SM_SIZE
.probe:
    ldr w15, [x10, x12, lsl 2]
    cbz w15, .none
    sub x14, x15, 1
    madd x8, x14, x9, x11
    ldr x2, [x8, kyogre.SM_MOD]
    cmp x2, x0
    b.ne .nx
    ldr x3, [x8, kyogre.SM_NAME]
    mov x4, x1
.eq_lp:
    ldrb w5, [x3], 1
    ldrb w6, [x4], 1
    cmp w5, w6
    b.ne .nx
    cbnz w5, .eq_lp
    mov x0, x14
    ret
.nx:
    add w12, w12, 1
    and w12, w12, SYM_HT_MASK
    b .probe
.none:
    mov x0, -1
    ret

// find_local_sym(x0=parent_sym, x1=name) -> x0=sym_idx or -1 (O(1) FNV-1a open-addressed leaf)
find_local_sym:
    ldr x10, [x28, kyogre.ST_LOC_HT]
    ldr x11, [x28, kyogre.ST_SYMS]
    movz w13, 0x0193
    movk w13, 0x0100, lsl 16
    movz w12, 0x9dc5
    movk w12, 0x811c, lsl 16
    eor w12, w12, w0
    mul w12, w12, w13
    mov x14, x1
.h_lp:
    ldrb w15, [x14], 1
    cbz w15, .h_go
    eor w12, w12, w15
    mul w12, w12, w13
    b .h_lp
.h_go:
    and w12, w12, SYM_HT_MASK
    mov x9, kyogre.SM_SIZE
.probe:
    ldr w15, [x10, x12, lsl 2]
    cbz w15, .none
    sub x14, x15, 1
    madd x8, x14, x9, x11
    ldr x2, [x8, kyogre.SM_PARENT]
    cmp x2, x0
    b.ne .nx
    ldr x3, [x8, kyogre.SM_NAME]
    mov x4, x1
.eq_lp:
    ldrb w5, [x3], 1
    ldrb w6, [x4], 1
    cmp w5, w6
    b.ne .nx
    cbnz w5, .eq_lp
    mov x0, x14
    ret
.nx:
    add w12, w12, 1
    and w12, w12, SYM_HT_MASK
    b .probe
.none:
    mov x0, -1
    ret

// try_eval_region_param(x0=Expr*) -> normal eval result in x0..x3, x4=1 if found else 0
align 4
try_eval_region_param:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    mov x19, x0
    ldr x20, [x19, kyogre.EX_KIND]
    cmp x20, kyogre.EXPR_SYM
    b.ne .tep_none
    ldr x20, [x28, kyogre.ST_EVAL_REGION]
    cmp x20, 0
    b.lt .tep_none
    mov x0, x20
    bl reg_ptr
    mov x21, x0
    ldr x22, [x21, kyogre.RG_PARAMS]
    ldr x23, [x21, kyogre.RG_PARAM_LEN]
    mov x24, 0
.tep_find:
    cmp x24, x23
    b.ge .tep_none
    mov x0, kyogre.RP_SIZE
    madd x25, x24, x0, x22
    ldr x0, [x25, kyogre.RP_NAME]
    ldr x1, [x19, kyogre.EX_B]
    bl sys.streq
    cbnz x0, .tep_found
    add x24, x24, 1
    b .tep_find
.tep_found:
    ldr x26, [x25, kyogre.RP_EVAL]
    cbnz x26, .tep_cycle
    mov x26, 1
    str x26, [x25, kyogre.RP_EVAL]
    ldr x26, [x25, kyogre.RP_ARG]
    cbnz x26, .tep_arg
    ldr x26, [x25, kyogre.RP_DEFAULT]
    cbz x26, .tep_none
    ldr x1, [x21, kyogre.RG_MOD]
    mov x2, x20
    b .tep_eval
.tep_arg:
    ldr x1, [x25, kyogre.RP_ARG_MOD]
    ldr x2, [x25, kyogre.RP_ARG_REGION]
.tep_eval:
    ldr x3, [x25, kyogre.RP_ARG_SCOPE]
    ldr x4, [x28, kyogre.ST_CUR_MOD]
    ldr x5, [x28, kyogre.ST_CUR_SCOPE]
    ldr x6, [x28, kyogre.ST_EVAL_REGION]
    stp x4, x5, [sp, -32]!
    stp x6, x3, [sp, 16]
    str x1, [x28, kyogre.ST_CUR_MOD]
    ldr x3, [x25, kyogre.RP_ARG_SCOPE]
    str x3, [x28, kyogre.ST_CUR_SCOPE]
    str x2, [x28, kyogre.ST_EVAL_REGION]
    mov x0, x26
    bl expr.eval
    str xzr, [x25, kyogre.RP_EVAL]
    ldp x4, x5, [sp]
    ldp x6, x3, [sp, 16]
    add sp, sp, 32
    str x4, [x28, kyogre.ST_CUR_MOD]
    str x5, [x28, kyogre.ST_CUR_SCOPE]
    str x6, [x28, kyogre.ST_EVAL_REGION]
    mov x4, 1
    b .tep_ret
.tep_cycle:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_param_cycle
    bl sys.diag_err
    mov x3, 0
    mov x4, 1
    b .tep_ret
.tep_none:
    mov x4, 0
.tep_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.m_param_cycle: byte "cyclic region parameter evaluation", 0
align 4

// ---- Symbol Resolution Callback for expr.eval ----
// resolve_alias_sym(x0=sym_idx) -> x0=canonical_sym_idx or -1 (unresolved/cycle)
resolve_alias_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // cur_sid
    mov x20, 0                  // depth
.ras_lp:
    cmp x19, 0
    b.lt .ras_fail
    mov x0, x19
    bl sym_ptr
    mov x21, x0
    ldr x1, [x21, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_ALIAS
    b.ne .ras_ok
    cmp x20, 32
    b.ge .ras_fail
    add x20, x20, 1
    // Target mod: SM_ADDR is target mod_name cstr or 0 (same mod as alias)
    ldr x0, [x21, kyogre.SM_ADDR]
    cbnz x0, .ras_find_mod
    ldr x22, [x21, kyogre.SM_MOD]
    b .ras_find_sym
.ras_find_mod:
    bl find_mod_by_name
    mov x22, x0
    cmp x22, 0
    b.lt .ras_fail
.ras_find_sym:
    mov x0, x22
    ldr x1, [x21, kyogre.SM_CACHE_LO]
    bl find_ordinary_sym
    mov x19, x0
    b .ras_lp
.ras_ok:
    mov x0, x19
    b .ras_ret
.ras_fail:
    mov x0, -1
.ras_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// resolve_sym(x0=Expr*) -> x0=lo, x1=hi, x2=flags, x3=ok(1/0)
resolve_sym:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]

    mov x19, x0                 // Expr*
    ldr x4, [x19, kyogre.EX_KIND]
    cmp x4, kyogre.EXPR_PRIV_SYM
    b.eq .res_priv
    cmp x4, kyogre.EXPR_LOCAL
    b.eq .res_local
    cmp x4, kyogre.EXPR_QUAL
    b.eq .res_qual
    // EXPR_SYM: parameterized region bindings have precedence over module symbols.
    mov x0, x19
    bl try_eval_region_param
    cbnz x4, .ret
    ldr x0, [x28, kyogre.ST_CUR_MOD]
    ldr x1, [x19, kyogre.EX_B]
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .got_sid
    // Fallback: check CLI -D defines
    ldr x0, [x19, kyogre.EX_B]
    bl find_cli_define
    cbz x2, .err_unres
    // x0=lo, x1=hi, x2=1(found)
    mov x2, 0                   // VAL_INT, label_dep=0
    mov x3, 1
    b .ret

.res_priv:
    ldr x0, [x19, kyogre.EX_LO]
    b .got_sid

.res_local:
    ldr x0, [x28, kyogre.ST_CUR_SCOPE]
    cmp x0, 0
    b.lt .err_no_scope
    ldr x1, [x19, kyogre.EX_B]
    bl find_local_sym
    b .got_sid

.res_qual:
    // Check frame.<member> inside an active or evaluated frame
    ldr x0, [x19, kyogre.EX_A]
    adr x1, .s_frame_ns
    bl sys.streq
    cbz x0, .res_qual_abi
    ldr x0, [x28, kyogre.ST_EVAL_FRAME]
    cbnz x0, .res_frame_lu
    ldr x0, [x28, kyogre.ST_ACT_FRAME]
    cbz x0, .res_qual_mod
.res_frame_lu:
    ldr x1, [x19, kyogre.EX_B]
    bl frames.lookup_const
    cbz x1, .err_bad_frame
    mov x4, -1
    str x4,  [x28, kyogre.ST_EV_RSYM]
    str x4,  [x28, kyogre.ST_EV_RREG]
    str xzr, [x28, kyogre.ST_EV_RADD]
    str xzr, [x28, kyogre.ST_EV_ROP]
    mov x1, 0
    mov x2, 0
    mov x3, 1
    b .ret
.res_qual_abi:
    ldr x0, [x28, kyogre.ST_ABI]
    cbz x0, .res_qual_mod
    ldr x0, [x19, kyogre.EX_A]
    adr x1, .s_abi_ns
    bl sys.streq
    cbz x0, .res_qual_mod
    ldr x0, [x19, kyogre.EX_B]
    bl abi_lookup_const
    cbz x1, .res_qual_mod
    mov x4, -1
    str x4,  [x28, kyogre.ST_EV_RSYM]
    str x4,  [x28, kyogre.ST_EV_RREG]
    str xzr, [x28, kyogre.ST_EV_RADD]
    str xzr, [x28, kyogre.ST_EV_ROP]
    mov x1, 0
    mov x2, 0
    mov x3, 1
    b .ret
.res_qual_mod:
    ldr x0, [x19, kyogre.EX_A]
    bl find_mod_by_name
    cmp x0, 0
    b.lt .res_qual_local
    ldr x1, [x19, kyogre.EX_B]
    bl find_ordinary_sym
    b .got_sid

.res_qual_local:
    // If EX_B has no '.', try local "EX_A.EX_B" in ST_CUR_MOD (struct/enum member)
    ldr x0, [x19, kyogre.EX_B]
    mov x1, '.'
    bl sys.str_has_char
    cbnz x0, .err_bad_mod
    ldr x0, [x19, kyogre.EX_A]
    ldr x1, [x19, kyogre.EX_B]
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [x28, kyogre.ST_CUR_MOD]
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .err_bad_mod

.got_sid:
    cmp x0, 0
    b.lt .err_unres
    mov x26, x0                 // save sid in x26
    bl sym_ptr
    mov x20, x0                 // Symbol*
    // Clear reloc output by default
    mov x4, -1
    str x4,  [x28, kyogre.ST_EV_RSYM]
    str x4,  [x28, kyogre.ST_EV_RREG]
    str xzr, [x28, kyogre.ST_EV_RADD]
    str xzr, [x28, kyogre.ST_EV_ROP]

    // Follow canonical SYM_ALIAS chain if present
    ldr x6, [x20, kyogre.SM_KIND]
    cmp x6, kyogre.SYM_ALIAS
    b.ne .alias_done
    mov x0, x26
    bl resolve_alias_sym
    cmp x0, 0
    b.lt .err_alias_unres
    // Preserve exported alias sid for ELF reloc if alias itself is exported, else canonical sid
    ldr x4, [x20, kyogre.SM_OBJ_META]
    tst x4, 1
    csel x26, x26, x0, ne
    bl sym_ptr
    mov x20, x0
.alias_done:

    ldr x5, [x28, kyogre.ST_LAYOUT_ONLY]
    cbz x5, .chk_kind
    // Layout expression: must be earlier SYM_CONST
    ldr x6, [x20, kyogre.SM_KIND]
    cmp x6, kyogre.SYM_CONST
    b.ne .err_layout_lbl
    ldr x6, [x20, kyogre.SM_ORDER]
    ldr x7, [x28, kyogre.ST_MAX_ORD]
    cmp x6, x7
    b.ge .err_layout_ord

.chk_kind:
    ldr x6, [x20, kyogre.SM_KIND]
    cmp x6, kyogre.SYM_CONST
    b.eq .res_const
    cmp x6, kyogre.SYM_EXTERN
    b.eq .res_extern

    // Label / Local Label
    ldr x7, [x20, kyogre.SM_ADDR_DEF]
    cbnz x7, .lbl_def
    ldr x8, [x28, kyogre.ST_ALLOW_UNRES]
    cbnz x8, .lbl_allow_unres
    ldr x9, [x20, kyogre.SM_REG_IDX]
    cmp x9, 0
    b.lt .err_unres
    mov x0, x9
    bl reg_ptr
    ldr x10, [x0, kyogre.RG_EMITTED]
    cbz x10, .err_unemit_reg
    b .err_unres
.res_extern:
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .err_ext_raw
    str x26, [x28, kyogre.ST_EV_RSYM]
    mov x4, -1
    str x4,  [x28, kyogre.ST_EV_RREG]
    str xzr, [x28, kyogre.ST_EV_RADD]
    str xzr, [x28, kyogre.ST_EV_ROP]
    mov x0, 0
    mov x1, 0
    mov x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    mov x3, 1
    b .ret
.err_ext_raw:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_ext_raw
    bl sys.diag_err
    b .fail
.lbl_allow_unres:
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .lbl_au_ret
    str x26, [x28, kyogre.ST_EV_RSYM]
    ldr x5, [x20, kyogre.SM_REG_IDX]
    str x5,  [x28, kyogre.ST_EV_RREG]
.lbl_au_ret:
    mov x0, 0
    mov x1, 0
    mov x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP | kyogre.EVF_UNRES
    mov x3, 1
    b .ret
.lbl_def:
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .lbl_def_ret
    str x26, [x28, kyogre.ST_EV_RSYM]
    ldr x5, [x20, kyogre.SM_REG_IDX]
    str x5,  [x28, kyogre.ST_EV_RREG]
.lbl_def_ret:
    ldr x0, [x20, kyogre.SM_ADDR]
    mov x1, 0
    mov x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    mov x3, 1
    b .ret

.res_const:
    ldr x7, [x20, kyogre.SM_EVAL_ST]
    cmp x7, 2
    b.eq .const_cached
    cmp x7, 1
    b.eq .err_cycle

    // Mark visiting, save eval env, evaluate const_expr
    mov x7, 1
    str x7, [x20, kyogre.SM_EVAL_ST]

    ldr x21, [x28, kyogre.ST_CUR_MOD]
    ldr x22, [x28, kyogre.ST_CUR_SCOPE]
    ldr x23, [x28, kyogre.ST_CUR_DOLLAR]
    ldr x24, [x28, kyogre.ST_MAX_ORD]
    ldr x25, [x28, kyogre.ST_DOLLAR_INV]

    ldr x0, [x20, kyogre.SM_MOD]
    str x0, [x28, kyogre.ST_CUR_MOD]
    ldr x0, [x20, kyogre.SM_PARENT]
    str x0, [x28, kyogre.ST_CUR_SCOPE]
    ldr x0, [x28, kyogre.ST_LAYOUT_ONLY]
    cbz x0, .const_dollar
    ldr x0, [x20, kyogre.SM_ORDER]
    str x0, [x28, kyogre.ST_MAX_ORD]
    b .const_eval
.const_dollar:
    ldr x0, [x20, kyogre.SM_ADDR_DEF]  // const_stmt_idx (-1 if unplaced)
    cmp x0, 0
    b.lt .const_no_dol
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    ldr x3, [x28, kyogre.ST_OUT_FMT]
    cmp x3, kyogre.FMT_ELF64_OBJ
    b.ne .const_dol_raw
    ldr x4, [x20, kyogre.SM_REG_IDX]
    cmp x4, 0
    b.lt .const_no_dol
    str x0, [sp, -16]!
    mov x0, x4
    bl reg_ptr
    ldr x4, [x0, kyogre.RG_STMTS]
    ldr x5, [sp], 16
    mov x6, kyogre.SN_SIZE
    madd x4, x5, x6, x4
    ldr x1, [x4, kyogre.SN_OFFSET]
    str x1, [x28, kyogre.ST_CUR_DOLLAR]
    b .const_eval
.const_dol_raw:
    bl stmt_ptr
    ldr x1, [x0, kyogre.SN_OFFSET]
    ldr x2, [x28, kyogre.ST_ORG]
    add x1, x1, x2
    str x1, [x28, kyogre.ST_CUR_DOLLAR]
    b .const_eval
.const_no_dol:
    mov x1, 1
    str x1, [x28, kyogre.ST_DOLLAR_INV]
.const_eval:
    ldr x0, [x20, kyogre.SM_ADDR]      // const_expr
    bl expr.eval

    // Restore eval env
    str x21, [x28, kyogre.ST_CUR_MOD]
    str x22, [x28, kyogre.ST_CUR_SCOPE]
    str x23, [x28, kyogre.ST_CUR_DOLLAR]
    str x24, [x28, kyogre.ST_MAX_ORD]
    str x25, [x28, kyogre.ST_DOLLAR_INV]

    cbz x3, .const_fail
    tst x2, kyogre.EVF_UNRES
    b.ne .const_unres
    str x0, [x20, kyogre.SM_CACHE_LO]
    str x1, [x20, kyogre.SM_CACHE_HI]
    str x2, [x20, kyogre.SM_CACHE_FLG]
    mov x7, 2
    str x7, [x20, kyogre.SM_EVAL_ST]
    b .const_chk_layout
.const_unres:
    str xzr, [x20, kyogre.SM_EVAL_ST]
    b .const_chk_layout
.const_fail:
    str xzr, [x20, kyogre.SM_EVAL_ST]
    b .fail

.const_cached:
    ldr x0, [x20, kyogre.SM_CACHE_LO]
    ldr x1, [x20, kyogre.SM_CACHE_HI]
    ldr x2, [x20, kyogre.SM_CACHE_FLG]
.const_chk_layout:
    ldr x5, [x28, kyogre.ST_LAYOUT_ONLY]
    cbz x5, .const_ok
    tst x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    b.ne .err_layout_lbl
.const_ok:
    mov x3, 1
    b .ret

.err_no_scope:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_noscope
    bl sys.diag_err
    b .fail
.err_bad_mod:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_badmod
    bl sys.diag_err
    b .fail
.err_bad_frame:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_bad_frame
    bl sys.diag_err
    b .fail
.s_frame_ns:  byte "frame", 0
.s_abi_ns:     byte "abi", 0
.m_bad_frame: byte "unknown frame member", 0
.m_ext_raw:   byte "'extern' symbol cannot be resolved in flat-binary ('raw') output", 0
align 4
.err_unres:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_unres
    bl sys.diag_err
    b .fail
.err_alias_unres:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_alias_unres
    bl sys.diag_err
    b .fail
.err_unemit_reg:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_unemit_reg
    bl sys.diag_err
    b .fail
.err_layout_lbl:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_lay_lbl
    bl sys.diag_err
    b .fail
.err_layout_ord:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_lay_ord
    bl sys.diag_err
    b .fail
.err_cycle:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_cycle
    bl sys.diag_err
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

.m_noscope: byte "local label referenced before any ordinary label", 0
.m_badmod:  byte "unknown module name", 0
.m_unres:      byte "unresolved symbol name", 0
.m_alias_unres: byte "unresolved or cyclic symbol alias target", 0
.m_unemit_reg: byte "symbol belongs to an unemitted region", 0
.m_lay_lbl:    byte "layout expression cannot depend on labels", 0
.m_lay_ord:    byte "layout expression must use earlier numeric constants", 0
.m_cycle:      byte "cyclic constant definition", 0

align 4
// ---- Add helpers ----
// add_sym(x0=kind, x1=name, x2=mod, x3=parent, x4=file, x5=line) -> x0=sym_idx
add_sym:
    ldr x6, [x28, kyogre.ST_SYM_LEN]
    cmp x6, SYM_MAX
    b.ge .as_sym_ovf
    add x7, x6, 1
    str x7, [x28, kyogre.ST_SYM_LEN]
    ldr x8, [x28, kyogre.ST_SYMS]
    mov x9, kyogre.SM_SIZE
    madd x8, x6, x9, x8
    str x0, [x8, kyogre.SM_KIND]
    str x1, [x8, kyogre.SM_NAME]
    str x2, [x8, kyogre.SM_MOD]
    str x3, [x8, kyogre.SM_PARENT]
    str x4, [x8, kyogre.SM_FILE]
    str x5, [x8, kyogre.SM_LINE]
    ldr x9, [x28, kyogre.ST_ACT_REG]
    str x9, [x8, kyogre.SM_REG_IDX]
    ldr x9, [x28, kyogre.ST_PARSE_ORD]
    str x9, [x8, kyogre.SM_ORDER]
    add x9, x9, 1
    str x9, [x28, kyogre.ST_PARSE_ORD]
    // Insert into O(1) hash table (ordinary or local; skip private labels)
    cmp x0, kyogre.SYM_PRIVATE_LABEL
    b.eq .as_ret
    cbz x1, .as_ret
    cmp x0, kyogre.SYM_LOCAL_LABEL
    b.eq .as_loc
    ldr x10, [x28, kyogre.ST_SYM_HT]
    mov x11, x2
    b .as_hash
.as_loc:
    ldr x10, [x28, kyogre.ST_LOC_HT]
    mov x11, x3
.as_hash:
    movz w13, 0x0193
    movk w13, 0x0100, lsl 16
    movz w12, 0x9dc5
    movk w12, 0x811c, lsl 16
    eor w12, w12, w11
    mul w12, w12, w13
    mov x14, x1
.as_hlp:
    ldrb w15, [x14], 1
    cbz w15, .as_hgo
    eor w12, w12, w15
    mul w12, w12, w13
    b .as_hlp
.as_hgo:
    and w12, w12, SYM_HT_MASK
.as_probe:
    ldr w15, [x10, x12, lsl 2]
    cbz w15, .as_store
    add w12, w12, 1
    and w12, w12, SYM_HT_MASK
    b .as_probe
.as_store:
    add w15, w6, 1
    str w15, [x10, x12, lsl 2]
.as_ret:
    mov x0, x6
    ret
.as_sym_ovf:
    adr x0, s_lim_sym_max
    b fatal_limit

// add_stmt(x0=kind, x1=file, x2=line, x3=mod, x4=scope, x5=bits) -> x0=Stmt*, x1=stmt_idx
add_stmt:
    ldr x10, [x28, kyogre.ST_ACT_REG]
    cmp x10, 0
    b.ge .as_region
    ldr x6, [x28, kyogre.ST_STMT_LEN]
    cmp x6, STMT_MAX
    b.ge .as_stmt_ovf
    add x7, x6, 1
    str x7, [x28, kyogre.ST_STMT_LEN]
    ldr x8, [x28, kyogre.ST_STMTS]
    mov x9, kyogre.SN_SIZE
    madd x8, x6, x9, x8
    str x0, [x8, kyogre.SN_KIND]
    str x1, [x8, kyogre.SN_FILE]
    str x2, [x8, kyogre.SN_LINE]
    str x3, [x8, kyogre.SN_MOD]
    str x4, [x8, kyogre.SN_SCOPE]
    str x5, [x8, kyogre.SN_BITS]
    str x10, [x8, kyogre.SN_SRC_REG]
    ldr x9, [x28, kyogre.ST_ACT_FRAME]
    str x9, [x8, kyogre.SN_FRAME_ID]
    str xzr, [x8, kyogre.SN_SUGAR]
    mov x0, x8
    mov x1, x6
    ret
.as_stmt_ovf:
    adr x0, s_lim_stmt_max
    b fatal_limit
.as_region:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    mov x0, x10
    bl reg_ptr
    mov x25, x0                 // Region*
    ldr x6, [x25, kyogre.RG_STMT_LEN]
    ldr x7, [x25, kyogre.RG_STMT_CAP]
    cmp x6, x7
    b.lt .asr_have
    lsl x8, x7, 1
    mov x9, 64
    cmp x7, 0
    csel x8, x9, x8, eq         // new_cap
    mov x9, kyogre.SN_SIZE
    mul x0, x8, x9
    str x8, [sp, -16]!
    bl sys.alloc
    ldr x8, [sp], 16
    mov x11, x0                 // new_buf
    ldr x1, [x25, kyogre.RG_STMTS]
    ldr x2, [x25, kyogre.RG_STMT_LEN]
    mov x9, kyogre.SN_SIZE
    mul x2, x2, x9
    cbz x2, .asr_nocopy
    mov x3, x11
.asr_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .asr_cpy
.asr_nocopy:
    str x11, [x25, kyogre.RG_STMTS]
    str x8,  [x25, kyogre.RG_STMT_CAP]
.asr_have:
    ldr x6, [x25, kyogre.RG_STMT_LEN]
    add x7, x6, 1
    str x7, [x25, kyogre.RG_STMT_LEN]
    ldr x8, [x25, kyogre.RG_STMTS]
    mov x9, kyogre.SN_SIZE
    madd x8, x6, x9, x8
    str x19, [x8, kyogre.SN_KIND]
    str x20, [x8, kyogre.SN_FILE]
    str x21, [x8, kyogre.SN_LINE]
    str x22, [x8, kyogre.SN_MOD]
    str x23, [x8, kyogre.SN_SCOPE]
    str x24, [x8, kyogre.SN_BITS]
    ldr x9, [x28, kyogre.ST_ACT_REG]
    str x9, [x8, kyogre.SN_SRC_REG]
    ldr x9, [x28, kyogre.ST_ACT_FRAME]
    str x9, [x8, kyogre.SN_FRAME_ID]
    str xzr, [x8, kyogre.SN_SUGAR]
    mov x0, x8
    mov x1, x6
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// ---- Scoped Extension Core Hooks ----
// create_priv_label(x0=mod, x1=file, x2=line) -> x0=sym_idx
create_priv_label:
    mov x5, x2
    mov x4, x1
    mov x2, x0
    mov x0, kyogre.SYM_PRIVATE_LABEL
    adr x1, .priv_empty
    mov x3, -1
    b add_sym
.priv_empty: byte 0

align 4
// place_priv_label(x0=sym_idx, x1=mod, x2=scope, x3=bits, x4=file, x5=line)
place_priv_label:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl mark_org_blocked
    mov x0, kyogre.STMT_LABEL
    mov x7, x1
    mov x1, x4                  // file
    mov x4, x2                  // scope
    mov x2, x5                  // line
    mov x5, x3                  // bits
    mov x3, x7                  // mod
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    mov x1, 1
    str x1, [x0, kyogre.SN_SUGAR]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// emit_insn_stmt(x0=insn_ptr, x1=mod, x2=scope, x3=bits, x4=file, x5=line)
emit_insn_stmt:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl mark_org_blocked
    mov x0, kyogre.STMT_INSN
    mov x7, x1
    mov x1, x4                  // file
    mov x4, x2                  // scope
    mov x2, x5                  // line
    mov x5, x3                  // bits
    mov x3, x7                  // mod
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    mov x1, 1
    str x1, [x0, kyogre.SN_SUGAR]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// define_user_label(x0=is_local, x1=name, x2=mod, x3=scope_ptr, x4=bits, x5=file, x6=line)
define_user_label:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0                 // is_local
    mov x20, x1                 // name
    mov x21, x2                 // mod
    mov x22, x3                 // scope_ptr
    mov x23, x4                 // bits
    mov x24, x5                 // file
    mov x25, x6                 // line

    cbnz x19, .dl_local
    mov x0, x20
    bl is_reserved
    cbnz x0, .dl_res
    mov x0, x21
    mov x1, x20
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .dl_dup
    mov x0, kyogre.SYM_LABEL
    mov x1, x20
    mov x2, x21
    mov x3, -1
    mov x4, x24
    mov x5, x25
    bl add_sym
    str x0, [x22]               // *scope_ptr = sid
    mov x19, x0
    bl mark_org_blocked
    mov x0, kyogre.STMT_LABEL
    mov x1, x24
    mov x2, x25
    mov x3, x21
    mov x4, x19
    mov x5, x23
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    b .dl_ret

.dl_local:
    ldr x9, [x22]
    cmp x9, 0
    b.lt .dl_early
    mov x0, x9
    mov x1, x20
    bl find_local_sym
    cmp x0, 0
    b.ge .dl_dup
    mov x0, kyogre.SYM_LOCAL_LABEL
    mov x1, x20
    mov x2, x21
    ldr x3, [x22]
    mov x4, x24
    mov x5, x25
    bl add_sym
    mov x19, x0
    bl mark_org_blocked
    mov x0, kyogre.STMT_LABEL
    mov x1, x24
    mov x2, x25
    mov x3, x21
    ldr x4, [x22]
    mov x5, x23
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    b .dl_ret

.dl_res:
    mov x0, x24
    mov x1, x25
    adr x2, .dl_m_res
    bl sys.diag_err
    b .dl_ret
.dl_dup:
    mov x0, x24
    mov x1, x25
    adr x2, .dl_m_dup
    bl sys.diag_err
    b .dl_ret
.dl_early:
    mov x0, x24
    mov x1, x25
    adr x2, .dl_m_early
    bl sys.diag_err
.dl_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.dl_m_res:   byte "reserved register or directive name cannot be defined", 0
.dl_m_dup:   byte "duplicate label or constant definition", 0
.dl_m_early: byte "local label before first ordinary label", 0

align 4

// reset_const_caches()
reset_const_caches:
    ldr x0, [x28, kyogre.ST_SYMS]
    ldr x1, [x28, kyogre.ST_SYM_LEN]
    mov x2, 0
    mov x3, kyogre.SM_SIZE
.loop:
    cmp x2, x1
    b.ge .done
    madd x4, x2, x3, x0
    ldr x5, [x4, kyogre.SM_KIND]
    cmp x5, kyogre.SYM_CONST
    b.ne .nx
    str xzr, [x4, kyogre.SM_EVAL_ST]
.nx:
    add x2, x2, 1
    b .loop
.done:
    ret

// eval_layout_int(x0=Expr*, x1=mod_idx, x2=scope_idx) -> x0=lo, x1=hi, x2=ok(1/0)
eval_layout_int:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    str x1, [x28, kyogre.ST_CUR_MOD]
    str x2, [x28, kyogre.ST_CUR_SCOPE]
    mov x3, 1
    str x3, [x28, kyogre.ST_LAYOUT_ONLY]
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    ldr x3, [x28, kyogre.ST_PARSE_ORD]
    str x3, [x28, kyogre.ST_MAX_ORD]
    bl reset_const_caches
    mov x0, x19
    bl expr.eval
    str xzr, [x28, kyogre.ST_LAYOUT_ONLY]
    cbz x3, .fail
    tst x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    b.ne .bad
    mov x2, 1
    b .ret
.bad:
    ldr x0, [x19, kyogre.EX_FILE]
    ldr x1, [x19, kyogre.EX_LINE]
    adr x2, .m_lay_int
    bl sys.diag_err
.fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.m_lay_int: byte "layout directive requires a label-independent integer", 0

align 4
// ---- Skip / Expect EOL ----
skip_eol:
    // x0=toks, x1=ntoks, x2=pos_ptr
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
.loop:
    ldr x3, [x2]
    cmp x3, x20
    b.ge .done
    mov x0, x19
    mov x1, x3
    str x2, [sp, -16]!
    bl lexer.tok_ptr
    ldr x2, [sp], 16
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EOF
    b.eq .done
    ldr x3, [x2]
    add x3, x3, 1
    str x3, [x2]
    cmp x4, kyogre.TOK_NEWLINE
    b.eq .done
    b .loop
.done:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

expect_eol:
    // x0=toks, x1=ntoks, x2=pos_ptr, x3=file
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    ldr x4, [x21]
    cmp x4, x20
    b.ge .done
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_EOF
    b.eq .done
    cmp x5, kyogre.TOK_NEWLINE
    b.ne .err
    ldr x4, [x21]
    add x4, x4, 1
    str x4, [x21]
    b .done
.err:
    ldr x1, [x0, kyogre.TK_LINE]
    mov x0, x22
    adr x2, .m_eol
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
.done:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.m_eol: byte "unexpected trailing tokens at end of statement", 0

align 4
// ---- File Include & Recursive Parser ----
// parse_include(x0=path, x1=inc_file, x2=inc_line, x3=inherited_bits, x4=is_root) -> x0=ok(1/0)
// parse_include(x0=path, x1=inc_file, x2=inc_line, x3=inherited_bits, x4=is_root)
parse_include:
    mov x5, 0                   // alias = 0
    mov x6, 0                   // is_once = 0
    mov x7, 0                   // is_import = 0
// parse_include_ex(x0=path, x1=inc_file, x2=inc_line, x3=inherited_bits, x4=is_root, x5=alias_or_0, x6=is_once, x7=is_import)
parse_include_ex:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x5, x6, [sp, 96]        // [sp,96]=alias, [sp,104]=is_once
    str x7, [sp, 112]           // [sp,112]=is_import

    mov x19, x0                 // path
    mov x20, x1                 // inc_file
    mov x21, x2                 // inc_line
    mov x22, x3                 // inherited_bits
    mov x23, x4                 // is_root

    mov x0, x19
    bl sys.path_normalize
    mov x24, x0                 // norm_path

    ldr x25, [sp, 96]           // alias_or_0
    ldr x0, [x28, kyogre.ST_INC_LOGICAL]
    str xzr, [x28, kyogre.ST_INC_LOGICAL]
    cbnz x25, .have_mname
    cbnz x0, .mname_from_log
    mov x0, x19
.mname_from_log:
    bl sys.path_module_name
    mov x25, x0                 // mod_name
.have_mname:

    // Validate module name
    mov x0, x25
    bl sys.is_valid_ident
    cbz x0, .bad_modname
    mov x0, x25
    bl is_reserved
    cbnz x0, .bad_modname

    // Check duplicates, cycles, and module name collisions
    mov x26, 0
    ldr x27, [x28, kyogre.ST_MOD_LEN]
.chk_mod:
    cmp x26, x27
    b.ge .mod_ok
    mov x0, x26
    bl mod_ptr
    mov x9, x0
    ldr x1, [x9, kyogre.MOD_NORM]
    mov x0, x24
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .same_path
    ldr x1, [x9, kyogre.MOD_NAME]
    mov x0, x25
    bl sys.streq
    cbnz x0, .dup_modname
    add x26, x26, 1
    b .chk_mod

.same_path:
    ldr x1, [x9, kyogre.MOD_IN_STACK]
    cbnz x1, .err_cycle
    ldr x2, [sp, 104]           // is_once
    ldr x3, [sp, 112]           // is_import
    orr x2, x2, x3
    cbz x2, .err_dup_inc
    ldr x0, [sp, 96]            // alias_or_0
    cbz x0, .once_ok
    ldr x1, [x9, kyogre.MOD_NAME]
    bl sys.streq
    cbz x0, .err_realias
.once_ok:
    mov x0, 1
    b .ret
.err_dup_inc:
    mov x0, x20
    mov x1, x21
    adr x2, .m_dup_inc
    bl sys.diag_err
    mov x0, 0
    b .ret
.err_realias:
    mov x0, x20
    mov x1, x21
    adr x2, .m_realias
    bl sys.diag_err
    mov x0, 0
    b .ret
.err_cycle:
    mov x0, x20
    mov x1, x21
    adr x2, .m_inc_cyc
    bl sys.diag_err
    mov x0, 0
    b .ret
.dup_modname:
    mov x0, x20
    mov x1, x21
    adr x2, .m_dup_mod
    bl sys.diag_err
    mov x0, 0
    b .ret
.bad_modname:
    mov x0, x20
    mov x1, x21
    adr x2, .m_bad_mod
    bl sys.diag_err
    mov x0, 0
    b .ret

.mod_ok:
    mov x0, x19
    bl sys.read_file
    cbz x0, .err_read
    mov x26, x0                 // src
    mov x27, x1                 // src_len

    // Register module
    ldr x5, [x28, kyogre.ST_MOD_LEN]
    cmp x5, MOD_MAX
    b.lt .mod_cap_ok
    adr x0, s_lim_mod_max
    b fatal_limit
.mod_cap_ok:
    add x6, x5, 1
    str x6, [x28, kyogre.ST_MOD_LEN]
    mov x0, x5
    bl mod_ptr
    str x19, [x0, kyogre.MOD_PATH]
    str x24, [x0, kyogre.MOD_NORM]
    str x25, [x0, kyogre.MOD_NAME]
    str x26, [x0, kyogre.MOD_SRC]
    mov x6, 1
    str x6, [x0, kyogre.MOD_IN_STACK]
    mov x24, x5                 // mid

    // Lex source
    ldr x25, [x28, kyogre.ST_ERR_COUNT]
    mov x0, x19
    mov x1, x26
    mov x2, x27
    bl lexer.lex_source
    // x0 = toks, x1 = ntoks
    ldr x6, [x28, kyogre.ST_ERR_COUNT]
    cmp x6, x25
    b.ne .pop_fail

    // Parse tokens
    ldr x5, [sp, 112]           // is_import
    ldr x6, [x28, kyogre.ST_ACT_REG]
    str x6, [sp, 120]
    cbz x5, .pft_keep_reg
    mov x6, -1
    str x6, [x28, kyogre.ST_ACT_REG]
.pft_keep_reg:
    mov x2, x0                  // toks
    mov x3, x1                  // ntoks
    mov x0, x24                 // mid
    mov x1, x22                 // inherited_bits
    mov x4, x23                 // is_root
    bl parse_file_tokens
    ldr x6, [sp, 120]
    str x6, [x28, kyogre.ST_ACT_REG]

    mov x0, x24
    bl mod_ptr
    str xzr, [x0, kyogre.MOD_IN_STACK]

    ldr x6, [x28, kyogre.ST_ERR_COUNT]
    cmp x6, x25
    cset x0, eq
    b .ret

.pop_fail:
    mov x0, x24
    bl mod_ptr
    str xzr, [x0, kyogre.MOD_IN_STACK]
    mov x0, 0
    b .ret

.err_read:
    mov x0, x20
    mov x1, x21
    adr x2, .m_read
    bl sys.diag_err
    mov x0, 0
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret

.m_dup_inc: byte "duplicate placement of included file", 0
.m_realias: byte "module already loaded under a different alias", 0
.m_inc_cyc: byte "include cycle detected", 0
.m_dup_mod: byte "duplicate module name from distinct file", 0
.m_bad_mod: byte "invalid or reserved module name", 0
.m_read:    byte "cannot read source file", 0

align 4
struct CondFrame
    p_act:    u64
    taken:    u64
    c_act:    u64
    has_else: u64
    line:     u64
end
assert CondFrame.SIZE == 40

CF_PACT  = CondFrame.p_act
CF_TAKEN = CondFrame.taken
CF_CACT  = CondFrame.c_act
CF_ELSE  = CondFrame.has_else
CF_LINE  = CondFrame.line
CF_SIZE  = CondFrame.SIZE

// parse_file_tokens(x0=mid, x1=cur_bits, x2=toks, x3=ntoks, x4=is_root, x5=is_import)
parse_file_tokens:
    stp x29, x30, [sp, -208]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    // Local stack slots:
    // [sp, 88]=pos, [sp, 96]=file_path, [sp, 104]=is_root, [sp, 112]=scope_tmp
    // [sp, 120]=conds_ptr, [sp, 128]=cond_len, [sp, 136]=skip_end_depth
    // [sp, 144]=is_import, [sp, 152]=cur_region, [sp, 160]=region_cond_depth, [sp, 168]=region_line
    // [sp, 176]=cur_frame* (ActiveFrame*), [sp, 184]=prev_nonlocal_lbl, [sp, 192]=stmt_prev_lbl

    mov x19, x0                 // mid
    mov x20, x1                 // cur_bits
    mov x21, x2                 // toks
    mov x22, x3                 // ntoks
    mov x23, -1                 // cur_scope = -1
    str xzr, [sp, 88]           // pos = 0
    str x4, [sp, 104]           // is_root
    str xzr, [sp, 128]          // cond_len = 0
    str xzr, [sp, 136]          // skip_end_depth = 0
    str x5, [sp, 144]           // is_import
    mov x6, -1
    str x6, [sp, 152]           // cur_region = -1
    str x6, [sp, 184]           // prev_nonlocal_lbl = -1
    str x6, [sp, 192]           // stmt_prev_lbl = -1
    str xzr, [sp, 160]          // region_cond_depth = 0
    str xzr, [sp, 168]          // region_line = 0
    mov x0, 64 * CF_SIZE
    bl sys.alloc
    str x0, [sp, 120]           // conds_ptr
    mov x0, frames.FR_SIZE
    bl sys.alloc
    str x0, [sp, 176]           // cur_frame* (zero-initialized)

    mov x0, x19
    bl mod_ptr
    ldr x24, [x0, kyogre.MOD_PATH] // file_path
    str x24, [sp, 96]

.stmt_loop:
    ldr x25, [sp, 88]
    cmp x25, x22
    b.ge .done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0
    ldr x4, [x26, kyogre.TK_KIND]
    cbz x4, .done
    cmp x4, kyogre.TOK_NEWLINE
    b.ne .chk_cond_state
    add x25, x25, 1
    str x25, [sp, 88]
    b .stmt_loop

.chk_cond_state:
    // Check if inside inactive conditional branch
    ldr x5, [sp, 128]           // cond_len
    cbz x5, .chk_active_cond
    ldr x6, [sp, 120]           // conds_ptr
    sub x7, x5, 1
    mov x8, CF_SIZE
    madd x6, x7, x8, x6         // top CondFrame*
    ldr x9, [x6, CF_CACT]
    cbnz x9, .chk_active_cond

    // ---- Inactive conditional branch skipping ----
    cmp x4, kyogre.TOK_IDENT
    b.ne .skip_line
    ldr x27, [x26, kyogre.TK_TEXT]
    // Compute sw_next_eol in x9
    add x10, x25, 1
    mov x9, 1
    cmp x10, x22
    b.ge .inact_got_eol
    mov x0, x21
    mov x1, x10
    bl lexer.tok_ptr
    ldr x11, [x0, kyogre.TK_KIND]
    cmp x11, kyogre.TOK_NEWLINE
    b.eq .inact_got_eol
    cmp x11, kyogre.TOK_EOF
    b.eq .inact_got_eol
    cmp x11, kyogre.TOK_EQ
    b.eq .skip_line
    cmp x11, kyogre.TOK_COLON
    b.eq .skip_line
    mov x9, 0
.inact_got_eol:
    ldr x10, [sp, 136]          // skip_end_depth
    cbz x10, .inact_d0
    // skip_end_depth > 0
    mov x0, x27
    adr x1, .kw_if_arch
    str x9, [sp, -16]!
    bl sys.strcaseeq
    ldr x9, [sp], 16
    cbnz x0, .inact_inc_d
    mov x0, x27
    adr x1, .kw_if_abi
    str x9, [sp, -16]!
    bl sys.strcaseeq
    ldr x9, [sp], 16
    cbnz x0, .inact_inc_d
    mov x0, x27
    adr x1, .kw_if_const
    str x9, [sp, -16]!
    bl sys.strcaseeq
    ldr x9, [sp], 16
    cbnz x0, .inact_inc_d
    mov x0, x27
    mov x1, x9
    str x9, [sp, -16]!
    bl is_end_closed_opener
    ldr x9, [sp], 16
    cbnz x0, .inact_inc_d
    cbz x9, .skip_line
    mov x0, x27
    adr x1, .kw_end
    bl sys.streq
    cbz x0, .skip_line
    ldr x10, [sp, 136]
    sub x10, x10, 1
    str x10, [sp, 136]
    b .skip_line
.inact_inc_d:
    ldr x10, [sp, 136]
    add x10, x10, 1
    str x10, [sp, 136]
    b .skip_line

.inact_d0:
    // skip_end_depth == 0: check if_arch / if_abi / if_const / elseif_* / else / end / nested opener
    str x9, [sp, -16]!
    mov x0, x27
    adr x1, .kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .inact_push_if
    mov x0, x27
    adr x1, .kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .inact_push_if
    mov x0, x27
    adr x1, .kw_if_const
    bl sys.strcaseeq
    cbnz x0, .inact_push_if
    mov x0, x27
    adr x1, .kw_eif_arch
    bl sys.strcaseeq
    cbnz x0, .inact_eif_arch
    mov x0, x27
    adr x1, .kw_eif_abi
    bl sys.strcaseeq
    cbnz x0, .inact_eif_abi
    mov x0, x27
    adr x1, .kw_eif_const
    bl sys.strcaseeq
    cbnz x0, .inact_eif_const
    ldr x9, [sp]
    cbz x9, .inact_chk_open
    mov x0, x27
    adr x1, .kw_else
    bl sys.streq
    cbnz x0, .inact_else
    mov x0, x27
    adr x1, .kw_end
    bl sys.streq
    cbnz x0, .inact_end
.inact_chk_open:
    ldr x9, [sp], 16
    mov x0, x27
    mov x1, x9
    bl is_end_closed_opener
    cbz x0, .skip_line
    ldr x10, [sp, 136]
    add x10, x10, 1
    str x10, [sp, 136]
    b .skip_line

.inact_push_if:
    add sp, sp, 16
    ldr x5, [sp, 128]
    cmp x5, 64
    b.ge .skip_line
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    str xzr, [x6, CF_PACT]
    mov x7, 1
    str x7,  [x6, CF_TAKEN]
    str xzr, [x6, CF_CACT]
    str xzr, [x6, CF_ELSE]
    ldr x7, [x26, kyogre.TK_LINE]
    str x7, [x6, CF_LINE]
    add x5, x5, 1
    str x5, [sp, 128]
    b .skip_line

.inact_eif_arch:
    add sp, sp, 16
    mov x0, 1                   // kind = arch
    b .inact_eif_common
.inact_eif_abi:
    add sp, sp, 16
    mov x0, 2                   // kind = abi
    b .inact_eif_common
.inact_eif_const:
    add sp, sp, 16
    mov x0, 0                   // kind = const
.inact_eif_common:
    ldr x5, [sp, 128]
    sub x5, x5, 1
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6         // top CondFrame*
    ldr x7, [x6, CF_ELSE]
    cbnz x7, .err_eif_after_else
    ldr x7, [x6, CF_PACT]
    cbz x7, .skip_line
    ldr x7, [x6, CF_TAKEN]
    cbnz x7, .skip_line
    // Advance past elseif_* keyword and evaluate
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    str x6, [sp, -16]!
    cbz x0, .inact_ev_const
    cmp x0, 2
    b.eq .inact_ev_abi
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    mov x4, x20                 // cur_bits
    ldr x5, [x26, kyogre.TK_LINE]
    bl eval_arch_cond
    b .inact_ev_done
.inact_ev_abi:
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    ldr x4, [x26, kyogre.TK_LINE]
    bl eval_abi_cond
    b .inact_ev_done
.inact_ev_const:
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    mov x4, x19                 // mod_idx
    mov x5, x23                 // cur_scope
    bl eval_const_cond
.inact_ev_done:
    ldr x6, [sp], 16
    str x0, [x6, CF_CACT]
    cbz x0, .inact_eif_eol
    mov x7, 1
    str x7, [x6, CF_TAKEN]
.inact_eif_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    b .stmt_loop

.inact_else:
    add sp, sp, 16
    ldr x5, [sp, 128]
    sub x5, x5, 1
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    ldr x7, [x6, CF_ELSE]
    cbnz x7, .err_dup_else
    mov x7, 1
    str x7, [x6, CF_ELSE]
    ldr x8, [x6, CF_PACT]
    ldr x9, [x6, CF_TAKEN]
    cbz x8, .inact_else_off
    cbnz x9, .inact_else_off
    str x7, [x6, CF_CACT]
    str x7, [x6, CF_TAKEN]
    b .skip_line
.inact_else_off:
    str xzr, [x6, CF_CACT]
    str x7, [x6, CF_TAKEN]
    b .skip_line

.inact_end:
    add sp, sp, 16
    mov x5, -1
    str x5, [sp, 184]
    ldr x5, [sp, 128]
    sub x5, x5, 1
    str x5, [sp, 128]
    b .skip_line

.err_eif_after_else:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_cond_eif
    bl sys.diag_err
    b .skip_line
.err_dup_else:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_cond_else
    bl sys.diag_err
    b .skip_line

.chk_active_cond:
    // Active branch: check top-level if_arch / if_abi / if_const / elseif_* / else / end
    cmp x4, kyogre.TOK_IDENT
    b.ne .chk_labels
    ldr x27, [x26, kyogre.TK_TEXT]
    mov x0, x27
    adr x1, .kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .act_if_arch
    mov x0, x27
    adr x1, .kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .act_if_abi
    mov x0, x27
    adr x1, .kw_if_const
    bl sys.strcaseeq
    cbnz x0, .act_if_const
    mov x0, x27
    adr x1, .kw_eif_arch
    bl sys.strcaseeq
    cbnz x0, .act_eif
    mov x0, x27
    adr x1, .kw_eif_abi
    bl sys.strcaseeq
    cbnz x0, .act_eif
    mov x0, x27
    adr x1, .kw_eif_const
    bl sys.strcaseeq
    cbnz x0, .act_eif

    // Check bare `else` or `end` (only when followed by EOL/EOF)
    add x10, x25, 1
    cmp x10, x22
    b.ge .act_is_eol
    mov x0, x21
    mov x1, x10
    bl lexer.tok_ptr
    ldr x11, [x0, kyogre.TK_KIND]
    cmp x11, kyogre.TOK_NEWLINE
    b.eq .act_is_eol
    cmp x11, kyogre.TOK_EOF
    b.ne .chk_labels
.act_is_eol:
    mov x0, x27
    adr x1, .kw_else
    bl sys.streq
    cbnz x0, .act_else
    mov x0, x27
    adr x1, .kw_end
    bl sys.streq
    cbz x0, .chk_labels
    // Active `end`
    mov x5, -1
    str x5, [sp, 184]
    ldr x5, [sp, 128]           // cond_len
    // First check active `frame` block
    ldr x6, [sp, 176]           // cur_frame*
    ldr x7, [x6, frames.FR_ACTIVE]
    cbz x7, .act_end_reg
    ldr x8, [x6, frames.FR_CDEPTH]
    cmp x5, x8
    b.ne .act_end_reg
    mov x0, x19
    mov x1, x23
    mov x2, x20
    mov x3, x6
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    bl frames.emit_epilogue
    ldr x6, [sp, 176]
    str xzr, [x6, frames.FR_ACTIVE]
    str xzr, [x28, kyogre.ST_ACT_FRAME]
    b .skip_line
.act_end_reg:
    ldr x6, [sp, 152]           // cur_region
    cmp x6, 0
    b.lt .act_end_cond
    ldr x7, [sp, 160]           // region_cond_depth
    cmp x5, x7
    b.ne .act_end_cond
    // Close active region
    mov x6, -1
    str x6, [sp, 152]
    str x6, [x28, kyogre.ST_ACT_REG]
    mov x23, -1                 // reset local label scope
    b .skip_line
.act_end_cond:
    cbz x5, .err_unmatched_end
    sub x5, x5, 1
    str x5, [sp, 128]
    b .skip_line
.err_unmatched_end:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_cond_end
    bl sys.diag_err
    b .skip_line

.act_if_arch:
    mov x0, 1
    b .act_if_common
.act_if_abi:
    mov x0, 2
    b .act_if_common
.act_if_const:
    mov x0, 0
.act_if_common:
    mov x5, -1
    str x5, [sp, 184]
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cbz x0, .act_ev_const
    cmp x0, 2
    b.eq .act_ev_abi
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x20
    ldr x5, [x26, kyogre.TK_LINE]
    bl eval_arch_cond
    b .act_ev_done
.act_ev_abi:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    ldr x4, [x26, kyogre.TK_LINE]
    bl eval_abi_cond
    b .act_ev_done
.act_ev_const:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x19
    mov x5, x23
    bl eval_const_cond
.act_ev_done:
    str x0, [sp, -16]!
    mov x0, x21
    mov x1, x22
    add x2, sp, 104
    mov x3, x24
    bl expect_eol
    ldr x0, [sp], 16
    ldr x5, [sp, 128]
    cmp x5, 64
    b.ge .stmt_loop
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    mov x7, 1
    str x7,  [x6, CF_PACT]
    str x0,  [x6, CF_TAKEN]
    str x0,  [x6, CF_CACT]
    str xzr, [x6, CF_ELSE]
    ldr x7,  [x26, kyogre.TK_LINE]
    str x7,  [x6, CF_LINE]
    add x5, x5, 1
    str x5, [sp, 128]
    b .stmt_loop

.act_eif:
    mov x5, -1
    str x5, [sp, 184]
    ldr x5, [sp, 128]
    cbz x5, .err_eif_after_else
    ldr x6, [sp, 152]
    cmp x6, 0
    b.lt .act_eif_ok
    ldr x7, [sp, 160]
    cmp x5, x7
    b.eq .err_eif_after_else
.act_eif_ok:
    sub x5, x5, 1
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    ldr x7, [x6, CF_ELSE]
    cbnz x7, .err_eif_after_else
    str xzr, [x6, CF_CACT]
    b .skip_line

.act_else:
    mov x5, -1
    str x5, [sp, 184]
    ldr x5, [sp, 128]
    cbz x5, .err_dup_else
    ldr x6, [sp, 152]
    cmp x6, 0
    b.lt .act_else_ok
    ldr x7, [sp, 160]
    cmp x5, x7
    b.eq .err_dup_else
.act_else_ok:
    sub x5, x5, 1
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    ldr x7, [x6, CF_ELSE]
    cbnz x7, .err_dup_else
    mov x7, 1
    str x7,  [x6, CF_ELSE]
    str xzr, [x6, CF_CACT]
    b .skip_line

// Leading labels: zero or more `name:` or `.local:`
.chk_labels:
    ldr x25, [sp, 88]
    add x6, x25, 1
    cmp x6, x22
    b.ge .after_labels
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0                 // t0
    ldr x4, [x26, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.eq .lbl_chk_col
    cmp x4, kyogre.TOK_DOT_IDENT
    b.ne .after_labels
.lbl_chk_col:
    mov x0, x21
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_COLON
    b.ne .after_labels

    // Consume label + ':'
    add x25, x25, 2
    str x25, [sp, 88]

    ldr x6, [sp, 144]           // is_import
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8              // forbid outside region if is_import or FMT_ELF64_OBJ
    cbz x6, .lbl_allowed
    ldr x7, [sp, 152]           // cur_region
    cmp x7, 0
    b.lt .err_imp_placed_lbl
.lbl_allowed:
    ldr x4, [x26, kyogre.TK_KIND]
    ldr x27, [x26, kyogre.TK_TEXT]
    ldr x5, [x26, kyogre.TK_LINE]
    cmp x4, kyogre.TOK_DOT_IDENT
    b.eq .def_local

    // Ordinary label
    mov x0, x27
    bl is_reserved
    cbnz x0, .err_res_lbl
    mov x0, x19
    mov x1, x27
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .err_dup_lbl
    mov x0, kyogre.SYM_LABEL
    mov x1, x27
    mov x2, x19
    mov x3, -1
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    bl add_sym
    mov x23, x0                 // cur_scope = sid
    str x0, [sp, 184]           // prev_nonlocal_lbl = sid
    bl mark_org_blocked
    mov x0, kyogre.STMT_LABEL
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x23, [x0, kyogre.SN_ARG1]
    b .chk_labels

.def_local:
    cmp x23, 0
    b.lt .err_loc_early
    mov x0, x23
    mov x1, x27
    bl find_local_sym
    cmp x0, 0
    b.ge .err_dup_lbl
    mov x0, kyogre.SYM_LOCAL_LABEL
    mov x1, x27
    mov x2, x19
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    bl add_sym
    mov x9, x0
    bl mark_org_blocked
    str x9, [sp, -16]!
    mov x0, kyogre.STMT_LABEL
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    ldr x9, [sp], 16
    str x9, [x0, kyogre.SN_ARG1]
    b .chk_labels

.err_imp_placed_lbl:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_imp_placed
    bl sys.diag_err
    b .chk_labels

.err_res_lbl:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_res_name
    bl sys.diag_err
    b .chk_labels
.err_dup_lbl:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_dup_name
    bl sys.diag_err
    b .chk_labels
.err_loc_early:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_loc_early
    bl sys.diag_err
    b .chk_labels

.after_labels:
    ldr x25, [sp, 88]
    cmp x25, x22
    b.ge .done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0
    ldr x4, [x26, kyogre.TK_KIND]
    cbz x4, .done
    cmp x4, kyogre.TOK_NEWLINE
    b.ne .clr_prev_lbl
    add x25, x25, 1
    str x25, [sp, 88]
    b .stmt_loop
.clr_prev_lbl:
    ldr x5, [sp, 184]
    str x5, [sp, 192]           // stmt_prev_lbl = prev_nonlocal_lbl
    mov x5, -1
    str x5, [sp, 184]           // prev_nonlocal_lbl = -1

// Constant definition: NAME = expr
.chk_const:
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_bad_start
    add x6, x25, 1
    cmp x6, x22
    b.ge .chk_directive
    mov x0, x21
    mov x1, x6
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_EQ
    b.ne .chk_directive

    add x25, x25, 2
    str x25, [sp, 88]
    ldr x27, [x26, kyogre.TK_TEXT]
    mov x0, x27
    bl is_reserved
    cbnz x0, .const_res_err
    mov x0, x19
    mov x1, x27
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .const_dup_err
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    cbz x0, .skip_line
    mov x25, x0                 // Expr*
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol

    // Add anchor statement for '$' (unless unplaced top-level of imported module)
    mov x9, -1                  // anchor_idx = -1
    mov x10, 0                  // anchor Stmt* = 0
    ldr x6, [sp, 144]           // is_import
    cbz x6, .const_mk_anch
    ldr x7, [sp, 152]           // cur_region
    cmp x7, 0
    b.lt .const_no_anch
.const_mk_anch:
    mov x0, kyogre.STMT_ANCHOR
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    mov x10, x0                 // anchor Stmt*
    mov x9, x1                  // anchor_idx
.const_no_anch:
    stp x9, x10, [sp, -16]!
    mov x0, kyogre.SYM_CONST
    mov x1, x27
    mov x2, x19
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    bl add_sym
    mov x11, x0                 // sid
    ldp x9, x10, [sp], 16
    bl sym_ptr
    str x25, [x0, kyogre.SM_ADDR]     // const_expr
    str x9,  [x0, kyogre.SM_ADDR_DEF] // anchor stmt_idx (-1 if unplaced)
    cbz x10, .stmt_loop
    str x11, [x10, kyogre.SN_ARG1]    // anchor->sym_idx = sid
    b .stmt_loop

.const_res_err:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_res_name
    bl sys.diag_err
    b .skip_line
.const_dup_err:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_dup_name
    bl sys.diag_err
    b .skip_line

// Directives & scoped do ... end
.chk_directive:
    ldr x27, [x26, kyogre.TK_TEXT]

    // Scoped extension block: exact lowercase "do" followed by EOL/EOF
    mov x0, x27
    adr x1, .kw_do
    bl sys.streq
    cbz x0, .not_do
    add x6, x25, 1
    cmp x6, x22
    b.ge .enter_do
    mov x0, x21
    mov x1, x6
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_NEWLINE
    b.eq .enter_do
    cmp x5, kyogre.TOK_EOF
    b.ne .not_do
.enter_do:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .do_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
.do_ok:
    str x23, [sp, 112]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x19
    add x4, sp, 112
    mov x5, x20
    mov x6, x24
    bl ext.parse_do_block
    ldr x23, [sp, 112]
    b .stmt_loop

.not_do:
    // bits
    mov x0, x27
    adr x1, .kw_bits
    bl sys.strcaseeq
    cbnz x0, .dir_bits

    // org
    mov x0, x27
    adr x1, .kw_org
    bl sys.strcaseeq
    cbnz x0, .dir_org

    // byte / cstr / word / dword / qword
    mov x0, x27
    adr x1, .kw_byte
    bl sys.strcaseeq
    cbnz x0, .dir_byte
    mov x0, x27
    adr x1, .kw_cstr
    bl sys.strcaseeq
    cbnz x0, .dir_cstr
    mov x0, x27
    adr x1, .kw_word
    bl sys.strcaseeq
    cbnz x0, .dir_word
    mov x0, x27
    adr x1, .kw_dword
    bl sys.strcaseeq
    cbnz x0, .dir_dword
    mov x0, x27
    adr x1, .kw_qword
    bl sys.strcaseeq
    cbnz x0, .dir_qword
    mov x0, x27
    adr x1, .kw_f32
    bl sys.strcaseeq
    cbnz x0, .dir_f32
    mov x0, x27
    adr x1, .kw_f64
    bl sys.strcaseeq
    cbnz x0, .dir_f64

    // fill / align / padto
    mov x0, x27
    adr x1, .kw_fill
    bl sys.strcaseeq
    cbnz x0, .dir_fill
    mov x0, x27
    adr x1, .kw_align
    bl sys.strcaseeq
    cbnz x0, .dir_align
    mov x0, x27
    adr x1, .kw_padto
    bl sys.strcaseeq
    cbnz x0, .dir_padto
    mov x0, x27
    adr x1, .kw_reserve
    bl sys.strcaseeq
    cbnz x0, .dir_reserve

    // include / import / region / emit / struct / enum / assert
    mov x0, x27
    adr x1, .kw_include
    bl sys.strcaseeq
    cbnz x0, .dir_include

    mov x0, x27
    adr x1, .kw_import
    bl sys.strcaseeq
    cbnz x0, .dir_import

    mov x0, x27
    adr x1, .kw_region
    bl sys.strcaseeq
    cbnz x0, .dir_region

    mov x0, x27
    adr x1, .kw_emit
    bl sys.strcaseeq
    cbnz x0, .dir_emit

    mov x0, x27
    adr x1, .kw_struct
    bl sys.strcaseeq
    cbnz x0, .dir_struct

    mov x0, x27
    adr x1, .kw_enum
    bl sys.strcaseeq
    cbnz x0, .dir_enum

    mov x0, x27
    adr x1, .kw_assert
    bl sys.strcaseeq
    cbnz x0, .dir_assert

    mov x0, x27
    adr x1, .kw_contract
    bl sys.strcaseeq
    cbnz x0, .dir_contract

    mov x0, x27
    adr x1, .kw_frame
    bl sys.strcaseeq
    cbnz x0, .dir_frame

    mov x0, x27
    adr x1, .kw_shader
    bl sys.strcaseeq
    cbnz x0, .dir_shader

    mov x0, x27
    adr x1, .kw_export
    bl sys.strcaseeq
    cbnz x0, .dir_export

    mov x0, x27
    adr x1, .kw_alias
    bl sys.strcaseeq
    cbnz x0, .dir_alias

    mov x0, x27
    adr x1, .kw_dll_imp
    bl sys.strcaseeq
    cbnz x0, .dir_dll_imp

    mov x0, x27
    adr x1, .kw_extern
    bl sys.strcaseeq
    cbnz x0, .dir_extern

    // Instruction statement!
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .insn_allowed
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    tbnz x8, 3, .err_in_nobits
.insn_allowed:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x19
    mov x5, x23
    mov x6, x20
    bl frames.try_expand_mech_insn
    cbnz x0, .stmt_loop

    ldr x0, [x28, kyogre.ST_ARCH]
    cmp x0, kyogre.ARCH_AARCH64
    b.eq .insn_a64
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x20
    bl x86_enc.parse_insn
    b .insn_done
.insn_a64:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl a64_enc.parse_insn
.insn_done:
    cbz x0, .skip_line
    mov x25, x0
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    bl mark_org_blocked
    mov x0, kyogre.STMT_INSN
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x25, [x0, kyogre.SN_ARG1]
    b .stmt_loop

.dir_bits:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    cbz x0, .skip_line
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    cbz x2, .bits_eol
    cbnz x1, .bits_bad
    ldr x3, [x28, kyogre.ST_ARCH]
    cmp x3, kyogre.ARCH_AARCH64
    b.ne .bits_x86
    cmp x0, 64
    b.ne .bits_bad_a64
    mov x20, 64
    b .bits_eol
.bits_x86:
    cmp x0, 16
    b.eq .bits_set
    cmp x0, 32
    b.eq .bits_set
    cmp x0, 64
    b.ne .bits_bad
.bits_set:
    mov x20, x0
    b .bits_eol
.bits_bad_a64:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_bits_a64
    bl sys.diag_err
    b .bits_eol
.bits_bad:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_bits_bad
    bl sys.diag_err
.bits_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    b .stmt_loop

.dir_org:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    mov x25, x0
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.eq .org_in_obj
    ldr x4, [sp, 104]           // is_root
    cbz x4, .org_not_root
    ldr x4, [x28, kyogre.ST_HAS_ORG]
    cbnz x4, .org_dup
    ldr x4, [x28, kyogre.ST_ORG_BLOCKED]
    cbnz x4, .org_late
    cbz x25, .org_eol
    mov x0, x25
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    cbz x2, .org_eol
    cbnz x1, .org_range
    str x0, [x28, kyogre.ST_ORG]
    mov x4, 1
    str x4, [x28, kyogre.ST_HAS_ORG]
    b .org_eol
.org_not_root:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_org_root
    bl sys.diag_err
    b .org_eol
.org_in_obj:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_org_obj
    bl sys.diag_err
    b .org_eol
.org_dup:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_org_dup
    bl sys.diag_err
    b .org_eol
.org_late:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_org_late
    bl sys.diag_err
    b .org_eol
.org_range:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_org_rng
    bl sys.diag_err
.org_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    b .stmt_loop

.dir_byte:  mov x0, 1
    b .do_data
.dir_cstr:  mov x0, 0
    b .do_data
.dir_word:  mov x0, 2
    b .do_data
.dir_dword: mov x0, 4
    b .do_data
.dir_qword: mov x0, 8
.do_data:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .data_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    str x0, [sp, -16]!
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    ldr x0, [sp], 16
    tbnz x8, 3, .err_in_nobits
.data_ok:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    // parse_data(x0=width, x1=toks, x2=ntoks, x3=pos_ptr, x4=file, x5=line, x6=mid, x7=scope)
    str x20, [sp, -16]!
    mov x1, x21
    mov x2, x22
    add x3, sp, 104             // 88 + 16
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    mov x6, x19
    mov x7, x23
    bl parse_data_stmt
    ldr x20, [sp], 16
    b .stmt_loop

.dir_f32:   mov x0, 4
    b .do_fdata
.dir_f64:   mov x0, 8
.do_fdata:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .fdata_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    str x0, [sp, -16]!
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    ldr x0, [sp], 16
    tbnz x8, 3, .err_in_nobits
.fdata_ok:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    str x20, [sp, -16]!
    mov x1, x21
    mov x2, x22
    add x3, sp, 104
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    mov x6, x19
    mov x7, x23
    bl parse_float_data_stmt
    ldr x20, [sp], 16
    b .stmt_loop

.dir_reserve:
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_res_region
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    mov x9, kyogre.REG_ATTR_ADDRESS | kyogre.REG_ATTR_NOBITS
    and x8, x8, x9
    cbz x8, .err_res_region
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x19
    bl parse_reserve_type
    cbz x2, .skip_line
    stp x0, x1, [sp, -32]!      // size, alignment
    str xzr, [sp, 16]
    ldr x4, [sp, 88 + 32]
    cmp x4, x22
    b.ge .res_eol
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_NEWLINE
    b.eq .res_eol
    cmp x5, kyogre.TOK_EOF
    b.eq .res_eol
    cmp x5, kyogre.TOK_COMMA
    b.ne .res_bad_pop
    add x4, x4, 1
    str x4, [sp, 88 + 32]
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .kw_align
    bl sys.strcaseeq
    cbz x0, .res_bad_pop
    add x4, x4, 1
    str x4, [sp, 88 + 32]
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_EQ
    b.ne .res_bad_pop
    add x4, x4, 1
    str x4, [sp, 88 + 32]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 32
    mov x3, x24
    bl expr.parse
    cbz x0, .res_bad_pop
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    cbz x2, .res_bad_pop
    cbnz x1, .res_bad_pop
    cbz x0, .res_bad_pop
    sub x3, x0, 1
    tst x0, x3
    b.ne .res_bad_pop
    str x0, [sp, 8]
.res_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 32
    mov x3, x24
    bl expect_eol
    ldp x25, x27, [sp]          // size, alignment
    add sp, sp, 32
    bl mark_org_blocked
    mov x0, kyogre.STMT_RESERVE
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x25, [x0, kyogre.SN_ARG1]
    str x27, [x0, kyogre.SN_ARG2]
    b .stmt_loop
.res_bad_pop:
    add sp, sp, 32
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_res_bad
    bl sys.diag_err
    b .skip_line
.err_res_region:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_res_region
    bl sys.diag_err
    b .skip_line
.m_res_bad: byte "invalid reserve declaration (expected type[, align=N])", 0
.m_res_region: byte "'reserve' requires an address or nobits region", 0
align 4
.dir_fill:  mov x0, kyogre.STMT_FILL
    b .do_layout
.dir_align: mov x0, kyogre.STMT_ALIGN
    b .do_layout
.dir_padto: mov x0, kyogre.STMT_PADTO
.do_layout:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .lay_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
.lay_ok:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x27, x0                 // stmt_kind
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    cbz x0, .skip_line
    mov x25, x0                 // e1
    mov x9, 0                   // e2 = NULL
    ldr x4, [sp, 88]
    cmp x4, x22
    b.ge .lay_eol
    mov x0, x21
    mov x1, x4
    str x9, [sp, -16]!
    bl lexer.tok_ptr
    ldr x9, [sp], 16
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_COMMA
    b.ne .lay_eol
    ldr x4, [sp, 88]
    add x4, x4, 1
    str x4, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    mov x9, x0
.lay_eol:
    str x9, [sp, -16]!
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol
    ldr x9, [sp], 16

    str x9, [sp, -16]!
    mov x0, x25
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    ldr x9, [sp], 16
    cbz x2, .stmt_loop
    cbnz x1, .lay_neg
    mov x25, x0                 // arg1 = u64

    cmp x27, kyogre.STMT_ALIGN
    b.ne .lay_val2
    cbz x25, .lay_pow2
    sub x3, x25, 1
    tst x25, x3
    b.ne .lay_pow2
.lay_val2:
    mov x10, 0                  // fill_byte default 0
    cbz x9, .lay_emit
    mov x0, x9
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    cbz x2, .stmt_loop
    mov x2, 8
    stp x0, x1, [sp, -16]!
    bl sys.i128_fits_data_width
    mov x3, x0
    ldp x0, x1, [sp], 16
    cbz x3, .lay_byte_rng
    and x10, x0, 0xff
    cbz x10, .lay_emit
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .lay_emit
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    tbnz x8, 3, .err_nobits_fill
.lay_emit:
    bl mark_org_blocked
    str x10, [sp, -16]!
    mov x0, x27
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    ldr x10, [sp], 16
    str x25, [x0, kyogre.SN_ARG1]
    str x10, [x0, kyogre.SN_ARG2]
    b .stmt_loop

.lay_neg:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_lay_neg
    bl sys.diag_err
    b .stmt_loop
.lay_pow2:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_pow2
    bl sys.diag_err
    b .stmt_loop
.lay_byte_rng:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_fill_rng
    bl sys.diag_err
    b .stmt_loop

.dir_include:
    // include [once] "<path>" [as <alias>]
    ldr x6, [sp, 144]
    cbz x6, .inc_allowed
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
.inc_allowed:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, 0                   // is_once = 0
    str x0, [sp, -16]!          // [sp]=is_once, [sp+8]=alias
    str xzr, [sp, 8]
    cmp x25, x22
    b.ge .inc_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .inc_chk_str
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .kw_once
    bl sys.strcaseeq
    cbz x0, .inc_bad_pop
    mov x4, 1
    str x4, [sp]                // is_once = 1
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .inc_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
.inc_chk_str:
    cmp x4, kyogre.TOK_STRING
    b.ne .inc_bad_pop
    ldr x27, [x0, kyogre.TK_TEXT] // rel path
    add x25, x25, 1
    str x25, [sp, 88 + 16]

    // Optional `as <alias>`
    cmp x25, x22
    b.ge .inc_eol
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .inc_eol
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .inc_eol
    add x25, x25, 1
    cmp x25, x22
    b.ge .inc_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .inc_bad_pop
    ldr x5, [x0, kyogre.TK_TEXT]
    str x5, [sp, 8]             // alias
    add x25, x25, 1
    str x25, [sp, 88 + 16]

.inc_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol

    bl mark_org_blocked
    mov x0, x24                 // cur_file
    mov x1, x27                 // rel
    bl resolve_inc_path
    str x1, [x28, kyogre.ST_INC_LOGICAL]
    ldr x6, [sp]                // is_once
    ldr x5, [sp, 8]             // alias
    add sp, sp, 16
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x20                 // inherited bits
    mov x4, 0                   // is_root = 0
    mov x7, 0                   // is_import = 0
    bl parse_include_ex
    b .stmt_loop

.dir_import:
    // import "<path>" [as <alias>]
    ldr x7, [sp, 152]           // cur_region
    cmp x7, 0
    b.ge .err_imp_in_reg
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    str xzr, [sp, -16]!         // [sp]=alias
    cmp x25, x22
    b.ge .imp_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_STRING
    b.ne .imp_bad_pop
    ldr x27, [x0, kyogre.TK_TEXT]
    add x25, x25, 1
    str x25, [sp, 88 + 16]

    // Optional `as <alias>`
    cmp x25, x22
    b.ge .imp_eol
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .imp_eol
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .imp_eol
    add x25, x25, 1
    cmp x25, x22
    b.ge .imp_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .imp_bad_pop
    ldr x5, [x0, kyogre.TK_TEXT]
    str x5, [sp]                // alias
    add x25, x25, 1
    str x25, [sp, 88 + 16]
.imp_eol:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol
    mov x0, x24                 // cur_file
    mov x1, x27                 // rel
    bl resolve_inc_path
    str x1, [x28, kyogre.ST_INC_LOGICAL]
    ldr x5, [sp]                // alias
    add sp, sp, 16
    mov x1, x24
    ldr x2, [x26, kyogre.TK_LINE]
    mov x3, x20                 // inherited bits
    mov x4, 0                   // is_root = 0
    mov x6, 1                   // is_once = 1
    mov x7, 1                   // is_import = 1
    bl parse_include_ex
    b .stmt_loop
.imp_bad_pop:
    add sp, sp, 16
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_imp_str
    bl sys.diag_err
    b .skip_line
.err_imp_in_reg:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_imp_in_reg
    bl sys.diag_err
    b .skip_line

.dir_shader:
    mov x0, x19
    mov x1, x23
    mov x2, x21
    mov x3, x22
    add x4, sp, 88
    mov x5, x24
    bl shdr.parse_decl
    b .stmt_loop

.dir_region:
    ldr x7, [sp, 152]
    cmp x7, 0
    b.ge .err_reg_nest
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_reg_name
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_reg_name
    ldr x27, [x0, kyogre.TK_TEXT] // rname
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x27
    bl is_reserved
    cbnz x0, .err_reg_name
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl parse_region_params
    stp x0, x1, [sp, -16]!
    // Parse optional comma-separated attributes: align=N, requires=feat1+feat2, alloc/write/exec/nobits
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    mov x4, x19                 // mod_idx
    mov x5, x23                 // cur_scope
    bl parse_region_attrs
    // Returns: x0=ok, x1=reqs, x2=align, x3=has_attrs, x4=elf_attrs, x5=address_expr
    cbz x0, .skip_line_params
    stp x1, x2, [sp, -48]!
    stp x3, x4, [sp, 16]
    str x5, [sp, 32]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 64
    mov x3, x24
    bl expect_eol
    mov x0, x19                 // mod_idx
    mov x1, x27                 // rname
    bl find_or_create_region
    mov x25, x0                 // rid
    bl reg_ptr
    ldp x1, x2, [sp]
    ldp x3, x6, [sp, 16]        // x3=has_attrs, x6=elf_attrs
    ldr x7, [sp, 32]             // x7=address_expr
    str x7, [x0, kyogre.RG_ADDR_EXPR]
    str x19, [x0, kyogre.RG_ADDR_MOD]
    str x23, [x0, kyogre.RG_ADDR_SCOPE]
    ldp x7, x8, [sp, 48]
    str x7, [x0, kyogre.RG_PARAMS]
    str x8, [x0, kyogre.RG_PARAM_LEN]
    add sp, sp, 64
    ldr x4, [sp, 144]           // is_import
    cbz x4, .reg_ni
    str x4, [x0, kyogre.RG_FROM_IMP]
.reg_ni:
    ldr x4, [x0, kyogre.RG_EMITTED]
    cbnz x4, .err_reg_reopen
    cbz x3, .reg_attrs_ok
    ldr x4, [x0, kyogre.RG_HAS_ATTRS]
    cbz x4, .reg_set_attrs
    ldr x5, [x0, kyogre.RG_REQS]
    cmp x5, x1
    b.ne .err_reg_attr_conf
    ldr x5, [x0, kyogre.RG_ALIGN]
    cmp x5, x2
    b.ne .err_reg_attr_conf
    ldr x5, [x0, kyogre.RG_ATTRS]
    cmp x5, x6
    b.ne .err_reg_attr_conf
    b .reg_attrs_ok
.reg_set_attrs:
    str x1, [x0, kyogre.RG_REQS]
    str x2, [x0, kyogre.RG_ALIGN]
    str x6, [x0, kyogre.RG_ATTRS]
    mov x4, 1
    str x4, [x0, kyogre.RG_HAS_ATTRS]
.reg_attrs_ok:
    str x25, [sp, 152]          // cur_region = rid
    str x25, [x28, kyogre.ST_ACT_REG]
    ldr x5, [sp, 128]           // cond_len
    str x5, [sp, 160]           // region_cond_depth
    ldr x5, [x26, kyogre.TK_LINE]
    str x5, [sp, 168]           // region_line
    mov x23, -1                 // reset local label scope
    b .stmt_loop
.skip_line_params:
    add sp, sp, 16
    b .skip_line
.err_reg_attr_conf:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_reg_conf
    bl sys.diag_err
    b .stmt_loop
.m_reg_conf: byte "conflicting attributes when reopening region", 0
align 4
.err_reg_nest:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_reg_nest
    bl sys.diag_err
    b .skip_line
.err_reg_name:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_reg_name
    bl sys.diag_err
    b .skip_line
.err_reg_reopen:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_reg_reopen
    bl sys.diag_err
    b .stmt_loop

.dir_emit:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .emit_allowed
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
.emit_allowed:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_emit_syn
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_emit_syn
    ldr x27, [x0, kyogre.TK_TEXT] // first ident
    mov x9, x19                 // target_mod = cur mod
    add x25, x25, 1
    str x25, [sp, 88]
    // Check optional `.region`
    add x10, x25, 1
    cmp x10, x22
    b.ge .emit_eol
    str x9, [sp, -16]!
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x9, [sp], 16
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_DOT
    b.ne .emit_eol
    str x9, [sp, -16]!
    mov x0, x21
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x9, [sp], 16
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_emit_syn
    ldr x10, [x0, kyogre.TK_TEXT] // rname
    add x25, x25, 2
    str x25, [sp, 88]
    str x10, [sp, -16]!
    mov x0, x27
    bl find_mod_by_name
    ldr x27, [sp], 16           // rname
    mov x9, x0                  // target_mod
    cmp x9, 0
    b.lt .err_emit_mod
.emit_eol:
    // Check if followed by `as` -> shader emission: emit [mod.]<shader> as <target> [, meta=<pfx>]
    ldr x25, [sp, 88]
    cmp x25, x22
    b.ge .emit_reg_cont
    str x9, [sp, -16]!
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .emit_not_as
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .emit_not_as
    ldr x9, [sp], 16
    // Call shader.emit_as(mid, scope, bits, target_mod, sh_name, toks, ntoks, pos_ptr)
    // Stack extra args: [sp+0]=file, [sp+8]=line, [sp+16]=stmt_prev_lbl, [sp+24]=cur_region
    ldr x10, [x26, kyogre.TK_LINE]
    ldr x11, [sp, 192]          // stmt_prev_lbl
    ldr x12, [sp, 152]          // cur_region
    stp x24, x10, [sp, -32]!
    stp x11, x12, [sp, 16]
    mov x0, x19
    mov x1, x23
    mov x2, x20
    mov x3, x9
    mov x4, x27
    mov x5, x21
    mov x6, x22
    add x7, sp, 88 + 32
    bl shdr.emit_as
    add sp, sp, 32
    b .stmt_loop
.emit_not_as:
    ldr x9, [sp], 16
.emit_reg_cont:
    mov x0, x9                  // target_mod
    mov x1, x27                 // rname
    bl find_region
    cmp x0, 0
    b.lt .err_emit_reg
    mov x25, x0                 // rid
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x25
    mov x5, x19                 // caller module
    mov x6, x23                 // caller scope
    bl bind_region_params
    cbz x0, .skip_line
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    ldr x7, [sp, 152]           // cur_region
    cmp x25, x7
    b.eq .err_emit_self
    mov x0, x25
    bl reg_ptr
    ldr x4, [x0, kyogre.RG_EMITTED]
    cbnz x4, .err_emit_dup
    ldr x4, [x0, kyogre.RG_ATTRS]
    tst x4, kyogre.REG_ATTR_ADDRESS
    b.ne .err_emit_addr
    mov x0, x25
    bl emit_region_into_current
    b .stmt_loop
.err_emit_syn:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_syn
    bl sys.diag_err
    b .skip_line
.err_emit_mod:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_mod
    bl sys.diag_err
    b .skip_line
.err_emit_reg:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_reg
    bl sys.diag_err
    b .stmt_loop
.err_emit_self:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_self
    bl sys.diag_err
    b .stmt_loop
.err_emit_addr:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_addr
    bl sys.diag_err
    b .stmt_loop
.m_emit_addr: byte "address region is non-emitting; reference its labels directly", 0
align 4
.err_emit_dup:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_emit_dup
    bl sys.diag_err
    b .stmt_loop

.err_imp_placed:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_imp_placed
    bl sys.diag_err
    b .skip_line

.inc_bad_pop:
    add sp, sp, 16
.inc_bad:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_inc_str
    bl sys.diag_err
    b .skip_line

.dir_struct:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x19                 // mod_idx
    mov x1, x23                 // cur_scope
    mov x2, x20                 // cur_bits
    mov x3, x21                 // toks
    mov x4, x22                 // ntoks
    add x5, sp, 88              // pos_ptr
    mov x6, x24                 // file
    ldr x7, [x26, kyogre.TK_LINE]
    bl parse_struct_decl
    b .stmt_loop

.dir_enum:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x19
    mov x1, x23
    mov x2, x20
    mov x3, x21
    mov x4, x22
    add x5, sp, 88
    mov x6, x24
    ldr x7, [x26, kyogre.TK_LINE]
    bl parse_enum_decl
    b .stmt_loop

.dir_contract:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x19                 // mod_idx
    mov x1, x23                 // cur_scope
    mov x2, x21                 // toks
    mov x3, x22                 // ntoks
    add x4, sp, 88              // pos_ptr
    mov x5, x24                 // file
    ldr x6, [x26, kyogre.TK_LINE]
    bl parse_contract_decl
    b .stmt_loop

.dir_assert:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expr.parse
    cbz x0, .skip_line
    mov x27, x0                 // lhs
    mov x9, 0                   // op = 0 (truthy)
    mov x10, 0                  // rhs = 0
    ldr x25, [sp, 88]
    cmp x25, x22
    b.ge .asrt_eol
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    mov x0, x4
    str x4, [sp, -16]!
    bl is_cmp_op
    ldr x4, [sp], 16
    cbz x0, .asrt_eol
    mov x9, x4                  // op
    add x25, x25, 1
    str x25, [sp, 88]
    str x9, [sp, -16]!
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expr.parse
    ldr x9, [sp], 16
    cbz x0, .skip_line
    mov x10, x0                 // rhs
.asrt_eol:
    stp x9, x10, [sp, -16]!
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol
    ldp x3, x4, [sp], 16        // x3=op, x4=rhs
    mov x0, x19                 // mod_idx
    mov x1, x23                 // cur_scope
    mov x2, x27                 // lhs
    ldr x5, [x26, kyogre.TK_LINE]
    mov x6, x24                 // file
    mov x7, 0                   // no_dollar = 0
    ldr x8, [sp, 144]           // is_import
    cbz x8, .asrt_rec
    ldr x9, [sp, 152]           // cur_region
    cmp x9, 0
    b.ge .asrt_rec
    mov x7, 1                   // unplaced module top-level: no_dollar = 1
.asrt_rec:
    bl record_assert
    b .stmt_loop

.dir_frame:
    ldr x6, [sp, 144]
    ldr x8, [x28, kyogre.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .fr_placed_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, kyogre.RG_ATTRS]
    tbnz x8, 3, .err_in_nobits
.fr_placed_ok:
    ldr x6, [sp, 176]
    ldr x7, [x6, frames.FR_ACTIVE]
    cbnz x7, .err_fr_nest
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    ldr x8, [sp, 128]           // cond_depth
    stp x8, x6, [sp, -16]!      // [sp]=cond_depth, [sp+8]=cur_frame*
    mov x0, x19                 // mod
    mov x1, x23                 // scope
    mov x2, x20                 // bits
    mov x3, x21                 // toks
    mov x4, x22                 // ntoks
    add x5, sp, 88 + 16         // pos_ptr
    mov x6, x24                 // file
    ldr x7, [x26, kyogre.TK_LINE]
    bl frames.parse_open
    add sp, sp, 16
    b .stmt_loop
.err_fr_nest:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_fr_nest
    bl sys.diag_err
    b .skip_line

.err_in_nobits:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_in_nobits
    bl sys.diag_err
    b .skip_line
.err_nobits_fill:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_nobits_fill
    bl sys.diag_err
    b .stmt_loop

.dir_alias:
    // alias <name> = [<mod>.]<target>   (0 bytes emitted; canonical zero-cost symbol alias)
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_alias_syn
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_alias_syn
    ldr x27, [x0, kyogre.TK_TEXT]   // alias name
    ldr x5, [x0, kyogre.TK_LINE]    // line
    add x25, x25, 1
    str x25, [sp, 88]
    str x5, [sp, -16]!
    mov x0, x27
    bl is_reserved
    cbnz x0, .alias_bad_res
    mov x0, x19
    mov x1, x27
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .alias_dup
    // Expect '='
    ldr x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .alias_bad_syn_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_EQ
    b.ne .alias_bad_syn_pop
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .alias_bad_syn_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .alias_bad_syn_pop
    ldr x6, [x0, kyogre.TK_TEXT]    // first ident (target_sym or target_mod)
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    mov x7, 0                       // target_mod = 0
    cmp x25, x22
    b.ge .alias_have_tgt
    stp x6, x7, [sp, -16]!
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldp x6, x7, [sp], 16
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_DOT
    b.ne .alias_have_tgt
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .alias_bad_syn_pop
    mov x7, x6                      // target_mod = first ident
    str x7, [sp, -16]!
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x7, [sp], 16
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .alias_bad_syn_pop
    ldr x6, [x0, kyogre.TK_TEXT]    // target_sym
    add x25, x25, 1
    str x25, [sp, 88 + 16]
.alias_have_tgt:
    stp x6, x7, [sp, -16]!
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 32
    mov x3, x24
    bl expect_eol
    ldp x6, x7, [sp], 16            // x6=target_sym, x7=target_mod_or_0
    ldr x5, [sp], 16                // x5=line
    stp x6, x7, [sp, -16]!
    mov x0, kyogre.SYM_ALIAS
    mov x1, x27
    mov x2, x19                     // declaring mod_idx
    mov x3, x23                     // scope
    mov x4, x24                     // file
    bl add_sym
    bl sym_ptr
    ldp x6, x7, [sp], 16
    str x7, [x0, kyogre.SM_ADDR]    // target mod_name cstr or 0
    str x6, [x0, kyogre.SM_CACHE_LO]// target sym_name cstr
    b .stmt_loop
.alias_bad_res:
    ldr x1, [sp], 16
    mov x0, x24
    adr x2, .m_res_name
    bl sys.diag_err
    b .skip_line
.alias_dup:
    ldr x1, [sp], 16
    mov x0, x24
    adr x2, .m_dup_name
    bl sys.diag_err
    b .skip_line
.alias_bad_syn_pop:
    add sp, sp, 16
.err_alias_syn:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_alias_syn
    bl sys.diag_err
    b .skip_line

.dir_dll_imp:
    ldr x7, [sp, 152]           // cur_region must be < 0
    cmp x7, 0
    b.ge .err_imp_in_reg
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x19                 // mod_idx
    mov x1, x23                 // scope
    mov x2, x20                 // bits
    mov x3, x21                 // toks
    mov x4, x22                 // ntoks
    add x5, sp, 88              // pos_ptr
    mov x6, x24                 // file
    ldr x7, [x26, kyogre.TK_LINE]
    bl parse_dll_import
    b .stmt_loop

.dir_export:
    // export <sym>[, function|object|weak|hidden]...
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_exp_syn
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_exp_syn
    ldr x27, [x0, kyogre.TK_TEXT] // sname
    ldr x5, [x0, kyogre.TK_LINE]  // sline
    add x25, x25, 1
    str x25, [sp, 88]
    // meta in x6: bind=GLOBAL(1<<1), vis=DEFAULT(0), type=0, has_type=0
    mov x6, kyogre.SYM_BIND_GLOBAL << 1
    stp x5, x6, [sp, -16]!      // [sp]=sline, [sp+8]=meta
.exp_attr_lp:
    ldr x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .exp_attr_done
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_err
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .exp_attr_err
    ldr x9, [x0, kyogre.TK_TEXT]
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    mov x0, x9
    adr x1, .ka_function
    str x9, [sp, -16]!
    bl sys.strcaseeq
    cbnz x0, .ea_func
    ldr x0, [sp]
    adr x1, .ka_object
    bl sys.strcaseeq
    cbnz x0, .ea_obj
    ldr x0, [sp]
    adr x1, .ka_weak
    bl sys.strcaseeq
    cbnz x0, .ea_weak
    ldr x0, [sp]
    adr x1, .ka_hidden
    bl sys.strcaseeq
    add sp, sp, 16
    cbz x0, .exp_attr_err
    ldr x6, [sp, 8]
    orr x6, x6, 8               // vis = HIDDEN
    str x6, [sp, 8]
    b .exp_attr_lp
.ea_weak:
    add sp, sp, 16
    ldr x6, [sp, 8]
    and x6, x6, ~6
    orr x6, x6, kyogre.SYM_BIND_WEAK << 1
    str x6, [sp, 8]
    b .exp_attr_lp
.ea_func:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .ea_set_f
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, kyogre.SYM_TYPE_FUNC
    b.ne .exp_attr_err
.ea_set_f:
    and x6, x6, ~(3 << 4)
    orr x6, x6, (kyogre.SYM_TYPE_FUNC << 4) | 64
    str x6, [sp, 8]
    b .exp_attr_lp
.ea_obj:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .ea_set_o
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, kyogre.SYM_TYPE_OBJECT
    b.ne .exp_attr_err
.ea_set_o:
    and x6, x6, ~(3 << 4)
    orr x6, x6, 1 << 4
    orr x6, x6, 64
    str x6, [sp, 8]
    b .exp_attr_lp
.exp_attr_err:
    add sp, sp, 16
    b .err_exp_syn
.exp_attr_done:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol
    ldp x5, x6, [sp], 16        // sline, meta
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .err_obj_only
    ldr x7, [x28, kyogre.ST_EXPORTS]
    ldr x8, [x28, kyogre.ST_EXPORT_LEN]
    add x9, x8, 1
    str x9, [x28, kyogre.ST_EXPORT_LEN]
    mov x9, kyogre.ED_SIZE
    madd x7, x8, x9, x7
    str x19, [x7, kyogre.ED_MOD]
    str x27, [x7, kyogre.ED_NAME]
    str x6,  [x7, kyogre.ED_META]
    str x24, [x7, kyogre.ED_FILE]
    str x5,  [x7, kyogre.ED_LINE]
    b .stmt_loop

.dir_extern:
    // extern <sym>[, function|object|weak]...
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_exp_syn
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .err_exp_syn
    ldr x27, [x0, kyogre.TK_TEXT]
    ldr x5, [x0, kyogre.TK_LINE]
    add x25, x25, 1
    str x25, [sp, 88]
    str x5, [sp, -16]!
    mov x0, x27
    bl is_reserved
    ldr x5, [sp], 16
    cbnz x0, .err_ext_res
    mov x6, kyogre.SYM_BIND_GLOBAL << 1
    stp x5, x6, [sp, -16]!
.ext_attr_lp:
    ldr x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .ext_attr_done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .ext_attr_done
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_err
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .exp_attr_err
    ldr x9, [x0, kyogre.TK_TEXT]
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    str x9, [sp, -16]!
    mov x0, x9
    adr x1, .ka_function
    bl sys.strcaseeq
    cbnz x0, .exa_func
    ldr x0, [sp]
    adr x1, .ka_object
    bl sys.strcaseeq
    cbnz x0, .exa_obj
    ldr x0, [sp]
    adr x1, .ka_weak
    bl sys.strcaseeq
    add sp, sp, 16
    cbz x0, .exp_attr_err
    ldr x6, [sp, 8]
    and x6, x6, ~6
    orr x6, x6, kyogre.SYM_BIND_WEAK << 1
    str x6, [sp, 8]
    b .ext_attr_lp
.exa_func:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .exa_set_f
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, kyogre.SYM_TYPE_FUNC
    b.ne .exp_attr_err
.exa_set_f:
    and x6, x6, ~(3 << 4)
    orr x6, x6, (kyogre.SYM_TYPE_FUNC << 4) | 64
    str x6, [sp, 8]
    b .ext_attr_lp
.exa_obj:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .exa_set_o
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, kyogre.SYM_TYPE_OBJECT
    b.ne .exp_attr_err
.exa_set_o:
    and x6, x6, ~(3 << 4)
    orr x6, x6, 1 << 4
    orr x6, x6, 64
    str x6, [sp, 8]
    b .ext_attr_lp
.ext_attr_done:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    bl expect_eol
    ldp x5, x6, [sp], 16
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .err_obj_only
    stp x5, x6, [sp, -16]!
    mov x0, x19
    mov x1, x27
    bl find_ordinary_sym
    ldp x5, x6, [sp], 16
    cmp x0, 0
    b.lt .ext_add_new
    bl sym_ptr
    ldr x7, [x0, kyogre.SM_KIND]
    cmp x7, kyogre.SYM_EXTERN
    b.ne .err_ext_conf
    ldr x8, [x0, kyogre.SM_OBJ_META]
    and x9, x8, 6
    and x10, x6, 6
    cmp x9, x10
    b.ne .err_ext_conf
    tbz x6, 6, .stmt_loop
    tbz x8, 6, .ext_set_t
    and x9, x8, 0x30
    and x10, x6, 0x30
    cmp x9, x10
    b.ne .err_ext_conf
    b .stmt_loop
.ext_set_t:
    and x9, x6, 0x70
    orr x8, x8, x9
    str x8, [x0, kyogre.SM_OBJ_META]
    b .stmt_loop
.ext_add_new:
    ldr x9, [x28, kyogre.ST_ACT_REG]
    stp x6, x9, [sp, -16]!
    mov x10, -1
    str x10, [x28, kyogre.ST_ACT_REG]
    mov x0, kyogre.SYM_EXTERN
    mov x1, x27
    mov x2, x19
    mov x3, -1
    mov x4, x24
    // x5 = sline
    bl add_sym
    bl sym_ptr
    ldp x6, x9, [sp], 16
    str x9, [x28, kyogre.ST_ACT_REG]
    str x6, [x0, kyogre.SM_OBJ_META]
    b .stmt_loop
.err_exp_syn:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_exp_syn
    bl sys.diag_err
    b .skip_line
.err_obj_only:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_obj_only
    bl sys.diag_err
    b .stmt_loop
.err_ext_res:
    mov x0, x24
    mov x1, x5
    adr x2, .m_res_name
    bl sys.diag_err
    b .skip_line
.err_ext_conf:
    mov x0, x24
    mov x1, x5
    adr x2, .m_ext_conf
    bl sys.diag_err
    b .stmt_loop

.err_bad_start:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_bad_st
    bl sys.diag_err
.skip_line:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    bl skip_eol
    b .stmt_loop

.done:
    ldr x6, [sp, 176]
    ldr x7, [x6, frames.FR_ACTIVE]
    cbz x7, .done_chk_reg
    mov x0, x24
    ldr x1, [x6, frames.FR_LINE]
    adr x2, .m_fr_eof
    bl sys.diag_err
    str xzr, [x28, kyogre.ST_ACT_FRAME]
.done_chk_reg:
    ldr x6, [sp, 152]
    cmp x6, 0
    b.lt .done_chk_cond
    mov x0, x24
    ldr x1, [sp, 168]
    adr x2, .m_reg_eof
    bl sys.diag_err
    mov x6, -1
    str x6, [x28, kyogre.ST_ACT_REG]
.done_chk_cond:
    ldr x5, [sp, 128]
    cbz x5, .done_ok
    sub x5, x5, 1
    ldr x6, [sp, 120]
    mov x8, CF_SIZE
    madd x6, x5, x8, x6
    mov x0, x24
    ldr x1, [x6, CF_LINE]
    adr x2, .m_cond_eof
    bl sys.diag_err
.done_ok:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 208
    ret

.kw_do:        byte "do", 0
.kw_bits:      byte "bits", 0
.kw_org:       byte "org", 0
.kw_byte:      byte "byte", 0
.kw_cstr:      byte "cstr", 0
.kw_word:      byte "word", 0
.kw_dword:     byte "dword", 0
.kw_qword:     byte "qword", 0
.kw_f32:       byte "f32", 0
.kw_f64:       byte "f64", 0
.kw_fill:      byte "fill", 0
.kw_align:     byte "align", 0
.kw_padto:     byte "padto", 0
.kw_reserve:   byte "reserve", 0
.kw_include:   byte "include", 0
.kw_import:    byte "import", 0
.kw_region:    byte "region", 0
.kw_emit:      byte "emit", 0
.kw_once:      byte "once", 0
.kw_as:        byte "as", 0
.kw_struct:    byte "struct", 0
.kw_enum:      byte "enum", 0
.kw_assert:    byte "assert", 0
.kw_contract:  byte "contract", 0
.kw_frame:     byte "frame", 0
.kw_shader:    byte "shader", 0
.kw_export:    byte "export", 0
.kw_extern:    byte "extern", 0
.kw_alias:     byte "alias", 0
.kw_dll_imp:   byte "dll_import", 0
.m_alias_syn:  byte "malformed 'alias' directive (expected: alias <name> = [<mod>.]<target>)", 0
.ka_function:  byte "function", 0
.ka_object:    byte "object", 0
.ka_weak:      byte "weak", 0
.ka_hidden:    byte "hidden", 0
.m_org_obj:    byte "'org' is not allowed in '--format elf64-obj' output", 0
.m_in_nobits:  byte "initialized data or instructions are not allowed inside a 'nobits' region", 0
.m_nobits_fill: byte "non-zero fill byte is not allowed inside a 'nobits' region", 0
.m_exp_syn:    byte "malformed 'export' or 'extern' directive", 0
.m_obj_only:   byte "'export'/'extern' requires '--format elf64-obj'", 0
.m_ext_conf:   byte "conflicting 'extern' declaration", 0
.kw_if_arch:   byte "if_arch", 0
.kw_eif_arch:  byte "elseif_arch", 0
.kw_if_abi:    byte "if_abi", 0
.kw_eif_abi:   byte "elseif_abi", 0
.kw_if_const:  byte "if_const", 0
.kw_eif_const: byte "elseif_const", 0
.kw_else:      byte "else", 0
.kw_end:       byte "end", 0
.m_cond_eif:   byte "elseif_arch/elseif_const without matching open conditional", 0
.m_cond_else:  byte "else without matching open conditional", 0
.m_cond_end:   byte "end without matching open conditional or region", 0
.m_cond_eof:   byte "unterminated conditional block before EOF", 0
.m_imp_placed: byte "placed statement or label is not allowed outside a 'region' in an imported module", 0
.m_imp_str:    byte "'import' expects a quoted file path", 0
.m_imp_in_reg: byte "'import' is not allowed inside a 'region' block", 0
.m_reg_nest:   byte "nested 'region' blocks are not allowed", 0
.m_reg_name:   byte "expected valid region name after 'region'", 0
.m_reg_reopen: byte "cannot reopen region after it has already been emitted", 0
.m_reg_eof:    byte "unterminated 'region' block before EOF", 0
.m_emit_syn:   byte "'emit' expects a region name (e.g. 'emit mod.text' or 'emit text')", 0
.m_emit_mod:   byte "unknown module in 'emit'", 0
.m_emit_reg:   byte "unknown region in 'emit'", 0
.m_emit_self:  byte "cannot emit a region inside itself", 0
.m_emit_dup:   byte "region has already been emitted", 0
.m_ct_eof:     byte "unterminated 'contract' block before EOF", 0
.m_fr_nest:    byte "nested 'frame' blocks are not allowed", 0
.m_fr_eof:     byte "unterminated 'frame' block before EOF", 0

.m_res_name:  byte "reserved register or directive name cannot be defined", 0
.m_dup_name:  byte "duplicate label or constant definition", 0
.m_loc_early: byte "local label before first ordinary label", 0
.m_bits_a64:  byte "aarch64 only supports 'bits 64'", 0
.m_bits_bad:  byte "invalid bits mode (expected 16, 32, or 64)", 0
.m_org_root:  byte "'org' is only allowed in the root file", 0
.m_org_dup:   byte "'org' is allowed only once", 0
.m_org_late:  byte "'org' must appear before the first label, included file, or emitted byte", 0
.m_org_rng:   byte "'org' address out of 64-bit unsigned range", 0
.m_lay_neg:   byte "layout directive argument must be nonnegative", 0
.m_pow2:      byte "'align' boundary must be a positive power of two", 0
.m_fill_rng:  byte "fill value out of byte range [-128, 255]", 0
.m_inc_str:   byte "'include' expects a quoted file path", 0
.m_bad_st:    byte "unexpected token at start of statement", 0

align 4
// parse_data_stmt(x0=width, x1=toks, x2=ntoks, x3=pos_ptr, x4=file, x5=line, x6=mid, x7=scope)
parse_data_stmt:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // x27 saved, x6=mid at [sp,88]
    mov x19, x0                 // width
    mov x20, x1                 // toks
    mov x21, x2                 // ntoks
    mov x22, x3                 // pos_ptr
    mov x23, x4                 // file
    mov x24, x5                 // line
    str x7, [sp, -16]!          // scope at [sp]

    // Allocate up to 256 DataItems per directive
    mov x0, 256 * kyogre.DI_SIZE
    bl sys.alloc
    mov x25, x0                 // items[]
    mov x26, 0                  // count

    ldr x8, [x22]
    cmp x8, x21
    b.ge .err_empty
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_NEWLINE
    b.eq .err_empty
    cmp x9, kyogre.TOK_EOF
    b.eq .err_empty

.item_loop:
    ldr x8, [x22]
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    mov x27, x0                 // tok*
    ldr x9, [x27, kyogre.TK_KIND]
    mov x10, kyogre.DI_SIZE
    madd x10, x26, x10, x25     // &items[count]
    cmp x9, kyogre.TOK_STRING
    b.eq .is_str

    // Expression item
    str x10, [sp, -16]!
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    bl expr.parse
    ldr x10, [sp], 16
    cbz x0, .fail_skip
    str xzr, [x10, kyogre.DI_KIND]
    ldr x11, [x27, kyogre.TK_LINE]
    str x11, [x10, kyogre.DI_LINE]
    str x0,  [x10, kyogre.DI_PTR]
    add x26, x26, 1
    b .chk_comma

.is_str:
    cmp x19, 1
    b.hi .err_str_w
    mov x11, 1
    str x11, [x10, kyogre.DI_KIND]
    ldr x11, [x27, kyogre.TK_LINE]
    str x11, [x10, kyogre.DI_LINE]
    ldr x11, [x27, kyogre.TK_TEXT]
    str x11, [x10, kyogre.DI_PTR]
    ldr x11, [x27, kyogre.TK_LO]
    str x11, [x10, kyogre.DI_LEN]
    add x26, x26, 1
    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]

.chk_comma:
    ldr x8, [x22]
    cmp x8, x21
    b.ge .finish
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
    b.ne .finish
    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]
    b .item_loop

.finish:
    // If x19 == 0 (cstr), append trailing NUL byte and set width = 1
    cbnz x19, .fin_w_ok
    mov x10, kyogre.DI_SIZE
    madd x10, x26, x10, x25
    mov x11, 1
    str x11, [x10, kyogre.DI_KIND]
    str x24, [x10, kyogre.DI_LINE]
    adr x11, .cstr_nul
    str x11, [x10, kyogre.DI_PTR]
    mov x11, 1
    str x11, [x10, kyogre.DI_LEN]
    add x26, x26, 1
    mov x19, 1
.fin_w_ok:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    bl expect_eol
    bl mark_org_blocked
    ldr x4, [sp]                // scope
    ldr x3, [sp, 104]           // mid (88 + 16)
    mov x0, kyogre.STMT_DATA
    mov x1, x23
    mov x2, x24
    mov x5, 64
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    str x25, [x0, kyogre.SN_ARG2]
    str x26, [x0, kyogre.SN_ARG3]
    b .ret

.err_empty:
    mov x0, x23
    mov x1, x24
    adr x2, .m_empty
    bl sys.diag_err
    b .fail_skip
.err_str_w:
    mov x0, x23
    ldr x1, [x27, kyogre.TK_LINE]
    adr x2, .m_str_w
    bl sys.diag_err
.fail_skip:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl skip_eol
.ret:
    add sp, sp, 16
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.m_empty: byte "data directive requires at least one value", 0
.cstr_nul: byte 0
.m_str_w: byte "string literals are only allowed in 'byte' directives", 0

align 4
// parse_float_data_stmt(x0=width(4|8), x1=toks, x2=ntoks, x3=pos_ptr, x4=file, x5=line, x6=mid, x7=scope)
parse_float_data_stmt:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // mid at [sp, 88]
    str x7, [sp, 96]            // scope at [sp, 96]
    mov x19, x0                 // width (4 or 8)
    mov x20, x1                 // toks
    mov x21, x2                 // ntoks
    mov x22, x3                 // pos_ptr
    mov x23, x4                 // file
    mov x24, x5                 // line

    mov x0, 256 * kyogre.DI_SIZE
    bl sys.alloc
    mov x25, x0                 // items[]
    mov x26, 0                  // count

    ldr x8, [x22]
    cmp x8, x21
    b.ge .pf_empty
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_NEWLINE
    b.eq .pf_empty
    cbz x9, .pf_empty

.pf_lp:
    mov x27, 0                  // neg = 0
    ldr x8, [x22]
    cmp x8, x21
    b.ge .pf_bad
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_MINUS
    b.eq .pf_neg
    cmp x9, kyogre.TOK_PLUS
    b.ne .pf_val
    b .pf_sgn_adv
.pf_neg:
    mov x27, 1
.pf_sgn_adv:
    add x8, x8, 1
    str x8, [x22]
    cmp x8, x21
    b.ge .pf_bad
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]

.pf_val:
    str x0, [sp, 104]           // save tok*
    cmp x9, kyogre.TOK_FLOAT
    b.eq .pf_float
    cmp x9, kyogre.TOK_INT
    b.eq .pf_int
    cmp x9, kyogre.TOK_IDENT
    b.ne .pf_bad

    // inf / nan
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .s_inf
    bl sys.strcaseeq
    cbnz x0, .pf_inf
    ldr x0, [sp, 104]
    ldr x0, [x0, kyogre.TK_TEXT]
    adr x1, .s_nan
    bl sys.strcaseeq
    cbz x0, .pf_bad
    cmp x19, 4
    b.eq .pf_nan32
    movz x0, 0x7ff8, lsl 48
    b .pf_sgn
.pf_nan32:
    movz x0, 0x7fc0, lsl 16
    b .pf_sgn
.pf_inf:
    cmp x19, 4
    b.eq .pf_inf32
    movz x0, 0x7ff0, lsl 48
    b .pf_sgn
.pf_inf32:
    movz x0, 0x7f80, lsl 16
    b .pf_sgn

.pf_float:
    ldr x0, [x0, kyogre.TK_TEXT]
    cmp x19, 4
    cset x1, eq                 // is_f32
    bl ieee.parse_float_bits
    cbz x1, .pf_bad
    b .pf_sgn

.pf_int:
    ldr x0, [x0, kyogre.TK_LO]
    cmp x19, 4
    cset x1, eq
    mov x2, 0
    bl ieee.u64_to_fp_bits

.pf_sgn:
    cbz x27, .pf_emit_item
    cmp x19, 4
    b.eq .pf_s32
    eor x0, x0, 1 << 63
    b .pf_emit_item
.pf_s32:
    eor x0, x0, 1 << 31

.pf_emit_item:
    // Wrap raw IEEE-754 bits in EXPR_INT
    str x0, [sp, -16]!
    mov x0, kyogre.EX_SIZE
    bl sys.alloc
    ldr x4, [sp], 16
    mov x5, kyogre.EXPR_INT
    str x5, [x0, kyogre.EX_KIND]
    ldr x6, [sp, 104]
    ldr x6, [x6, kyogre.TK_LINE]
    str x6, [x0, kyogre.EX_LINE]
    str x4, [x0, kyogre.EX_LO]
    str xzr, [x0, kyogre.EX_HI]
    str x23, [x0, kyogre.EX_FILE]

    mov x10, kyogre.DI_SIZE
    madd x10, x26, x10, x25
    str xzr, [x10, kyogre.DI_KIND]
    str x6,  [x10, kyogre.DI_LINE]
    str x0,  [x10, kyogre.DI_PTR]
    add x26, x26, 1

    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]
    cmp x8, x21
    b.ge .pf_done
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
    b.ne .pf_done
    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]
    b .pf_lp

.pf_done:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    mov x3, x23
    bl expect_eol
    bl mark_org_blocked
    mov x0, kyogre.STMT_DATA
    mov x1, x23
    mov x2, x24
    ldr x3, [sp, 88]            // mid
    ldr x4, [sp, 96]            // scope
    mov x5, 64
    bl add_stmt
    str x19, [x0, kyogre.SN_ARG1]
    str x25, [x0, kyogre.SN_ARG2]
    str x26, [x0, kyogre.SN_ARG3]
    b .pf_ret

.pf_empty:
    mov x0, x23
    mov x1, x24
    adr x2, .m_fempty
    bl sys.diag_err
    b .pf_skip
.pf_bad:
    mov x0, x23
    mov x1, x24
    adr x2, .m_fbad
    bl sys.diag_err
.pf_skip:
    mov x0, x20
    mov x1, x21
    mov x2, x22
    bl skip_eol
.pf_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret
.s_inf:    byte "inf", 0
.s_nan:    byte "nan", 0
.m_fempty: byte "f32/f64 directive requires at least one value", 0
.m_fbad:   byte "expected floating-point literal, integer, 'inf', or 'nan' in f32/f64", 0

align 4
// layout_address_regions() -> x0=ok
layout_address_regions:
    stp x29, x30, [sp, -96]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    ldr x19, [x28, kyogre.ST_REG_LEN]
    mov x20, 0
.lar_loop:
    cmp x20, x19
    b.ge .lar_ok
    mov x0, x20
    bl reg_ptr
    mov x21, x0
    ldr x0, [x21, kyogre.RG_ATTRS]
    tst x0, kyogre.REG_ATTR_ADDRESS
    b.eq .lar_next
    ldr x0, [x21, kyogre.RG_FROM_IMP]
    cbnz x0, .lar_next
    ldr x0, [x21, kyogre.RG_ADDR_EXPR]
    cbz x0, .lar_fail
    ldr x22, [x28, kyogre.ST_CUR_MOD]
    ldr x23, [x28, kyogre.ST_CUR_SCOPE]
    str x20, [x28, kyogre.ST_EVAL_REGION]
    ldr x1, [x21, kyogre.RG_ADDR_MOD]
    str x1, [x28, kyogre.ST_CUR_MOD]
    ldr x1, [x21, kyogre.RG_ADDR_SCOPE]
    str x1, [x28, kyogre.ST_CUR_SCOPE]
    bl expr.eval
    str x22, [x28, kyogre.ST_CUR_MOD]
    str x23, [x28, kyogre.ST_CUR_SCOPE]
    cbz x3, .lar_fail
    tst x2, kyogre.EVF_UNRES
    b.ne .lar_fail
    mov x24, x0                 // address cursor
    mov x25, x24                // base
    ldr x22, [x21, kyogre.RG_STMTS]
    ldr x23, [x21, kyogre.RG_STMT_LEN]
    mov x26, 0
.lar_stmt:
    cmp x26, x23
    b.ge .lar_reg_done
    mov x1, kyogre.SN_SIZE
    madd x27, x26, x1, x22
    ldr x0, [x27, kyogre.SN_KIND]
    cbnz x0, .lar_chk_res
    add x1, x26, 1
    cmp x1, x23
    b.ge .lar_set_label
    mov x2, kyogre.SN_SIZE
    madd x2, x1, x2, x22
    ldr x3, [x2, kyogre.SN_KIND]
    cmp x3, kyogre.STMT_RESERVE
    b.ne .lar_set_label
    ldr x3, [x2, kyogre.SN_ARG2]
    sub x4, x3, 1
    and x5, x24, x4
    cbz x5, .lar_set_label
    sub x24, x24, x5
    add x24, x24, x3
.lar_set_label:
    ldr x0, [x27, kyogre.SN_ARG1]
    bl sym_ptr
    str x24, [x0, kyogre.SM_ADDR]
    mov x1, 1
    str x1, [x0, kyogre.SM_ADDR_DEF]
    str x24, [x27, kyogre.SN_OFFSET]
    b .lar_stmt_next
.lar_chk_res:
    cmp x0, kyogre.STMT_RESERVE
    b.ne .lar_fail
    ldr x0, [x27, kyogre.SN_ARG2]
    sub x1, x0, 1
    and x2, x24, x1
    cbz x2, .lar_res_size
    sub x24, x24, x2
    add x24, x24, x0
.lar_res_size:
    ldr x0, [x27, kyogre.SN_ARG1]
    str x24, [x27, kyogre.SN_OFFSET]
    str x0, [x27, kyogre.SN_SIZE_B]
    add x24, x24, x0
.lar_stmt_next:
    add x26, x26, 1
    b .lar_stmt
.lar_reg_done:
    sub x0, x24, x25
    str x0, [x21, kyogre.RG_DATA_LEN]
.lar_next:
    add x20, x20, 1
    b .lar_loop
.lar_ok:
    mov x0, 1
    b .lar_ret
.lar_fail:
    mov x0, 0
.lar_ret:
    mov x1, -1
    str x1, [x28, kyogre.ST_EVAL_REGION]
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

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
    mov x0, MOD_MAX * kyogre.MOD_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_MODS]
    mov x0, SYM_MAX * kyogre.SM_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_SYMS]
    movi x0, STMT_MAX * kyogre.SN_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_STMTS]
    movi x0, REG_MAX * kyogre.RG_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_REGIONS]
    mov x0, shdr.SHADER_INIT * shdr.SD_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_SHADERS]
    str xzr, [x28, kyogre.ST_SHADER_LEN]
    mov x0, shdr.SHADER_INIT
    str x0, [x28, kyogre.ST_SHADER_CAP]
    movz x0, (4096 * kyogre.ED_SIZE) & 0xffff
    movk x0, (4096 * kyogre.ED_SIZE) >> 16, lsl 16
    bl sys.alloc
    str x0, [x28, kyogre.ST_EXPORTS]
    mov x0, SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, kyogre.ST_SYM_HT]
    mov x0, SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, kyogre.ST_LOC_HT]
    mov x0, -1
    str x0, [x28, kyogre.ST_ACT_REG]
    str x0, [x28, kyogre.ST_EMIT_REG]
    str x0, [x28, kyogre.ST_EV_RSYM]
    str x0, [x28, kyogre.ST_EV_RREG]

    // Parse root file (default bits = 64)
    mov x0, x19
    mov x1, x19
    mov x2, 0
    mov x3, 64
    mov x4, 1
    bl parse_include
    cbz x0, .fail
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
    cbnz x0, .fail

    ldr x0, [x28, kyogre.ST_OUT_FMT]
    cmp x0, kyogre.FMT_ELF64_OBJ
    b.ne .raw_layout
    bl layout_and_emit_obj
    b .ret
.raw_layout:

    // ---- Layout & Relaxation Passes ----
    mov x19, 0                  // pass = 0
.pass_loop:
    cmp x19, 64
    b.ge .err_conv
    bl reset_const_caches
    cmp x19, 0
    cset x0, eq
    str x0, [x28, kyogre.ST_ALLOW_UNRES]

    mov x20, 0                  // cur_off
    mov x21, 0                  // any_changed
    mov x22, 0                  // i = 0
    ldr x23, [x28, kyogre.ST_STMT_LEN]
.lay_stmt:
    cmp x22, x23
    b.ge .lay_after
    mov x0, x22
    bl stmt_ptr
    mov x24, x0                 // Stmt*
    ldr x1, [x24, kyogre.SN_SRC_REG]
    str x1, [x28, kyogre.ST_EVAL_REGION]
    ldr x1, [x24, kyogre.SN_OFFSET]
    cmp x1, x20
    b.eq .off_same
    str x20, [x24, kyogre.SN_OFFSET]
    mov x21, 1
.off_same:
    ldr x2, [x24, kyogre.SN_KIND]
    mov x25, 0                  // sz

    cmp x2, kyogre.STMT_LABEL
    b.eq .l_label
    cmp x2, kyogre.STMT_ANCHOR
    b.eq .l_sz_done
    cmp x2, kyogre.STMT_DATA
    b.eq .l_data
    cmp x2, kyogre.STMT_FILL
    b.eq .l_fill
    cmp x2, kyogre.STMT_ALIGN
    b.eq .l_align
    cmp x2, kyogre.STMT_PADTO
    b.eq .l_padto
    // STMT_INSN
    ldr x3, [x28, kyogre.ST_ARCH]
    cmp x3, kyogre.ARCH_AARCH64
    b.ne .l_x86_insn
    mov x25, 4
    b .l_sz_done
.l_x86_insn:
    ldr x3, [x24, kyogre.SN_FRAME_ID]
    str x3, [x28, kyogre.ST_EVAL_FRAME]
    mov x0, x24
    mov x1, 0                   // emit_mode = 0 (size only)
    bl x86_enc.encode_stmt
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    cbz x1, .fail               // x1 = ok
    mov x25, x0                 // x0 = size
    b .l_sz_done

.l_label:
    ldr x0, [x24, kyogre.SN_ARG1]
    bl sym_ptr
    ldr x3, [x28, kyogre.ST_ORG]
    add x3, x3, x20
    ldr x4, [x0, kyogre.SM_ADDR_DEF]
    cbz x4, .lbl_upd
    ldr x5, [x0, kyogre.SM_ADDR]
    cmp x5, x3
    b.eq .l_sz_done
.lbl_upd:
    str x3, [x0, kyogre.SM_ADDR]
    mov x4, 1
    str x4, [x0, kyogre.SM_ADDR_DEF]
    mov x21, 1
    b .l_sz_done

.l_data:
    ldr x3, [x24, kyogre.SN_ARG1] // width
    ldr x4, [x24, kyogre.SN_ARG2] // items
    ldr x5, [x24, kyogre.SN_ARG3] // count
    mov x6, 0
.ld_loop:
    cmp x6, x5
    b.ge .l_sz_done
    mov x7, kyogre.DI_SIZE
    madd x7, x6, x7, x4
    ldr x8, [x7, kyogre.DI_KIND]
    cbnz x8, .ld_str
    add x25, x25, x3
    b .ld_nx
.ld_str:
    ldr x8, [x7, kyogre.DI_LEN]
    add x25, x25, x8
.ld_nx:
    add x6, x6, 1
    b .ld_loop

.l_fill:
    ldr x25, [x24, kyogre.SN_ARG1]
    b .l_sz_done

.l_align:
    ldr x3, [x24, kyogre.SN_ARG1]
    ldr x4, [x28, kyogre.ST_ORG]
    add x4, x4, x20
    sub x5, x3, 1
    and x6, x4, x5
    cbz x6, .l_sz_done
    sub x25, x3, x6
    b .l_sz_done

.l_padto:
    ldr x3, [x24, kyogre.SN_ARG1]
    cmp x20, x3
    b.hi .l_sz_done
    sub x25, x3, x20

.l_sz_done:
    ldr x1, [x24, kyogre.SN_SIZE_B]
    cmp x1, x25
    b.eq .sz_same
    str x25, [x24, kyogre.SN_SIZE_B]
    mov x21, 1
.sz_same:
    add x20, x20, x25
    add x22, x22, 1
    b .lay_stmt

.lay_after:
    bl layout_address_regions
    cbz x0, .fail
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
    cbnz x0, .fail

    // For AArch64, all sizes are fixed so pass 0 already placed every label!
    ldr x0, [x28, kyogre.ST_ARCH]
    cmp x0, kyogre.ARCH_AARCH64
    b.eq .emit_pass

    // For x86: check ALL automatic short branches against THIS SAME layout and widen overflowing ones
    bl reset_const_caches
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    mov x26, 0                  // any_widened
    mov x22, 0
.widen_loop:
    cmp x22, x23
    b.ge .widen_done
    mov x0, x22
    bl stmt_ptr
    mov x24, x0
    ldr x2, [x24, kyogre.SN_KIND]
    cmp x2, kyogre.STMT_INSN
    b.ne .w_nx
    ldr x2, [x24, kyogre.SN_ARG2] // relaxed_wide
    cbnz x2, .w_nx
    ldr x3, [x24, kyogre.SN_FRAME_ID]
    str x3, [x28, kyogre.ST_EVAL_FRAME]
    mov x0, x24
    mov x1, 0                   // emit_mode = 0
    bl x86_enc.encode_stmt
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    // returns x0=size, x1=ok, x2=needs_widen
    cbz x1, .fail
    cbz x2, .w_nx
    mov x3, 1
    str x3, [x24, kyogre.SN_ARG2]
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
    bl reset_const_caches
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    str xzr, [x28, kyogre.ST_OUT_LEN]

    mov x22, 0
    ldr x23, [x28, kyogre.ST_STMT_LEN]
.em_loop:
    cmp x22, x23
    b.ge .em_check_consts
    mov x0, x22
    bl stmt_ptr
    mov x24, x0
    ldr x3, [x24, kyogre.SN_SRC_REG]
    str x3, [x28, kyogre.ST_EVAL_REGION]
    ldr x3, [x24, kyogre.SN_FRAME_ID]
    str x3, [x28, kyogre.ST_EVAL_FRAME]
    do
        let stmt @ x24, kind @ x2, arch @ x3
        kind = mem64[stmt + kyogre.Stmt.kind]
        match kind
        when 0, kyogre.StmtKind.ANCHOR goto .em_nx
        when kyogre.StmtKind.DATA goto .em_data
        when kyogre.StmtKind.FILL goto .em_fill
        when kyogre.StmtKind.ALIGN goto .em_align
        when kyogre.StmtKind.PADTO goto .em_padto
        when kyogre.StmtKind.RESERVE goto .em_nx
        end

        // STMT_INSN
        arch = mem64[x28 + kyogre.State.arch]
        match arch
        when kyogre.ARCH_AARCH64 goto .em_a64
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
    ldr x3, [x24, kyogre.SN_MOD]
    str x3, [x28, kyogre.ST_CUR_MOD]
    ldr x3, [x24, kyogre.SN_SCOPE]
    str x3, [x28, kyogre.ST_CUR_SCOPE]
    ldr x3, [x28, kyogre.ST_ORG]
    ldr x4, [x28, kyogre.ST_OUT_LEN]
    add x3, x3, x4
    str x3, [x28, kyogre.ST_CUR_DOLLAR]

    ldr x19, [x24, kyogre.SN_ARG1] // width
    ldr x20, [x24, kyogre.SN_ARG2] // items
    ldr x21, [x24, kyogre.SN_ARG3] // count
    mov x25, 0
.emd_loop:
    cmp x25, x21
    b.ge .em_nx
    mov x26, kyogre.DI_SIZE
    madd x26, x25, x26, x20
    ldr x0, [x26, kyogre.DI_KIND]
    cbnz x0, .emd_str
    ldr x0, [x26, kyogre.DI_PTR]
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
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x26, kyogre.DI_LINE]
    adr x2, .m_data_ovf
    bl sys.diag_err
    b .emd_nx
.emd_str:
    ldr x0, [x26, kyogre.DI_PTR]
    ldr x1, [x26, kyogre.DI_LEN]
    bl sys.out_bytes
.emd_nx:
    add x25, x25, 1
    b .emd_loop

.em_fill:
    ldr x0, [x24, kyogre.SN_ARG2]
    ldr x1, [x24, kyogre.SN_ARG1]
    bl sys.out_fill
    b .em_nx

.em_align:
    ldr x3, [x24, kyogre.SN_ARG1]
    ldr x4, [x28, kyogre.ST_ORG]
    ldr x5, [x28, kyogre.ST_OUT_LEN]
    add x4, x4, x5
    sub x6, x3, 1
    and x7, x4, x6
    cbz x7, .em_nx
    sub x1, x3, x7
    ldr x0, [x24, kyogre.SN_ARG2]
    bl sys.out_fill
    b .em_nx

.em_padto:
    ldr x3, [x24, kyogre.SN_ARG1]
    ldr x4, [x28, kyogre.ST_OUT_LEN]
    cmp x4, x3
    b.hi .em_pad_ov
    sub x1, x3, x4
    ldr x0, [x24, kyogre.SN_ARG2]
    bl sys.out_fill
    b .em_nx
.em_pad_ov:
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, .m_pad_ov
    bl sys.diag_err

.em_nx:
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    add x22, x22, 1
    b .em_loop

.em_check_consts:
    // Validate unused constants for cycles/unresolved refs
    mov x22, 0
    ldr x23, [x28, kyogre.ST_SYM_LEN]
.cc_loop:
    cmp x22, x23
    b.ge .em_done
    mov x0, x22
    bl sym_ptr
    mov x24, x0
    ldr x1, [x24, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_CONST
    b.ne .cc_nx
    ldr x1, [x24, kyogre.SM_EVAL_ST]
    cbnz x1, .cc_nx
    ldr x1, [x24, kyogre.SM_REG_IDX]
    cmp x1, 0
    b.lt .cc_do
    mov x0, x1
    bl reg_ptr
    ldr x1, [x0, kyogre.RG_EMITTED]
    cbz x1, .cc_nx
.cc_do:
    mov x1, 1
    str x1, [x24, kyogre.SM_EVAL_ST]
    ldr x1, [x24, kyogre.SM_MOD]
    str x1, [x28, kyogre.ST_CUR_MOD]
    ldr x1, [x24, kyogre.SM_PARENT]
    str x1, [x28, kyogre.ST_CUR_SCOPE]
    ldr x0, [x24, kyogre.SM_ADDR_DEF]
    cmp x0, 0
    b.lt .cc_nodol
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    bl stmt_ptr
    ldr x1, [x0, kyogre.SN_OFFSET]
    ldr x2, [x28, kyogre.ST_ORG]
    add x1, x1, x2
    str x1, [x28, kyogre.ST_CUR_DOLLAR]
    b .cc_eval
.cc_nodol:
    mov x1, 1
    str x1, [x28, kyogre.ST_DOLLAR_INV]
.cc_eval:
    ldr x0, [x24, kyogre.SM_ADDR]
    bl expr.eval
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    cbz x3, .cc_fail
    str x0, [x24, kyogre.SM_CACHE_LO]
    str x1, [x24, kyogre.SM_CACHE_HI]
    str x2, [x24, kyogre.SM_CACHE_FLG]
    mov x4, 2
    str x4, [x24, kyogre.SM_EVAL_ST]
    b .cc_nx
.cc_fail:
    str xzr, [x24, kyogre.SM_EVAL_ST]
.cc_nx:
    add x22, x22, 1
    b .cc_loop

.em_done:
    bl validate_match_cases
    bl validate_asserts
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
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
.m_pad_ov:   byte "'padto' overrun: current file offset exceeds target offset", 0

align 4
// ---- Relocatable ELF64 Object Layout & Emission (--format elf64-obj) ----
apply_exports:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]

    mov x19, 0                  // i
    ldr x20, [x28, kyogre.ST_EXPORT_LEN]
.ae_lp:
    cmp x19, x20
    b.ge .ae_done
    ldr x21, [x28, kyogre.ST_EXPORTS]
    mov x4, kyogre.ED_SIZE
    madd x21, x19, x4, x21      // ExportDecl*
    ldr x0, [x21, kyogre.ED_MOD]
    ldr x1, [x21, kyogre.ED_NAME]
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .ae_undef
    bl sym_ptr
    mov x22, x0                 // Symbol*
    ldr x4, [x22, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_EXTERN
    b.eq .ae_ext
    ldr x5, [x22, kyogre.SM_OBJ_META]
    ldr x6, [x21, kyogre.ED_META]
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
    str x7, [x22, kyogre.SM_OBJ_META]
    b .ae_nx
.ae_undef:
    ldr x0, [x21, kyogre.ED_FILE]
    ldr x1, [x21, kyogre.ED_LINE]
    adr x2, .m_exp_undef
    bl sys.diag_err
    b .ae_nx
.ae_ext:
    ldr x0, [x21, kyogre.ED_FILE]
    ldr x1, [x21, kyogre.ED_LINE]
    adr x2, .m_exp_ext
    bl sys.diag_err
    b .ae_nx
.ae_conf:
    ldr x0, [x21, kyogre.ED_FILE]
    ldr x1, [x21, kyogre.ED_LINE]
    adr x2, .m_exp_conf
    bl sys.diag_err
.ae_nx:
    add x19, x19, 1
    b .ae_lp
.ae_done:
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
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
    ldr x20, [x28, kyogre.ST_REG_LEN]
.lo_mrk:
    cmp x19, x20
    b.ge .lo_chk_syms
    mov x0, x19
    bl reg_ptr
    ldr x4, [x0, kyogre.RG_FROM_IMP]
    cbnz x4, .lo_mrk_nx
    mov x4, 1
    str x4, [x0, kyogre.RG_EMITTED]
.lo_mrk_nx:
    add x19, x19, 1
    b .lo_mrk

.lo_chk_syms:
    // Validate exported labels live in emitted regions
    mov x19, 0
    ldr x20, [x28, kyogre.ST_SYM_LEN]
.lo_cs:
    cmp x19, x20
    b.ge .lo_chk_bits
    mov x0, x19
    bl sym_ptr
    mov x21, x0
    ldr x4, [x21, kyogre.SM_OBJ_META]
    tbz x4, 0, .lo_cs_nx
    ldr x4, [x21, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_ALIAS
    b.ne .lo_cs_chk_lbl
    mov x0, x19
    bl resolve_alias_sym
    cmp x0, 0
    b.lt .lo_cs_err
    bl sym_ptr
    mov x21, x0
    ldr x4, [x21, kyogre.SM_KIND]
.lo_cs_chk_lbl:
    cbnz x4, .lo_cs_nx          // SYM_LABEL == 0
    ldr x5, [x21, kyogre.SM_REG_IDX]
    cmp x5, 0
    b.lt .lo_cs_err
    mov x0, x5
    bl reg_ptr
    ldr x6, [x0, kyogre.RG_EMITTED]
    cbnz x6, .lo_cs_nx
.lo_cs_err:
    ldr x0, [x21, kyogre.SM_FILE]
    ldr x1, [x21, kyogre.SM_LINE]
    adr x2, .m_exp_unem
    bl sys.diag_err
.lo_cs_nx:
    add x19, x19, 1
    b .lo_cs

.lo_chk_bits:
    mov x19, 0
    ldr x20, [x28, kyogre.ST_REG_LEN]
.lo_cb_r:
    cmp x19, x20
    b.ge .lo_chk_err
    mov x0, x19
    bl reg_ptr
    ldr x4, [x0, kyogre.RG_EMITTED]
    cbz x4, .lo_cb_rnx
    ldr x21, [x0, kyogre.RG_STMTS]
    ldr x22, [x0, kyogre.RG_STMT_LEN]
    mov x23, 0
.lo_cb_s:
    cmp x23, x22
    b.ge .lo_cb_rnx
    mov x4, kyogre.SN_SIZE
    madd x24, x23, x4, x21
    ldr x5, [x24, kyogre.SN_KIND]
    cmp x5, kyogre.STMT_INSN
    b.ne .lo_cb_snx
    ldr x5, [x24, kyogre.SN_BITS]
    cmp x5, 64
    b.eq .lo_cb_snx
    ldr x0, [x24, kyogre.SN_FILE]
    ldr x1, [x24, kyogre.SN_LINE]
    adr x2, .m_obj_64
    bl sys.diag_err
.lo_cb_snx:
    add x23, x23, 1
    b .lo_cb_s
.lo_cb_rnx:
    add x19, x19, 1
    b .lo_cb_r

.lo_chk_err:
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
    cbnz x0, .lo_fail

    // ---- Multi-pass layout across emitted regions ----
    str xzr, [sp, 88]           // pass = 0
.lo_pass:
    ldr x4, [sp, 88]
    cmp x4, 64
    b.ge .lo_err_conv
    bl reset_const_caches
    ldr x4, [sp, 88]
    cmp x4, 0
    cset x0, eq
    str x0, [x28, kyogre.ST_ALLOW_UNRES]
    str xzr, [sp, 96]           // any_changed = 0

    mov x19, 0                  // ri
    ldr x20, [x28, kyogre.ST_REG_LEN]
.lo_rlp:
    cmp x19, x20
    b.ge .lo_after_lay
    mov x0, x19
    bl reg_ptr
    mov x21, x0                 // RegRec*
    ldr x4, [x21, kyogre.RG_EMITTED]
    cbz x4, .lo_rnx
    str x19, [x28, kyogre.ST_EMIT_REG]
    mov x22, 0                  // cur_off
    mov x23, 0                  // i
    ldr x24, [x21, kyogre.RG_STMT_LEN]
.lo_slp:
    cmp x23, x24
    b.ge .lo_rnx
    ldr x4, [x21, kyogre.RG_STMTS]
    mov x5, kyogre.SN_SIZE
    madd x25, x23, x5, x4       // Stmt*
    ldr x6, [x25, kyogre.SN_SRC_REG]
    str x6, [x28, kyogre.ST_EVAL_REGION]
    ldr x6, [x25, kyogre.SN_KIND]
    cbnz x6, .lo_pre_off
    add x7, x23, 1
    cmp x7, x24
    b.ge .lo_pre_off
    mov x8, kyogre.SN_SIZE
    ldr x9, [x21, kyogre.RG_STMTS]
    madd x9, x7, x8, x9
    ldr x8, [x9, kyogre.SN_KIND]
    cmp x8, kyogre.STMT_RESERVE
    b.ne .lo_pre_off
    ldr x8, [x9, kyogre.SN_ARG2]
    sub x9, x8, 1
    and x9, x22, x9
    cbz x9, .lo_pre_off
    sub x22, x22, x9
    add x22, x22, x8
.lo_pre_off:
    ldr x6, [x25, kyogre.SN_OFFSET]
    cmp x6, x22
    b.eq .lo_osame
    str x22, [x25, kyogre.SN_OFFSET]
    mov x6, 1
    str x6, [sp, 96]
.lo_osame:
    ldr x6, [x25, kyogre.SN_KIND]
    mov x26, 0                  // sz
    cbz x6, .lo_slbl
    cmp x6, kyogre.STMT_ANCHOR
    b.eq .lo_sanc
    cmp x6, kyogre.STMT_DATA
    b.eq .lo_sdat
    cmp x6, kyogre.STMT_FILL
    b.eq .lo_sfil
    cmp x6, kyogre.STMT_ALIGN
    b.eq .lo_saln
    cmp x6, kyogre.STMT_PADTO
    b.eq .lo_spad
    cmp x6, kyogre.STMT_RESERVE
    b.eq .lo_sreserve
    // STMT_INSN
    ldr x7, [x28, kyogre.ST_ARCH]
    cmp x7, kyogre.ARCH_AARCH64
    b.ne .lo_sx86
    mov x26, 4
    b .lo_szd
.lo_sx86:
    ldr x7, [x25, kyogre.SN_FRAME_ID]
    str x7, [x28, kyogre.ST_EVAL_FRAME]
    mov x0, x25
    mov x1, 0
    bl x86_enc.encode_stmt
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    cbz x1, .lo_fail_clr
    mov x26, x0
    b .lo_szd
.lo_slbl:
    add x1, x23, 1
    cmp x1, x24
    b.ge .lo_slbl_set
    mov x2, kyogre.SN_SIZE
    ldr x3, [x21, kyogre.RG_STMTS]
    madd x3, x1, x2, x3
    ldr x4, [x3, kyogre.SN_KIND]
    cmp x4, kyogre.STMT_RESERVE
    b.ne .lo_slbl_set
    ldr x4, [x3, kyogre.SN_ARG2]
    sub x5, x4, 1
    and x5, x22, x5
    cbz x5, .lo_slbl_set
    sub x22, x22, x5
    add x22, x22, x4
    str x22, [x25, kyogre.SN_OFFSET]
.lo_slbl_set:
    ldr x0, [x25, kyogre.SN_ARG1]
    bl sym_ptr
    str x19, [x0, kyogre.SM_REG_IDX]
    ldr x7, [x0, kyogre.SM_ADDR_DEF]
    cbz x7, .lo_lu
    ldr x8, [x0, kyogre.SM_ADDR]
    cmp x8, x22
    b.eq .lo_szd
.lo_lu:
    str x22, [x0, kyogre.SM_ADDR]
    mov x7, 1
    str x7, [x0, kyogre.SM_ADDR_DEF]
    str x7, [sp, 96]
    b .lo_szd
.lo_sanc:
    ldr x0, [x25, kyogre.SN_ARG1]
    cmp x0, 0
    b.lt .lo_szd
    bl sym_ptr
    str x19, [x0, kyogre.SM_REG_IDX]
    b .lo_szd
.lo_sdat:
    ldr x7, [x25, kyogre.SN_ARG1]
    ldr x8, [x25, kyogre.SN_ARG2]
    ldr x9, [x25, kyogre.SN_ARG3]
    mov x10, 0
.lo_sdl:
    cmp x10, x9
    b.ge .lo_szd
    mov x11, kyogre.DI_SIZE
    madd x11, x10, x11, x8
    ldr x12, [x11, kyogre.DI_KIND]
    cbnz x12, .lo_sds
    add x26, x26, x7
    b .lo_sdn
.lo_sds:
    ldr x12, [x11, kyogre.DI_LEN]
    add x26, x26, x12
.lo_sdn:
    add x10, x10, 1
    b .lo_sdl
.lo_sfil:
    ldr x26, [x25, kyogre.SN_ARG1]
    b .lo_szd
.lo_saln:
    ldr x7, [x25, kyogre.SN_ARG1]
    ldr x8, [x21, kyogre.RG_ALIGN]
    cmp x7, x8
    b.ls .lo_sa_ok
    str x7, [x21, kyogre.RG_ALIGN]
.lo_sa_ok:
    sub x8, x7, 1
    and x9, x22, x8
    cbz x9, .lo_szd
    sub x26, x7, x9
    b .lo_szd
.lo_sreserve:
    ldr x7, [x25, kyogre.SN_ARG2]
    sub x8, x7, 1
    and x8, x22, x8
    cbz x8, .lo_sr_size
    sub x8, x7, x8
    b .lo_sr_pad
.lo_sr_size:
    mov x8, 0
.lo_sr_pad:
    ldr x26, [x25, kyogre.SN_ARG1]
    add x26, x26, x8
    b .lo_szd
.lo_spad:
    ldr x7, [x25, kyogre.SN_ARG1]
    cmp x22, x7
    b.hi .lo_szd
    sub x26, x7, x22
.lo_szd:
    ldr x7, [x25, kyogre.SN_SIZE_B]
    cmp x7, x26
    b.eq .lo_szs
    str x26, [x25, kyogre.SN_SIZE_B]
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
    bl layout_address_regions
    cbz x0, .lo_fail
    mov x0, -1
    str x0, [x28, kyogre.ST_EMIT_REG]
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
    cbnz x0, .lo_fail

    // AArch64 converges on pass 0
    ldr x4, [x28, kyogre.ST_ARCH]
    cmp x4, kyogre.ARCH_AARCH64
    b.eq .lo_emit

    // x86 branch relaxation across emitted regions
    bl reset_const_caches
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    mov x27, 0                  // any_widened
    mov x19, 0
    ldr x20, [x28, kyogre.ST_REG_LEN]
.lo_wr:
    cmp x19, x20
    b.ge .lo_wdone
    mov x0, x19
    bl reg_ptr
    mov x21, x0
    ldr x4, [x21, kyogre.RG_EMITTED]
    cbz x4, .lo_wr_nx
    str x19, [x28, kyogre.ST_EMIT_REG]
    mov x23, 0
    ldr x24, [x21, kyogre.RG_STMT_LEN]
.lo_ws:
    cmp x23, x24
    b.ge .lo_wr_nx
    ldr x4, [x21, kyogre.RG_STMTS]
    mov x5, kyogre.SN_SIZE
    madd x25, x23, x5, x4
    ldr x6, [x25, kyogre.SN_KIND]
    cmp x6, kyogre.STMT_INSN
    b.ne .lo_ws_nx
    ldr x6, [x25, kyogre.SN_ARG2]
    cbnz x6, .lo_ws_nx
    ldr x7, [x25, kyogre.SN_FRAME_ID]
    str x7, [x28, kyogre.ST_EVAL_FRAME]
    mov x0, x25
    mov x1, 0
    bl x86_enc.encode_stmt
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    cbz x1, .lo_fail_clr
    cbz x2, .lo_ws_nx
    mov x6, 1
    str x6, [x25, kyogre.SN_ARG2]
    mov x27, 1
.lo_ws_nx:
    add x23, x23, 1
    b .lo_ws
.lo_wr_nx:
    add x19, x19, 1
    b .lo_wr

.lo_wdone:
    mov x0, -1
    str x0, [x28, kyogre.ST_EMIT_REG]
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
    bl reset_const_caches
    str xzr, [x28, kyogre.ST_ALLOW_UNRES]
    mov x19, 0                  // ri
    ldr x20, [x28, kyogre.ST_REG_LEN]
.lo_er:
    cmp x19, x20
    b.ge .lo_after_emit
    mov x0, x19
    bl reg_ptr
    mov x21, x0                 // RegRec*
    ldr x4, [x21, kyogre.RG_EMITTED]
    cbz x4, .lo_er_nx
    str x19, [x28, kyogre.ST_EMIT_REG]
    str xzr, [x28, kyogre.ST_OUT_LEN]
    str xzr, [x21, kyogre.RG_RELOC_LEN]
    str xzr, [x21, kyogre.RG_DATA_LEN]
    str xzr, [x21, kyogre.RG_DATA_BUF]
    mov x22, 0                  // cur_off
    mov x23, 0                  // i
    ldr x24, [x21, kyogre.RG_STMT_LEN]
.lo_es:
    cmp x23, x24
    b.ge .lo_er_fin
    ldr x4, [x21, kyogre.RG_STMTS]
    mov x5, kyogre.SN_SIZE
    madd x25, x23, x5, x4       // Stmt*
    ldr x6, [x25, kyogre.SN_SRC_REG]
    str x6, [x28, kyogre.ST_EVAL_REGION]
    str x22, [x28, kyogre.ST_CUR_STMT_OFF]
    ldr x6, [x25, kyogre.SN_FRAME_ID]
    str x6, [x28, kyogre.ST_EVAL_FRAME]
    ldr x6, [x25, kyogre.SN_KIND]
    cbz x6, .lo_es_nx           // STMT_LABEL == 0
    cmp x6, kyogre.STMT_ANCHOR
    b.eq .lo_es_nx
    cmp x6, kyogre.STMT_DATA
    b.eq .lo_edat
    cmp x6, kyogre.STMT_FILL
    b.eq .lo_efil
    cmp x6, kyogre.STMT_ALIGN
    b.eq .lo_ealn
    cmp x6, kyogre.STMT_PADTO
    b.eq .lo_epad
    cmp x6, kyogre.STMT_RESERVE
    b.eq .lo_eres
    // STMT_INSN
    ldr x7, [x28, kyogre.ST_ARCH]
    cmp x7, kyogre.ARCH_AARCH64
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
    ldr x6, [x25, kyogre.SN_MOD]
    str x6, [x28, kyogre.ST_CUR_MOD]
    ldr x6, [x25, kyogre.SN_SCOPE]
    str x6, [x28, kyogre.ST_CUR_SCOPE]
    str x22, [x28, kyogre.ST_CUR_DOLLAR]
    ldr x26, [x25, kyogre.SN_ARG1] // width
    ldr x27, [x25, kyogre.SN_ARG2] // items
    ldr x6,  [x25, kyogre.SN_ARG3] // count
    str x6,  [sp, 96]
    str xzr, [sp, 104]          // j = 0
.lo_edl:
    ldr x6, [sp, 104]
    ldr x7, [sp, 96]
    cmp x6, x7
    b.ge .lo_es_nx
    mov x8, kyogre.DI_SIZE
    madd x8, x6, x8, x27        // DataItem*
    ldr x9, [x8, kyogre.DI_KIND]
    cbnz x9, .lo_ed_str
    str x8, [sp, -16]!
    ldr x0, [x8, kyogre.DI_PTR]
    bl expr.eval
    ldr x8, [sp], 16
    cbz x3, .lo_ed_nx
    // Check reloc operator / relocatable symbol
    ldr x9, [x28, kyogre.ST_EV_ROP]
    cbnz x9, .lo_ed_rop_err
    ldr x9, [x28, kyogre.ST_EV_RSYM]
    cmp x9, 0
    b.lt .lo_ed_lit
    // Data relocation: require width 4 or 8
    cmp x26, 4
    b.eq .lo_ed_rel4
    cmp x26, 8
    b.ne .lo_ed_rw_err
    ldr x10, [x28, kyogre.ST_ARCH]
    mov x1, elf64_obj.R_X86_64_64
    mov x11, elf64_obj.R_AARCH64_ABS64
    cmp x10, kyogre.ARCH_AARCH64
    csel x1, x11, x1, eq
    mov x0, x22
    mov x2, x9
    ldr x3, [x28, kyogre.ST_EV_RADD]
    bl emit_obj_reloc
    mov x0, 0
    bl sys.out_push_u64
    add x22, x22, 8
    b .lo_ed_nx
.lo_ed_rel4:
    ldr x10, [x28, kyogre.ST_ARCH]
    mov x1, elf64_obj.R_X86_64_32
    mov x11, elf64_obj.R_AARCH64_ABS32
    cmp x10, kyogre.ARCH_AARCH64
    csel x1, x11, x1, eq
    mov x0, x22
    mov x2, x9
    ldr x3, [x28, kyogre.ST_EV_RADD]
    bl emit_obj_reloc
    mov x0, 0
    bl sys.out_push_u32
    add x22, x22, 4
    b .lo_ed_nx
.lo_ed_rop_err:
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x8, kyogre.DI_LINE]
    adr x2, .m_dat_rop
    bl sys.diag_err
    b .lo_ed_nx
.lo_ed_rw_err:
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x8, kyogre.DI_LINE]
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
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x8, kyogre.DI_LINE]
    adr x2, .m_lo_ovf
    bl sys.diag_err
    b .lo_ed_nx
.lo_ed_str:
    ldr x0, [x8, kyogre.DI_PTR]
    ldr x1, [x8, kyogre.DI_LEN]
    add x22, x22, x1
    bl sys.out_bytes
.lo_ed_nx:
    ldr x6, [sp, 104]
    add x6, x6, 1
    str x6, [sp, 104]
    b .lo_edl

.lo_efil:
    ldr x6, [x25, kyogre.SN_ARG1]
    ldr x7, [x21, kyogre.RG_ATTRS]
    tbnz x7, 3, .lo_ef_nb
    ldr x0, [x25, kyogre.SN_ARG2]
    mov x1, x6
    bl sys.out_fill
.lo_ef_nb:
    add x22, x22, x6
    b .lo_es_nx

.lo_ealn:
    ldr x6, [x25, kyogre.SN_ARG1]
    sub x7, x6, 1
    and x8, x22, x7
    cbz x8, .lo_es_nx
    sub x9, x6, x8
    ldr x7, [x21, kyogre.RG_ATTRS]
    tbnz x7, 3, .lo_ea_nb
    ldr x0, [x25, kyogre.SN_ARG2]
    mov x1, x9
    str x9, [sp, -16]!
    bl sys.out_fill
    ldr x9, [sp], 16
.lo_ea_nb:
    add x22, x22, x9
    b .lo_es_nx

.lo_epad:
    ldr x6, [x25, kyogre.SN_ARG1]
    cmp x22, x6
    b.hi .lo_epad_ov
    sub x9, x6, x22
    ldr x7, [x21, kyogre.RG_ATTRS]
    tbnz x7, 3, .lo_ep_nb
    ldr x0, [x25, kyogre.SN_ARG2]
    mov x1, x9
    str x9, [sp, -16]!
    bl sys.out_fill
    ldr x9, [sp], 16
.lo_ep_nb:
    add x22, x22, x9
    b .lo_es_nx
.lo_epad_ov:
    ldr x0, [x25, kyogre.SN_FILE]
    ldr x1, [x25, kyogre.SN_LINE]
    adr x2, .m_lo_pad
    bl sys.diag_err

.lo_eres:
    ldr x6, [x25, kyogre.SN_OFFSET]
    cmp x22, x6
    csel x22, x6, x22, lt
    ldr x6, [x25, kyogre.SN_ARG1]
    add x22, x22, x6
.lo_es_nx:
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
    add x23, x23, 1
    b .lo_es

.lo_er_fin:
    // Save region payload (copy ST_OUT_BUF[0..len) into arena if non-nobits, else store cur_off)
    ldr x4, [x21, kyogre.RG_ATTRS]
    tbnz x4, 3, .lo_fin_nb
    ldr x5, [x28, kyogre.ST_OUT_LEN]
    str x5, [x21, kyogre.RG_DATA_LEN]
    cbz x5, .lo_sym_sz
    mov x0, x5
    bl sys.alloc
    str x0, [x21, kyogre.RG_DATA_BUF]
    ldr x1, [x28, kyogre.ST_OUT_BUF]
    ldr x2, [x21, kyogre.RG_DATA_LEN]
    mov x3, 0
.lo_cp:
    cmp x3, x2
    b.ge .lo_sym_sz
    ldrb w4, [x1, x3]
    strb w4, [x0, x3]
    add x3, x3, 1
    b .lo_cp
.lo_fin_nb:
    str x22, [x21, kyogre.RG_DATA_LEN]

.lo_sym_sz:
    // Compute per-symbol byte size within this region
    mov x23, 0
.lo_ss_i:
    cmp x23, x24
    b.ge .lo_er_nx
    ldr x4, [x21, kyogre.RG_STMTS]
    mov x5, kyogre.SN_SIZE
    madd x25, x23, x5, x4
    ldr x6, [x25, kyogre.SN_KIND]
    cmp x6, kyogre.STMT_LABEL
    b.ne .lo_ss_inx
    ldr x0, [x25, kyogre.SN_ARG1]
    bl sym_ptr
    mov x26, x0                 // Symbol*
    ldr x6, [x26, kyogre.SM_KIND]
    cbnz x6, .lo_ss_inx         // SYM_LABEL == 0
    ldr x27, [x25, kyogre.SN_OFFSET] // st_off
    mov x9, x22                 // next_off = cur_off
    add x10, x23, 1             // j = i + 1
.lo_ss_j:
    cmp x10, x24
    b.ge .lo_ss_set
    ldr x4, [x21, kyogre.RG_STMTS]
    mov x5, kyogre.SN_SIZE
    madd x11, x10, x5, x4
    ldr x6, [x11, kyogre.SN_KIND]
    cmp x6, kyogre.STMT_LABEL
    b.ne .lo_ss_jnx
    ldr x0, [x11, kyogre.SN_ARG1]
    stp x9, x10, [sp, -32]!
    str x11, [sp, 16]
    bl sym_ptr
    ldr x11, [sp, 16]
    ldp x9, x10, [sp], 32
    ldr x6, [x0, kyogre.SM_KIND]
    cbnz x6, .lo_ss_jnx         // SYM_LABEL == 0
    ldr x12, [x11, kyogre.SN_OFFSET]
    cmp x12, x27
    b.ls .lo_ss_jnx
    mov x9, x12
    b .lo_ss_set
.lo_ss_jnx:
    add x10, x10, 1
    b .lo_ss_j
.lo_ss_set:
    sub x12, x9, x27
    str x12, [x26, kyogre.SM_SYM_SIZE]
.lo_ss_inx:
    add x23, x23, 1
    b .lo_ss_i

.lo_er_nx:
    add x19, x19, 1
    b .lo_er

.lo_after_emit:
    mov x0, -1
    str x0, [x28, kyogre.ST_EMIT_REG]

    // Evaluate remaining SYM_CONST (including exported constants)
    mov x19, 0
    ldr x20, [x28, kyogre.ST_SYM_LEN]
.lo_cc:
    cmp x19, x20
    b.ge .lo_asrt
    mov x0, x19
    bl sym_ptr
    mov x21, x0
    ldr x4, [x21, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_CONST
    b.ne .lo_cc_nx
    ldr x4, [x21, kyogre.SM_EVAL_ST]
    cbnz x4, .lo_cc_nx
    ldr x5, [x21, kyogre.SM_REG_IDX]
    cmp x5, 0
    b.lt .lo_cc_go
    mov x0, x5
    bl reg_ptr
    ldr x6, [x0, kyogre.RG_EMITTED]
    cbz x6, .lo_cc_nx
.lo_cc_go:
    mov x4, 1
    str x4, [x21, kyogre.SM_EVAL_ST]
    ldr x4, [x21, kyogre.SM_MOD]
    str x4, [x28, kyogre.ST_CUR_MOD]
    ldr x4, [x21, kyogre.SM_PARENT]
    str x4, [x28, kyogre.ST_CUR_SCOPE]
    mov x4, 1
    str x4, [x28, kyogre.ST_DOLLAR_INV]
    ldr x0, [x21, kyogre.SM_ADDR]
    bl expr.eval
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    cbz x3, .lo_cc_fl
    str x0, [x21, kyogre.SM_CACHE_LO]
    str x1, [x21, kyogre.SM_CACHE_HI]
    str x2, [x21, kyogre.SM_CACHE_FLG]
    mov x4, 2
    str x4, [x21, kyogre.SM_EVAL_ST]
    b .lo_cc_nx
.lo_cc_fl:
    str xzr, [x21, kyogre.SM_EVAL_ST]
.lo_cc_nx:
    add x19, x19, 1
    b .lo_cc

.lo_asrt:
    bl validate_asserts
    ldr x0, [x28, kyogre.ST_ERR_COUNT]
    cbnz x0, .lo_fail
    bl elf64_obj.write_object
    b .lo_ret

.lo_fail_clr:
    mov x0, -1
    str x0, [x28, kyogre.ST_EMIT_REG]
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
    ldr x0, [x28, kyogre.ST_NEXT_MID]
    add x0, x0, 1
    str x0, [x28, kyogre.ST_NEXT_MID]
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
    ldr x0, [x28, kyogre.ST_ACT_REG]
    cmp x0, 0
    b.lt .mc_main_sink
    bl reg_ptr
    mov x26, x0                 // Region*
    ldr x7, [x26, kyogre.RG_MCASE_LEN]
    ldr x8, [x26, kyogre.RG_MCASE_CAP]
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
    ldr x1, [x26, kyogre.RG_MCASES]
    ldr x2, [x26, kyogre.RG_MCASE_LEN]
    lsl x2, x2, 6
    cbz x2, .mc_reg_nocopy
    mov x3, x11
.mc_reg_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .mc_reg_cpy
.mc_reg_nocopy:
    str x11, [x26, kyogre.RG_MCASES]
    str x9,  [x26, kyogre.RG_MCASE_CAP]
.mc_reg_have:
    ldr x7, [x26, kyogre.RG_MCASE_LEN]
    ldr x8, [x26, kyogre.RG_MCASES]
    add x8, x8, x7, lsl 6
    str x19, [x8, kyogre.MC_MID]
    str x20, [x8, kyogre.MC_MOD]
    str x21, [x8, kyogre.MC_SCOPE]
    str x22, [x8, kyogre.MC_IS_ZERO]
    str x23, [x8, kyogre.MC_EXPR]
    str x24, [x8, kyogre.MC_LINE]
    str x25, [x8, kyogre.MC_FILE]
    ldr x9,  [x26, kyogre.RG_STMT_LEN]
    str x9,  [x8, kyogre.MC_STMT_IDX]
    add x7, x7, 1
    str x7, [x26, kyogre.RG_MCASE_LEN]
    b .mc_ret

.mc_main_sink:
    ldr x7, [x28, kyogre.ST_MCASE_LEN]
    ldr x8, [x28, kyogre.ST_MCASE_CAP]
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
    ldr x1, [x28, kyogre.ST_MCASES]
    ldr x2, [x28, kyogre.ST_MCASE_LEN]
    lsl x2, x2, 6
    cbz x2, .mc_nocopy
    mov x3, x11
.mc_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .mc_cpy
.mc_nocopy:
    str x11, [x28, kyogre.ST_MCASES]
    str x9,  [x28, kyogre.ST_MCASE_CAP]
.mc_have:
    ldr x7, [x28, kyogre.ST_MCASE_LEN]
    ldr x8, [x28, kyogre.ST_MCASES]
    add x8, x8, x7, lsl 6
    str x19, [x8, kyogre.MC_MID]
    str x20, [x8, kyogre.MC_MOD]
    str x21, [x8, kyogre.MC_SCOPE]
    str x22, [x8, kyogre.MC_IS_ZERO]
    str x23, [x8, kyogre.MC_EXPR]
    str x24, [x8, kyogre.MC_LINE]
    str x25, [x8, kyogre.MC_FILE]
    ldr x9,  [x28, kyogre.ST_STMT_LEN]
    str x9,  [x8, kyogre.MC_STMT_IDX]
    add x7, x7, 1
    str x7, [x28, kyogre.ST_MCASE_LEN]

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

    ldr x19, [x28, kyogre.ST_MCASE_LEN]
    cbz x19, .vmc_ret
    ldr x20, [x28, kyogre.ST_MCASES]
    lsl x0, x19, 5              // len * 32 bytes ({lo(0), hi(8), valid(16)})
    bl sys.alloc
    mov x21, x0                 // vals_arr

    mov x22, 0                  // i = 0
.vmc_loop:
    cmp x22, x19
    b.ge .vmc_ret
    add x23, x20, x22, lsl 6    // mc = &mcases[i]
    ldr x4, [x23, kyogre.MC_IS_ZERO]
    cbz x4, .vmc_eval
    mov x24, 0                  // lo = 0
    mov x25, 0                  // hi = 0
    b .vmc_chk_dup

.vmc_eval:
    ldr x1, [x23, kyogre.MC_MOD]
    str x1, [x28, kyogre.ST_CUR_MOD]
    ldr x1, [x23, kyogre.MC_SCOPE]
    str x1, [x28, kyogre.ST_CUR_SCOPE]
    ldr x1, [x23, kyogre.MC_FILE]
    str x1, [x28, kyogre.ST_CUR_FILE]
    ldr x0, [x23, kyogre.MC_STMT_IDX]
    ldr x2, [x28, kyogre.ST_STMT_LEN]
    ldr x3, [x28, kyogre.ST_ORG]
    cmp x0, x2
    b.ge .vmc_set_dol
    bl stmt_ptr
    ldr x4, [x0, kyogre.SN_OFFSET]
    add x3, x3, x4
.vmc_set_dol:
    str x3, [x28, kyogre.ST_CUR_DOLLAR]
    ldr x0, [x23, kyogre.MC_EXPR]
    bl expr.eval
    cbz x3, .vmc_nx
    tst x2, kyogre.EVF_ADDR | kyogre.EVF_LABEL_DEP
    b.eq .vmc_ev_ok
    ldr x0, [x23, kyogre.MC_FILE]
    ldr x1, [x23, kyogre.MC_LINE]
    adr x2, .m_mc_reloc
    bl sys.diag_err
    b .vmc_nx
.vmc_ev_ok:
    mov x24, x0                 // lo
    mov x25, x1                 // hi

.vmc_chk_dup:
    ldr x26, [x23, kyogre.MC_MID]
    mov x5, 0                   // j = 0
.vmc_dup_loop:
    cmp x5, x22
    b.ge .vmc_store
    add x6, x21, x5, lsl 5
    ldr x7, [x6, 16]            // valid[j]
    cbz x7, .vmc_dup_nx
    add x8, x20, x5, lsl 6
    ldr x9, [x8, kyogre.MC_MID]
    cmp x9, x26
    b.ne .vmc_dup_nx
    ldr x10, [x6]               // vals[j].lo
    ldr x11, [x6, 8]            // vals[j].hi
    cmp x10, x24
    b.ne .vmc_dup_nx
    cmp x11, x25
    b.ne .vmc_dup_nx
    ldr x0, [x23, kyogre.MC_FILE]
    ldr x1, [x23, kyogre.MC_LINE]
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
// ---- Phase 1 & 2 Helpers (-I, -D, conditionals, struct, enum, assert) ----

// add_inc_dir(x0=dir_cstr)
add_inc_dir:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x1, [x28, kyogre.ST_INC_DIRS]
    cbnz x1, .have_arr
    mov x0, 64 * 8
    bl sys.alloc
    str x0, [x28, kyogre.ST_INC_DIRS]
    mov x1, x0
.have_arr:
    ldr x2, [x28, kyogre.ST_INC_LEN]
    cmp x2, 64
    b.ge .ret
    str x19, [x1, x2, lsl 3]
    add x2, x2, 1
    str x2, [x28, kyogre.ST_INC_LEN]
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// add_cli_define(x0=spec "NAME" or "NAME=VAL") -> x0=1/0
add_cli_define:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0                 // spec
    // Find '=' in spec
    mov x20, 0                  // eq_ptr = 0
    mov x1, x19
.find_eq:
    ldrb w2, [x1]
    cbz w2, .eq_done
    cmp w2, '='
    b.eq .got_eq
    add x1, x1, 1
    b .find_eq
.got_eq:
    mov x20, x1
.eq_done:
    cbnz x20, .has_val
    // NAME -> val = 1
    mov x21, x19                // name
    mov x22, 1                  // val.lo
    mov x23, 0                  // val.hi
    b .val_ok
.has_val:
    sub x2, x20, x19            // name_len
    cbz x2, .fail
    add x0, x2, 1
    str x2, [sp, -16]!
    bl sys.alloc
    ldr x2, [sp], 16
    mov x21, x0
    mov x3, x19
.cp_n:
    ldrb w4, [x3], 1
    strb w4, [x0], 1
    sub x2, x2, 1
    cbnz x2, .cp_n
    strb wzr, [x0]
    add x0, x20, 1
    bl sys.parse_i64
    cbz x1, .fail
    mov x22, x0
    asr x23, x0, 63             // sign-extend to 128-bit
.val_ok:
    mov x0, x21
    bl sys.is_valid_ident
    cbz x0, .fail
    mov x0, x21
    bl is_reserved
    cbnz x0, .fail

    ldr x4, [x28, kyogre.ST_CLI_DEFS]
    cbnz x4, .have_defs
    mov x0, 128 * 24
    bl sys.alloc
    str x0, [x28, kyogre.ST_CLI_DEFS]
    mov x4, x0
.have_defs:
    // Update existing or append
    ldr x5, [x28, kyogre.ST_CLI_DEF_LEN]
    mov x6, 0
.upd_lp:
    cmp x6, x5
    b.ge .append
    mov x7, 24
    madd x8, x6, x7, x4
    ldr x0, [x8]
    mov x1, x21
    stp x4, x5, [sp, -16]!
    stp x6, x8, [sp, -16]!
    bl sys.streq
    ldp x6, x8, [sp], 16
    ldp x4, x5, [sp], 16
    cbnz x0, .overwrite
    add x6, x6, 1
    b .upd_lp
.overwrite:
    str x22, [x8, 8]
    str x23, [x8, 16]
    mov x0, 1
    b .ret
.append:
    cmp x5, 128
    b.ge .fail
    mov x7, 24
    madd x8, x5, x7, x4
    str x21, [x8]
    str x22, [x8, 8]
    str x23, [x8, 16]
    add x5, x5, 1
    str x5, [x28, kyogre.ST_CLI_DEF_LEN]
    mov x0, 1
    b .ret
.fail:
    mov x0, 0
.ret:
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// find_cli_define(x0=name) -> x0=lo, x1=hi, x2=found(1/0)
find_cli_define:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    ldr x20, [x28, kyogre.ST_CLI_DEFS]
    ldr x21, [x28, kyogre.ST_CLI_DEF_LEN]
    mov x22, 0
.lp:
    cmp x22, x21
    b.ge .no
    mov x4, 24
    madd x5, x22, x4, x20
    ldr x0, [x5]
    mov x1, x19
    str x5, [sp, -16]!
    bl sys.streq
    ldr x5, [sp], 16
    cbnz x0, .yes
    add x22, x22, 1
    b .lp
.yes:
    ldr x0, [x5, 8]
    ldr x1, [x5, 16]
    mov x2, 1
    b .ret
.no:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// make_abi_variant_path(x0=path, x1=abi_name) -> x0=variant_path or 0
// Builds <dir>/<stem>_abi<abi_name><ext> unless basename already contains "_abi".
make_abi_variant_path:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0                 // path
    mov x20, x1                 // abi_name
    cbz x20, .mav_none

    // Find basename start (x21) and end (x22)
    mov x21, x19
    mov x22, x19
.mav_sl:
    ldrb w2, [x22]
    cbz w2, .mav_sl_done
    cmp w2, '/'
    b.ne .mav_sl_nx
    add x21, x22, 1
.mav_sl_nx:
    add x22, x22, 1
    b .mav_sl
.mav_sl_done:
    // Reject if basename already contains "_abi" (explicit suffixed escape)
    mov x23, x21
.mav_chk:
    add x3, x23, 4
    cmp x3, x22
    b.hi .mav_chk_ok
    ldrb w4, [x23, 0]
    cmp w4, '_'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 1]
    orr w4, w4, 32
    cmp w4, 'a'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 2]
    orr w4, w4, 32
    cmp w4, 'b'
    b.ne .mav_chk_nx
    ldrb w4, [x23, 3]
    orr w4, w4, 32
    cmp w4, 'i'
    b.eq .mav_none
.mav_chk_nx:
    add x23, x23, 1
    b .mav_chk
.mav_chk_ok:
    // Find last '.' in basename (strictly after basename start) -> split point x23
    mov x23, x22                // default: end of string
    mov x3, x21
.mav_dot:
    cmp x3, x22
    b.ge .mav_dot_done
    ldrb w4, [x3]
    cmp w4, '.'
    b.ne .mav_dot_nx
    cmp x3, x21
    b.eq .mav_dot_nx
    mov x23, x3
.mav_dot_nx:
    add x3, x3, 1
    b .mav_dot
.mav_dot_done:
    // Allocate len(path) + 4 ("_abi") + len(abi_name) + 1
    mov x0, x20
    bl sys.strlen
    mov x24, x0                 // abi_len
    sub x25, x22, x19           // path_len
    add x0, x25, x24
    add x0, x0, 5
    bl sys.alloc
    mov x25, x0                 // dst

    // Copy [path .. split)
    sub x2, x23, x19
    mov x3, 0
.mav_c1:
    cmp x3, x2
    b.ge .mav_c1_d
    ldrb w4, [x19, x3]
    strb w4, [x25, x3]
    add x3, x3, 1
    b .mav_c1
.mav_c1_d:
    add x5, x25, x2             // out cursor
    mov w4, '_'
    strb w4, [x5], 1
    mov w4, 'a'
    strb w4, [x5], 1
    mov w4, 'b'
    strb w4, [x5], 1
    mov w4, 'i'
    strb w4, [x5], 1
    // Copy abi_name
    mov x3, 0
.mav_c2:
    cmp x3, x24
    b.ge .mav_c2_d
    ldrb w4, [x20, x3]
    strb w4, [x5], 1
    add x3, x3, 1
    b .mav_c2
.mav_c2_d:
    // Copy [split .. end]
    mov x3, x23
.mav_c3:
    cmp x3, x22
    b.ge .mav_c3_d
    ldrb w4, [x3], 1
    strb w4, [x5], 1
    b .mav_c3
.mav_c3_d:
    strb wzr, [x5]
    mov x0, x25
    b .mav_ret
.mav_none:
    mov x0, 0
.mav_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// resolve_inc_path(x0=cur_file, x1=rel) -> x0=resolved_path, x1=logical_path_or_0
resolve_inc_path:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0                 // cur_file
    mov x20, x1                 // rel

    // Compute optional ABI variant path when --abi is active
    mov x24, 0                  // abi_rel
    ldr x2, [x28, kyogre.ST_ABI]
    cbz x2, .rip_chk_abs
    mov x0, x20
    ldr x1, [x28, kyogre.ST_ABI_NAME]
    bl make_abi_variant_path
    mov x24, x0

.rip_chk_abs:
    ldrb w2, [x20]
    cmp w2, '/'
    b.ne .try_rel
    cbz x24, .abs_plain
    mov x0, x24
    bl sys.read_file
    cbnz x0, .abs_abi_hit
.abs_plain:
    mov x0, x20
    mov x1, 0
    b .ret
.abs_abi_hit:
    mov x0, x24
    mov x1, x20
    b .ret

.try_rel:
    mov x0, x19
    bl sys.path_dirname
    mov x25, x0                 // cur_dir
    cbz x24, .try_rel_plain
    mov x0, x25
    mov x1, x24
    bl sys.path_join
    mov x21, x0
    bl sys.read_file
    cbnz x0, .use_abi_found
.try_rel_plain:
    mov x0, x25
    mov x1, x20
    bl sys.path_join
    mov x21, x0                 // primary cand
    bl sys.read_file
    cbnz x0, .use_primary
    // Search -I dirs (per dir: try ABI variant first, then logical path)
    ldr x22, [x28, kyogre.ST_INC_LEN]
    mov x23, 0
.inc_lp:
    cmp x23, x22
    b.ge .use_primary
    ldr x4, [x28, kyogre.ST_INC_DIRS]
    ldr x25, [x4, x23, lsl 3]   // inc_dir
    cbz x24, .inc_plain
    mov x0, x25
    mov x1, x24
    bl sys.path_join
    str x0, [sp, -16]!
    bl sys.read_file
    ldr x1, [sp], 16
    cbnz x0, .use_abi_inc
.inc_plain:
    mov x0, x25
    mov x1, x20
    bl sys.path_join
    str x0, [sp, -16]!
    bl sys.read_file
    ldr x1, [sp], 16
    cbnz x0, .use_found
    add x23, x23, 1
    b .inc_lp
.use_abi_found:
    mov x0, x21
    mov x1, x20
    b .ret
.use_abi_inc:
    mov x0, x1
    mov x1, x20
    b .ret
.use_found:
    mov x0, x1
    mov x1, 0
    b .ret
.use_primary:
    mov x0, x21
    mov x1, 0
.ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// is_cmp_op(x0=tok_kind) -> x0=1/0
is_cmp_op:
    cmp x0, kyogre.TOK_EQEQ
    b.eq .yes
    cmp x0, kyogre.TOK_NEQ
    b.eq .yes
    cmp x0, kyogre.TOK_LT
    b.eq .yes
    cmp x0, kyogre.TOK_LE
    b.eq .yes
    cmp x0, kyogre.TOK_GT
    b.eq .yes
    cmp x0, kyogre.TOK_GE
    b.eq .yes
    mov x0, 0
    ret
.yes:
    mov x0, 1
    ret

// eval_cmp_i128(x0=a.lo, x1=a.hi, x2=op, x3=b.lo, x4=b.hi) -> x0=1/0
eval_cmp_i128:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x2                 // op
    mov x2, x3
    mov x3, x4
    bl sys.i128_cmp
    cmp x19, kyogre.TOK_EQEQ
    b.eq .ceq
    cmp x19, kyogre.TOK_NEQ
    b.eq .cne
    cmp x19, kyogre.TOK_LT
    b.eq .clt
    cmp x19, kyogre.TOK_LE
    b.eq .cle
    cmp x19, kyogre.TOK_GT
    b.eq .cgt
    cmp x0, 0
    cset x0, ge
    b .ret
.ceq: cmp x0, 0
    cset x0, eq
    b .ret
.cne: cmp x0, 0
    cset x0, ne
    b .ret
.clt: cmp x0, 0
    cset x0, lt
    b .ret
.cle: cmp x0, 0
    cset x0, le
    b .ret
.cgt: cmp x0, 0
    cset x0, gt
.ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// eval_arch_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=cur_bits, x5=line) -> x0=1/0
eval_arch_cond:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4                 // cur_bits
    mov x24, x5                 // line
    ldr x6, [x21]
    cmp x6, x20
    b.ge .bad
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, kyogre.TK_KIND]
    cmp x7, kyogre.TOK_IDENT
    b.ne .bad
    ldr x19, [x0, kyogre.TK_TEXT]
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]

    ldr x20, [x28, kyogre.ST_ARCH]
    mov x0, x19
    adr x1, .ar_x86
    bl sys.strcaseeq
    cbnz x0, .m_x86
    mov x0, x19
    adr x1, .ar_x86_16
    bl sys.strcaseeq
    cbnz x0, .m_x16
    mov x0, x19
    adr x1, .ar_x86_32
    bl sys.strcaseeq
    cbnz x0, .m_x32
    mov x0, x19
    adr x1, .ar_x86_64
    bl sys.strcaseeq
    cbnz x0, .m_x64
    mov x0, x19
    adr x1, .ar_amd64
    bl sys.strcaseeq
    cbnz x0, .m_x64
    mov x0, x19
    adr x1, .ar_a64
    bl sys.strcaseeq
    cbnz x0, .m_a64
    mov x0, x19
    adr x1, .ar_arm64
    bl sys.strcaseeq
    cbnz x0, .m_a64
.bad:
    mov x0, x22
    mov x1, x24
    adr x2, .m_bad_arch_c
    bl sys.diag_err
    mov x0, 0
    b .ret
.m_x86:
    cmp x20, kyogre.ARCH_X86
    cset x0, eq
    b .ret
.m_x16:
    cmp x20, kyogre.ARCH_X86
    b.ne .no
    cmp x23, 16
    cset x0, eq
    b .ret
.m_x32:
    cmp x20, kyogre.ARCH_X86
    b.ne .no
    cmp x23, 32
    cset x0, eq
    b .ret
.m_x64:
    cmp x20, kyogre.ARCH_X86
    b.ne .no
    cmp x23, 64
    cset x0, eq
    b .ret
.m_a64:
    cmp x20, kyogre.ARCH_AARCH64
    cset x0, eq
    b .ret
.no:
    mov x0, 0
.ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.ar_x86:      byte "x86", 0
.ar_x86_16:   byte "x86_16", 0
.ar_x86_32:   byte "x86_32", 0
.ar_x86_64:   byte "x86_64", 0
.ar_amd64:    byte "amd64", 0
.ar_a64:      byte "aarch64", 0
.ar_arm64:    byte "arm64", 0
.m_bad_arch_c: byte "unknown target in if_arch/elseif_arch", 0

align 4
// eval_abi_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=line) -> x0=1/0
eval_abi_cond:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x3                 // file
    mov x20, x4                 // line
    mov x21, x2                 // pos_ptr
    ldr x6, [x21]
    cmp x6, x1
    b.ge .eac_bad
    mov x1, x6
    bl lexer.tok_ptr
    ldr x7, [x0, kyogre.TK_KIND]
    cmp x7, kyogre.TOK_IDENT
    b.ne .eac_bad
    ldr x0, [x0, kyogre.TK_TEXT]
    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    bl kyogre.lookup_abi_tag
    cmp x0, 0
    b.lt .eac_bad
    ldr x22, [x28, kyogre.ST_ABI]
    cmp x0, 6
    b.le .eac_exact
    // Family bitmasks indexed by (tag - 10): 10=sysv(1,3), 11=win64(2,4), 12=darwin(5,6), 13=lp64(1,3,5,6), 14=llp64(2,4)
    sub x0, x0, 10
    adr x1, .eac_fam_masks
    ldrb w2, [x1, x0]
    mov w3, 1
    lsl w3, w3, w22
    tst w2, w3
    cset x0, ne
    b .eac_ret
.eac_exact:
    cmp x22, x0
    cset x0, eq
    b .eac_ret
.eac_bad:
    mov x0, x19
    mov x1, x20
    adr x2, .m_bad_abi_c
    bl sys.diag_err
    mov x0, 0
.eac_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret
.eac_fam_masks:
    byte (1<<1)|(1<<3), (1<<2)|(1<<4), (1<<5)|(1<<6), (1<<1)|(1<<3)|(1<<5)|(1<<6), (1<<2)|(1<<4)
.m_bad_abi_c:    byte "unknown ABI target in if_abi/elseif_abi", 0

align 4
// eval_const_cond(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod_idx, x5=cur_scope) -> x0=1/0
eval_const_cond:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4                 // mod_idx
    mov x24, x5                 // cur_scope

    bl expr.parse
    cbz x0, .fail
    mov x1, x23
    mov x2, x24
    bl eval_layout_int
    cbz x2, .fail
    mov x25, x0                 // lhs.lo
    mov x26, x1                 // lhs.hi

    ldr x6, [x21]
    cmp x6, x20
    b.ge .truthy
    mov x0, x19
    mov x1, x6
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    mov x0, x4
    str x4, [sp, -16]!
    bl is_cmp_op
    ldr x4, [sp], 16
    cbz x0, .truthy

    ldr x6, [x21]
    add x6, x6, 1
    str x6, [x21]
    str x4, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    ldr x4, [sp], 16
    cbz x0, .fail
    str x4, [sp, -16]!
    mov x1, x23
    mov x2, x24
    bl eval_layout_int
    ldr x4, [sp], 16
    cbz x2, .fail
    mov x3, x0                  // rhs.lo
    mov x2, x4                  // op
    mov x4, x1                  // rhs.hi
    mov x0, x25                 // lhs.lo
    mov x1, x26                 // lhs.hi
    bl eval_cmp_i128
    b .ret

.truthy:
    orr x0, x25, x26
    cmp x0, 0
    cset x0, ne
    b .ret
.fail:
    mov x0, 0
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// is_end_closed_opener(x0=word, x1=next_is_eol) -> x0=1/0
is_end_closed_opener:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    cbz x20, .not_do
    adr x1, .op_do
    bl sys.streq
    cbnz x0, .yes
.not_do:
    mov x0, x19
    adr x1, .op_struct
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_enum
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_region
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_contract
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_frame
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_shader
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_dll_imp
    bl sys.strcaseeq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_if
    bl sys.streq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_while
    bl sys.streq
    cbnz x0, .yes
    mov x0, x19
    adr x1, .op_match
    bl sys.streq
    cbnz x0, .yes
    mov x0, 0
    b .ret
.yes:
    mov x0, 1
.ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.op_do:     byte "do", 0
.op_struct: byte "struct", 0
.op_enum:   byte "enum", 0
.op_region:   byte "region", 0
.op_contract: byte "contract", 0
.op_frame:    byte "frame", 0
.op_shader:   byte "shader", 0
.op_dll_imp:  byte "dll_import", 0
.op_if:       byte "if", 0
.op_while:  byte "while", 0
.op_match:  byte "match", 0

align 4
// add_const_int(x0=mod, x1=scope, x2=bits, x3=name, x4=lo, x5=hi, x6=file, x7=line)
add_const_int:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    mov x19, x0                 // mod
    mov x20, x1                 // scope
    mov x21, x2                 // bits
    mov x22, x3                 // name
    mov x23, x4                 // lo
    mov x24, x5                 // hi
    mov x25, x6                 // file
    mov x26, x7                 // line

    mov x0, x19
    mov x1, x22
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .no_dup
    mov x0, x25
    mov x1, x26
    adr x2, .m_dup_ci
    bl sys.diag_err
    b .ret
.no_dup:
    mov x0, x23
    mov x1, x24
    mov x2, x26
    mov x3, x25
    bl expr.make_int
    str x0, [sp, -16]!          // save Expr*

    mov x0, kyogre.SYM_CONST
    mov x1, x22
    mov x2, x19
    mov x3, x20
    mov x4, x25
    mov x5, x26
    bl add_sym
    bl sym_ptr                  // x0 = Sym*
    ldr x11, [sp], 16           // Expr*
    str x11, [x0, kyogre.SM_ADDR]
    mov x9, -1
    str x9,  [x0, kyogre.SM_ADDR_DEF]
.ret:
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_dup_ci: byte "duplicate struct/enum constant name in module", 0

align 4
// lookup_prim_type(x0=type_name, x1=cur_bits) -> x0=size (1/2/4/8, or 0 if not primitive)
// Supports u8..u64, i8..i64, f32, f64, ptr, usize, isize, c_long, c_ulong.
lookup_prim_type:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // name
    mov x20, x1                 // cur_bits
    adr x2, .lpt_tbl
.lpt_lp:
    ldr x1, [x2, 0]
    cbz x1, .lpt_no
    str x2, [sp, -16]!
    mov x0, x19
    bl sys.streq
    ldr x2, [sp], 16
    cbnz x0, .lpt_hit
    add x2, x2, 16
    b .lpt_lp
.lpt_hit:
    ldr x0, [x2, 8]
    cmp x0, 16
    b.lt .lpt_ret               // fixed size 1, 2, 4, 8
    cmp x0, 16
    b.eq .lpt_ptr               // ptr/usize/isize -> cur_bits / 8
    // 17: c_long / c_ulong -> 4 on LLP64 (win64_x64/win64_a64), else cur_bits / 8
    ldr x3, [x28, kyogre.ST_ABI]
    cmp x3, kyogre.ABI_WIN64_X64
    b.eq .lpt_4
    cmp x3, kyogre.ABI_WIN64_A64
    b.eq .lpt_4
.lpt_ptr:
    lsr x0, x20, 3
    cbnz x0, .lpt_ret
    mov x0, 8
    b .lpt_ret
.lpt_4:
    mov x0, 4
    b .lpt_ret
.lpt_no:
    mov x0, 0
.lpt_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.pt_u8:     byte "u8", 0
.pt_i8:     byte "i8", 0
.pt_u16:    byte "u16", 0
.pt_i16:    byte "i16", 0
.pt_u32:    byte "u32", 0
.pt_i32:    byte "i32", 0
.pt_f32:    byte "f32", 0
.pt_u64:    byte "u64", 0
.pt_i64:    byte "i64", 0
.pt_f64:    byte "f64", 0
.pt_ptr:    byte "ptr", 0
.pt_usize:  byte "usize", 0
.pt_isize:  byte "isize", 0
.pt_clong:  byte "c_long", 0
.pt_culong: byte "c_ulong", 0
align 8
.lpt_tbl:
    qword .pt_u8, 1, .pt_i8, 1, .pt_u16, 2, .pt_i16, 2
    qword .pt_u32, 4, .pt_i32, 4, .pt_f32, 4
    qword .pt_u64, 8, .pt_i64, 8, .pt_f64, 8
    qword .pt_ptr, 16, .pt_usize, 16, .pt_isize, 16
    qword .pt_clong, 17, .pt_culong, 17, 0, 0

align 4
// parse_struct_decl(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
parse_struct_decl:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    // [sp,112]=is_c_layout (0=packed, 1=c/abi), [sp,120]=max_align, [sp,128]=cur_field_align
    str xzr, [sp, 112]
    mov x8, 1
    str x8, [sp, 120]
    str x8, [sp, 128]
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file
    mov x23, x2                 // bits
    mov x27, x7                 // kw_line

    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_hdr
    ldr x24, [x0, kyogre.TK_TEXT] // sname
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x24
    bl is_reserved
    cbnz x0, .err_hdr
    mov x0, x24
    bl find_mod_by_name
    cmp x0, 0
    b.ge .err_hdr

    // Optional `, packed` or `, layout=c|abi|packed`
    ldr x8, [x21]
    cmp x8, x20
    b.ge .st_hdr_eol
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
    b.ne .st_hdr_eol
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_hdr
    ldr x10, [x0, kyogre.TK_TEXT]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x10
    adr x1, .s_packed
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_hdr_eol        // packed -> is_c_layout remains 0
    mov x0, x10
    adr x1, .s_layout
    bl sys.strcaseeq
    cbz x0, .err_hdr
    // Expect '=' <c|abi|packed>
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_EQ
    b.ne .err_hdr
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_hdr
    ldr x10, [x0, kyogre.TK_TEXT]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x10
    adr x1, .s_lay_c
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_set_c
    mov x0, x10
    adr x1, .s_lay_abi
    str x10, [sp, -16]!
    bl sys.strcaseeq
    ldr x10, [sp], 16
    cbnz x0, .st_set_c
    mov x0, x10
    adr x1, .s_packed
    bl sys.strcaseeq
    cbz x0, .err_hdr
    b .st_hdr_eol
.st_set_c:
    mov x8, 1
    str x8, [sp, 112]
.st_hdr_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol

    mov x25, 0                  // off = 0
.st_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x26, x0                 // t0
    ldr x9, [x26, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_EOF
    b.eq .err_eof
    cmp x9, kyogre.TOK_NEWLINE
    b.ne .st_item
    add x8, x8, 1
    str x8, [x21]
    b .st_lp

.st_item:
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_field
    ldr x10, [x26, kyogre.TK_TEXT]
    // Check `end`
    mov x0, x10
    adr x1, .s_end
    bl sys.streq
    cbnz x0, .st_done

    // Check `pad <expr>` or `align <expr>` (when next tok != ':')
    ldr x8, [x21]
    add x8, x8, 1
    cmp x8, x20
    b.ge .chk_pad_al
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COLON
    b.eq .st_field
.chk_pad_al:
    ldr x0, [x26, kyogre.TK_TEXT]
    adr x1, .s_pad
    bl sys.strcaseeq
    cbnz x0, .st_pad
    ldr x0, [x26, kyogre.TK_TEXT]
    adr x1, .s_align
    bl sys.strcaseeq
    cbz x0, .err_field

    // align <pow2>
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .st_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl eval_layout_int
    cbz x2, .st_eol
    cbnz x1, .err_al
    cbz x0, .err_al
    sub x3, x0, 1
    tst x0, x3
    b.ne .err_al
    add x25, x25, x3
    bic x25, x25, x3
    ldr x4, [sp, 120]
    cmp x0, x4
    csel x4, x0, x4, hi
    str x4, [sp, 120]
    b .st_eol
.err_al:
    mov x0, x22
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_st_al
    bl sys.diag_err
    b .st_eol

.st_pad:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .st_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl eval_layout_int
    cbz x2, .st_eol
    cbnz x1, .err_pad
    add x25, x25, x0
    b .st_eol
.err_pad:
    mov x0, x22
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_st_pad
    bl sys.diag_err
    b .st_eol

.st_field:
    // Consume field_name + ':'
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    cmp x8, x20
    b.ge .err_field
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_field
    ldr x10, [x0, kyogre.TK_TEXT] // type name
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    str x10, [sp, -16]!         // save type name

    // Primitive types via shared lookup_prim_type
    mov x0, x10
    mov x1, x23                 // cur_bits
    bl lookup_prim_type
    cbz x0, .st_nested
    add sp, sp, 16              // drop saved type name
    mov x10, x0                 // elem_sz
    str x0, [sp, 128]           // cur_field_align = elem_sz
    b .chk_arr

.st_nested:
    // Nested struct type: Type or mod.Type -> resolve Type.SIZE (+ optional Type.ALIGN)
    ldr x10, [sp], 16           // tn
    ldr x11, [sp, 96]           // target_mod = cur mod
    ldr x8, [x21]
    add x9, x8, 1
    cmp x9, x20
    b.ge .nested_local
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_DOT
    b.ne .nested_pop_loc
    mov x0, x19
    ldr x1, [x21]
    add x1, x1, 1
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .nested_pop_loc
    ldr x12, [x0, kyogre.TK_TEXT] // nested type name
    ldr x8, [x21]
    add x8, x8, 2
    str x8, [x21]
    ldr x0, [sp], 16            // mod name
    str x12, [sp, -16]!
    bl find_mod_by_name
    ldr x10, [sp], 16
    mov x11, x0
    cmp x11, 0
    b.lt .err_type
    b .nested_lookup
.nested_pop_loc:
    ldr x10, [sp], 16
.nested_local:
    ldr x11, [sp, 96]
.nested_lookup:
    stp x10, x11, [sp, -16]!    // save (type_name, target_mod) for optional ALIGN lookup
    mov x0, x10
    adr x1, .s_SIZE
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [sp, 8]             // target_mod
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .err_type_pop
    bl sym_ptr
    ldr x4, [x0, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_CONST
    b.ne .err_type_pop
    ldr x0, [x0, kyogre.SM_ADDR]
    ldr x1, [sp, 8]
    mov x2, -1
    bl eval_layout_int
    cbz x2, .st_skip_pop
    cbnz x1, .err_type_pop
    mov x10, x0                 // elem_sz
    // Optional Type.ALIGN lookup (default 1)
    mov x4, 1
    str x4, [sp, 128 + 16]      // cur_field_align = 1
    ldr x0, [sp, 0]             // type_name
    adr x1, .s_ALIGN
    str x10, [sp, -16]!
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [sp, 8 + 16]        // target_mod
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .nest_al_done
    bl sym_ptr
    ldr x4, [x0, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_CONST
    b.ne .nest_al_done
    ldr x0, [x0, kyogre.SM_ADDR]
    ldr x1, [sp, 8 + 16]
    mov x2, -1
    bl eval_layout_int
    cbz x2, .nest_al_done
    cbnz x1, .nest_al_done
    cbz x0, .nest_al_done
    str x0, [sp, 128 + 32]      // cur_field_align = Type.ALIGN
.nest_al_done:
    ldr x10, [sp], 16
    add sp, sp, 16
    b .chk_arr
.err_type_pop:
    add sp, sp, 16
    b .err_type
.st_skip_pop:
    add sp, sp, 16
    b .st_skip

.chk_arr:
    // Optional `[count]`
    mov x11, 1                  // count = 1
    ldr x8, [x21]
    cmp x8, x20
    b.ge .add_fld
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x10, [sp], 16
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_LBRACKET
    b.ne .add_fld
    add x8, x8, 1
    str x8, [x21]
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    ldr x10, [sp], 16
    cbz x0, .st_skip
    str x10, [sp, -16]!
    ldr x1, [sp, 96 + 16]
    ldr x2, [sp, 104 + 16]
    bl eval_layout_int
    ldr x10, [sp], 16
    cbz x2, .st_skip
    cbnz x1, .err_field
    mov x11, x0                 // count
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_field
    stp x10, x11, [sp, -16]!
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldp x10, x11, [sp], 16
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_RBRACKET
    b.ne .err_field
    add x8, x8, 1
    str x8, [x21]

.add_fld:
    // Apply natural field alignment when `layout=c` / `layout=abi`
    ldr x4, [sp, 112]
    cbz x4, .af_no_al
    ldr x5, [sp, 128]           // cur_field_align
    sub x6, x5, 1
    add x25, x25, x6
    bic x25, x25, x6
    ldr x7, [sp, 120]           // max_align
    cmp x5, x7
    csel x7, x5, x7, hi
    str x7, [sp, 120]
.af_no_al:
    mul x12, x10, x11           // field_bytes
    str x12, [sp, -16]!
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    mov x0, x24                 // sname
    ldr x1, [x26, kyogre.TK_TEXT]
    bl sys.str_join_dot
    mov x3, x0                  // "sname.field"
    ldr x0, [sp, 96 + 16]
    ldr x1, [sp, 104 + 16]
    mov x2, x23
    mov x4, x25                 // off
    mov x5, 0
    mov x6, x22
    ldr x7, [x26, kyogre.TK_LINE]
    bl add_const_int
    ldr x12, [sp], 16
    add x25, x25, x12
    b .st_lp

.st_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    b .st_lp

.st_done:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    // Tail-pad struct size to max_align when `layout=c` / `layout=abi`
    ldr x4, [sp, 112]
    cbz x4, .st_emit_sz
    ldr x5, [sp, 120]
    sub x6, x5, 1
    add x25, x25, x6
    bic x25, x25, x6
.st_emit_sz:
    mov x0, x24
    adr x1, .s_SIZE
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    mov x2, x23
    mov x4, x25                 // total size
    mov x5, 0
    mov x6, x22
    mov x7, x27
    bl add_const_int
    // Emit <Struct>.ALIGN (1 for packed, max_align for layout=c/explicit align)
    mov x0, x24
    adr x1, .s_ALIGN
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    mov x2, x23
    ldr x4, [sp, 120]
    mov x5, 0
    mov x6, x22
    mov x7, x27
    bl add_const_int
    b .ret

.err_type:
    mov x0, x22
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_st_type
    bl sys.diag_err
    b .st_skip
.err_field:
    mov x0, x22
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_st_fld
    bl sys.diag_err
.st_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .st_lp
.err_hdr:
    mov x0, x22
    mov x1, x27
    adr x2, .m_st_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .ret
.err_eof:
    mov x0, x22
    mov x1, x27
    adr x2, .m_st_eof
    bl sys.diag_err
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
.s_end:    byte "end", 0
.s_pad:    byte "pad", 0
.s_align:  byte "align", 0
.s_SIZE:   byte "SIZE", 0
.s_ALIGN:  byte "ALIGN", 0
.s_packed: byte "packed", 0
.s_layout: byte "layout", 0
.s_lay_c:  byte "c", 0
.s_lay_abi: byte "abi", 0
.m_st_hdr:  byte "malformed or reserved struct name", 0
.m_st_fld:  byte "malformed field inside struct", 0
.m_st_type: byte "unknown field type inside struct", 0
.m_st_pad:  byte "invalid pad count inside struct", 0
.m_st_al:   byte "align inside struct requires a positive power of two", 0
.m_st_eof:  byte "unterminated struct before EOF", 0

align 4
// parse_enum_decl(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
parse_enum_decl:
    stp x29, x30, [sp, -128]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    stp x2, x7, [sp, 112]       // [sp,112]=bits, [sp,120]=kw_line
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file

    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_hdr
    ldr x23, [x0, kyogre.TK_TEXT] // ename
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x23
    bl is_reserved
    cbnz x0, .err_hdr
    mov x0, x23
    bl find_mod_by_name
    cmp x0, 0
    b.ge .err_hdr
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol

    mov x24, 0                  // next_val.lo
    mov x25, 0                  // next_val.hi
    mov x27, 0                  // count
.en_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x26, x0                 // t0
    ldr x9, [x26, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_EOF
    b.eq .err_eof
    cmp x9, kyogre.TOK_NEWLINE
    b.ne .en_item
    add x8, x8, 1
    str x8, [x21]
    b .en_lp

.en_item:
    cmp x9, kyogre.TOK_IDENT
    b.ne .err_item
    ldr x0, [x26, kyogre.TK_TEXT]
    adr x1, .e_end
    bl sys.streq
    cbnz x0, .en_done

    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .en_add
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_EQ
    b.ne .en_add
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .en_skip
    ldr x1, [sp, 96]
    ldr x2, [sp, 104]
    bl eval_layout_int
    cbz x2, .en_eol
    mov x24, x0
    mov x25, x1
.en_add:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    mov x0, x23                 // ename
    ldr x1, [x26, kyogre.TK_TEXT]
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    ldr x2, [sp, 112]
    mov x4, x24
    mov x5, x25
    mov x6, x22
    ldr x7, [x26, kyogre.TK_LINE]
    bl add_const_int
    adds x24, x24, 1
    adc  x25, x25, xzr
    add  x27, x27, 1
    b .en_lp
.en_eol:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    b .en_lp

.en_done:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    mov x0, x23
    adr x1, .e_COUNT
    bl sys.str_join_dot
    mov x3, x0
    ldr x0, [sp, 96]
    ldr x1, [sp, 104]
    ldr x2, [sp, 112]
    mov x4, x27
    mov x5, 0
    mov x6, x22
    ldr x7, [sp, 120]
    bl add_const_int
    b .ret

.err_item:
    mov x0, x22
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_en_item
    bl sys.diag_err
.en_skip:
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .en_lp
.err_hdr:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_en_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .ret
.err_eof:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_en_eof
    bl sys.diag_err
.ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 128
    ret
.e_end:     byte "end", 0
.e_COUNT:   byte "COUNT", 0
.m_en_hdr:  byte "malformed or reserved enum name", 0
.m_en_item: byte "malformed entry inside enum", 0
.m_en_eof:  byte "unterminated enum before EOF", 0

align 4
// record_assert(x0=mod, x1=scope, x2=lhs, x3=op, x4=rhs, x5=line, x6=file, x7=no_dollar)
record_assert:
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
    mov x26, x7                 // no_dollar

    ldr x0, [x28, kyogre.ST_ACT_REG]
    cmp x0, 0
    b.lt .as_main_sink
    bl reg_ptr
    mov x27, x0                 // Region*
    ldr x7, [x27, kyogre.RG_ASRT_LEN]
    ldr x8, [x27, kyogre.RG_ASRT_CAP]
    cmp x7, x8
    b.lt .as_reg_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x27, kyogre.RG_ASSERTS]
    ldr x2, [x27, kyogre.RG_ASRT_LEN]
    lsl x2, x2, 6
    cbz x2, .as_reg_nocopy
    mov x3, x11
.as_reg_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .as_reg_cpy
.as_reg_nocopy:
    str x11, [x27, kyogre.RG_ASSERTS]
    str x9,  [x27, kyogre.RG_ASRT_CAP]
.as_reg_have:
    ldr x7, [x27, kyogre.RG_ASRT_LEN]
    ldr x8, [x27, kyogre.RG_ASSERTS]
    add x8, x8, x7, lsl 6
    str x19, [x8, kyogre.AS_MOD]
    str x20, [x8, kyogre.AS_SCOPE]
    ldr x9,  [x27, kyogre.RG_STMT_LEN]
    mov x10, -1
    cmp x26, 0
    csel x9, x10, x9, ne
    str x9,  [x8, kyogre.AS_STMT]
    str x21, [x8, kyogre.AS_LHS]
    str x22, [x8, kyogre.AS_OP]
    str x23, [x8, kyogre.AS_RHS]
    str x24, [x8, kyogre.AS_LINE]
    str x25, [x8, kyogre.AS_FILE]
    add x7, x7, 1
    str x7, [x27, kyogre.RG_ASRT_LEN]
    b .as_ret

.as_main_sink:
    ldr x7, [x28, kyogre.ST_ASSERT_LEN]
    ldr x8, [x28, kyogre.ST_ASSERT_CAP]
    cmp x7, x8
    b.lt .as_have
    lsl x9, x8, 1
    mov x10, 32
    cmp x8, 0
    csel x9, x10, x9, eq
    lsl x0, x9, 6
    str x9, [sp, -16]!
    bl sys.alloc
    ldr x9, [sp], 16
    mov x11, x0
    ldr x1, [x28, kyogre.ST_ASSERTS]
    ldr x2, [x28, kyogre.ST_ASSERT_LEN]
    lsl x2, x2, 6
    cbz x2, .as_nocopy
    mov x3, x11
.as_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .as_cpy
.as_nocopy:
    str x11, [x28, kyogre.ST_ASSERTS]
    str x9,  [x28, kyogre.ST_ASSERT_CAP]
.as_have:
    ldr x7, [x28, kyogre.ST_ASSERT_LEN]
    ldr x8, [x28, kyogre.ST_ASSERTS]
    add x8, x8, x7, lsl 6
    str x19, [x8, kyogre.AS_MOD]
    str x20, [x8, kyogre.AS_SCOPE]
    ldr x9,  [x28, kyogre.ST_STMT_LEN]
    mov x10, -1
    cmp x26, 0
    csel x9, x10, x9, ne
    str x9,  [x8, kyogre.AS_STMT]
    str x21, [x8, kyogre.AS_LHS]
    str x22, [x8, kyogre.AS_OP]
    str x23, [x8, kyogre.AS_RHS]
    str x24, [x8, kyogre.AS_LINE]
    str x25, [x8, kyogre.AS_FILE]
    add x7, x7, 1
    str x7, [x28, kyogre.ST_ASSERT_LEN]

.as_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

// validate_asserts()
validate_asserts:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]

    ldr x19, [x28, kyogre.ST_ASSERT_LEN]
    cbz x19, .va_ret
    ldr x20, [x28, kyogre.ST_ASSERTS]
    mov x21, 0
.va_lp:
    cmp x21, x19
    b.ge .va_ret
    add x22, x20, x21, lsl 6
    ldr x1, [x22, kyogre.AS_MOD]
    str x1, [x28, kyogre.ST_CUR_MOD]
    ldr x1, [x22, kyogre.AS_SCOPE]
    str x1, [x28, kyogre.ST_CUR_SCOPE]
    ldr x1, [x22, kyogre.AS_FILE]
    str x1, [x28, kyogre.ST_CUR_FILE]
    ldr x0, [x22, kyogre.AS_STMT]
    cmp x0, 0
    b.lt .va_no_dol
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    ldr x2, [x28, kyogre.ST_STMT_LEN]
    ldr x3, [x28, kyogre.ST_ORG]
    cmp x0, x2
    b.ge .va_end_dol
    bl stmt_ptr
    ldr x4, [x0, kyogre.SN_OFFSET]
    add x3, x3, x4
    ldr x4, [x0, kyogre.SN_FRAME_ID]
    str x4, [x28, kyogre.ST_EVAL_FRAME]
    b .va_set_dol
.va_end_dol:
    ldr x4, [x28, kyogre.ST_OUT_LEN]
    add x3, x3, x4
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
.va_set_dol:
    str x3, [x28, kyogre.ST_CUR_DOLLAR]
    b .va_eval
.va_no_dol:
    mov x3, 1
    str x3, [x28, kyogre.ST_DOLLAR_INV]
    str xzr, [x28, kyogre.ST_EVAL_FRAME]
.va_eval:
    ldr x0, [x22, kyogre.AS_LHS]
    bl expr.eval
    cbz x3, .va_nx
    mov x23, x0                 // lhs.lo
    mov x24, x1                 // lhs.hi
    ldr x25, [x22, kyogre.AS_OP]
    cbnz x25, .va_cmp
    orr x4, x23, x24
    cbnz x4, .va_nx
    b .va_fail
.va_cmp:
    ldr x0, [x22, kyogre.AS_RHS]
    bl expr.eval
    cbz x3, .va_nx
    mov x3, x0                  // rhs.lo
    mov x4, x1                  // rhs.hi
    mov x0, x23                 // lhs.lo
    mov x1, x24                 // lhs.hi
    mov x2, x25                 // op
    bl eval_cmp_i128
    cbnz x0, .va_nx
.va_fail:
    ldr x0, [x22, kyogre.AS_FILE]
    ldr x1, [x22, kyogre.AS_LINE]
    adr x2, .m_asrt_fail
    bl sys.diag_err
.va_nx:
    str xzr, [x28, kyogre.ST_DOLLAR_INV]
    add x21, x21, 1
    b .va_lp
.va_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.m_asrt_fail: byte "assertion failed", 0

align 4
// ---- Region Lookup & Emission Helpers ----
// find_region(x0=mod_idx, x1=name) -> x0=rid or -1
find_region:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, 0
    ldr x22, [x28, kyogre.ST_REG_LEN]
.fr_lp:
    cmp x21, x22
    b.ge .fr_no
    mov x0, x21
    bl reg_ptr
    ldr x2, [x0, kyogre.RG_MOD]
    cmp x2, x19
    b.ne .fr_nx
    ldr x1, [x0, kyogre.RG_NAME]
    mov x0, x20
    bl sys.streq
    cbnz x0, .fr_yes
.fr_nx:
    add x21, x21, 1
    b .fr_lp
.fr_yes:
    mov x0, x21
    b .fr_ret
.fr_no:
    mov x0, -1
.fr_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_or_create_region(x0=mod_idx, x1=name) -> x0=rid
find_or_create_region:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl find_region
    cmp x0, 0
    b.ge .foc_ret
    ldr x2, [x28, kyogre.ST_REG_LEN]
    cmp x2, REG_MAX
    b.lt .foc_cap_ok
    adr x0, s_lim_reg_max
    b fatal_limit
.foc_cap_ok:
    add x3, x2, 1
    str x3, [x28, kyogre.ST_REG_LEN]
    mov x0, x2
    str x2, [sp, -16]!
    bl reg_ptr
    str x19, [x0, kyogre.RG_MOD]
    str x20, [x0, kyogre.RG_NAME]
    mov x4, 1
    str x4, [x0, kyogre.RG_ALIGN]
    ldr x0, [sp], 16
.foc_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// emit_region_into_current(x0=rid)
emit_region_into_current:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    str x0, [sp, -16]!          // save rid on stack

    bl reg_ptr
    mov x19, x0                 // Region* r
    mov x1, 1
    str x1, [x19, kyogre.RG_EMITTED]
    bl mark_org_blocked

    // Honor region align=N on emit (raw mode & enclosing region)
    ldr x9, [x19, kyogre.RG_ALIGN]
    cmp x9, 1
    b.ls .es_no_align
    ldr x10, [x19, kyogre.RG_STMT_LEN]
    cbz x10, .es_no_align
    ldr x11, [x28, kyogre.ST_ACT_REG]
    cmp x11, 0
    b.lt .es_add_al
    mov x0, x11
    str x9, [sp, -16]!
    bl reg_ptr
    ldr x9, [sp], 16
    ldr x12, [x0, kyogre.RG_ALIGN]
    cmp x9, x12
    b.ls .es_add_al
    str x9, [x0, kyogre.RG_ALIGN]
.es_add_al:
    ldr x24, [x19, kyogre.RG_STMTS]
    mov x0, kyogre.STMT_ALIGN
    ldr x1, [x24, kyogre.SN_FILE]
    ldr x2, [x24, kyogre.SN_LINE]
    ldr x3, [x24, kyogre.SN_MOD]
    mov x4, -1
    ldr x5, [x24, kyogre.SN_BITS]
    str x9, [sp, -16]!
    bl add_stmt
    ldr x9, [sp], 16
    str x9, [x0, kyogre.SN_ARG1]
    str xzr, [x0, kyogre.SN_ARG2]
    ldr x11, [x28, kyogre.ST_ACT_REG]
    cmp x11, 0
    b.ge .es_no_align
    ldr x12, [sp]               // saved rid
    str x12, [x0, kyogre.SN_SRC_REG]
.es_no_align:
    add sp, sp, 16              // pop saved rid

    bl cur_stmt_count
    mov x20, x0                 // base = cur_stmt_count()

    // Splice r->stmts[0..stmt_len)
    ldr x21, [x19, kyogre.RG_STMTS]
    ldr x22, [x19, kyogre.RG_STMT_LEN]
    mov x23, 0
.es_lp:
    cmp x23, x22
    b.ge .es_done
    mov x4, kyogre.SN_SIZE
    madd x24, x23, x4, x21      // src Stmt*
    ldr x0, [x24, kyogre.SN_KIND]
    ldr x1, [x24, kyogre.SN_FILE]
    ldr x2, [x24, kyogre.SN_LINE]
    ldr x3, [x24, kyogre.SN_MOD]
    ldr x4, [x24, kyogre.SN_SCOPE]
    ldr x5, [x24, kyogre.SN_BITS]
    bl add_stmt
    // x0=dst Stmt*, x1=new_idx; copy remaining fields (offset..arg3)
    ldr x6, [x24, kyogre.SN_OFFSET]
    str x6, [x0, kyogre.SN_OFFSET]
    ldr x6, [x24, kyogre.SN_SIZE_B]
    str x6, [x0, kyogre.SN_SIZE_B]
    ldr x6, [x24, kyogre.SN_ARG1]
    str x6, [x0, kyogre.SN_ARG1]
    ldr x7, [x24, kyogre.SN_ARG2]
    str x7, [x0, kyogre.SN_ARG2]
    ldr x8, [x24, kyogre.SN_ARG3]
    str x8, [x0, kyogre.SN_ARG3]
    ldr x8, [x24, kyogre.SN_SRC_REG]
    str x8, [x0, kyogre.SN_SRC_REG]
    ldr x8, [x24, kyogre.SN_FRAME_ID]
    str x8, [x0, kyogre.SN_FRAME_ID]
    ldr x8, [x24, kyogre.SN_SUGAR]
    str x8, [x0, kyogre.SN_SUGAR]
    ldr x8, [x24, kyogre.SN_MECH_CALL]
    str x8, [x0, kyogre.SN_MECH_CALL]
    // If STMT_LABEL or STMT_ANCHOR with valid sym_idx:
    //   when emitting into an active region, re-home sym->SM_REG_IDX = ST_ACT_REG
    //   for STMT_ANCHOR, update sym->SM_ADDR_DEF = new_idx
    ldr x9, [x24, kyogre.SN_KIND]
    cbz x9, .es_upd_sym         // STMT_LABEL == 0
    cmp x9, kyogre.STMT_ANCHOR
    b.ne .es_nx
.es_upd_sym:
    cmp x6, 0
    b.lt .es_nx
    mov x25, x1                 // new_idx
    mov x0, x6
    bl sym_ptr
    ldr x10, [x28, kyogre.ST_ACT_REG]
    cmp x10, 0
    b.lt .es_chk_anc
    str x10, [x0, kyogre.SM_REG_IDX]
.es_chk_anc:
    ldr x9, [x24, kyogre.SN_KIND]
    cmp x9, kyogre.STMT_ANCHOR
    b.ne .es_nx
    str x25, [x0, kyogre.SM_ADDR_DEF]
.es_nx:
    add x23, x23, 1
    b .es_lp
.es_done:
    str xzr, [x19, kyogre.RG_STMT_LEN]

    // Splice r->asserts[0..asrt_len)
    ldr x21, [x19, kyogre.RG_ASSERTS]
    ldr x22, [x19, kyogre.RG_ASRT_LEN]
    mov x23, 0
.ea_lp:
    cmp x23, x22
    b.ge .ea_done
    add x24, x21, x23, lsl 6
    ldr x0, [x24, kyogre.AS_MOD]
    ldr x1, [x24, kyogre.AS_SCOPE]
    ldr x2, [x24, kyogre.AS_LHS]
    ldr x3, [x24, kyogre.AS_OP]
    ldr x4, [x24, kyogre.AS_RHS]
    ldr x5, [x24, kyogre.AS_LINE]
    ldr x6, [x24, kyogre.AS_FILE]
    mov x7, 0
    bl record_assert
    // Fix up the just-recorded AssertCheck's AS_STMT to (src.AS_STMT >= 0 ? src.AS_STMT + base : -1)
    ldr x9, [x24, kyogre.AS_STMT]
    cmp x9, 0
    b.lt .ea_fix_set
    add x9, x9, x20
.ea_fix_set:
    ldr x0, [x28, kyogre.ST_ACT_REG]
    cmp x0, 0
    b.lt .ea_fix_main
    bl reg_ptr
    ldr x7, [x0, kyogre.RG_ASRT_LEN]
    sub x7, x7, 1
    ldr x8, [x0, kyogre.RG_ASSERTS]
    add x8, x8, x7, lsl 6
    str x9, [x8, kyogre.AS_STMT]
    b .ea_nx
.ea_fix_main:
    ldr x7, [x28, kyogre.ST_ASSERT_LEN]
    sub x7, x7, 1
    ldr x8, [x28, kyogre.ST_ASSERTS]
    add x8, x8, x7, lsl 6
    str x9, [x8, kyogre.AS_STMT]
.ea_nx:
    add x23, x23, 1
    b .ea_lp
.ea_done:
    str xzr, [x19, kyogre.RG_ASRT_LEN]

    // Splice r->mcases[0..mcase_len)
    ldr x21, [x19, kyogre.RG_MCASES]
    ldr x22, [x19, kyogre.RG_MCASE_LEN]
    mov x23, 0
.em_lp:
    cmp x23, x22
    b.ge .em_done
    add x24, x21, x23, lsl 6
    ldr x0, [x24, kyogre.MC_MID]
    ldr x1, [x24, kyogre.MC_MOD]
    ldr x2, [x24, kyogre.MC_SCOPE]
    ldr x3, [x24, kyogre.MC_IS_ZERO]
    ldr x4, [x24, kyogre.MC_EXPR]
    ldr x5, [x24, kyogre.MC_LINE]
    ldr x6, [x24, kyogre.MC_FILE]
    bl record_match_case
    ldr x9, [x24, kyogre.MC_STMT_IDX]
    add x9, x9, x20
    ldr x0, [x28, kyogre.ST_ACT_REG]
    cmp x0, 0
    b.lt .em_fix_main
    bl reg_ptr
    ldr x7, [x0, kyogre.RG_MCASE_LEN]
    sub x7, x7, 1
    ldr x8, [x0, kyogre.RG_MCASES]
    add x8, x8, x7, lsl 6
    str x9, [x8, kyogre.MC_STMT_IDX]
    b .em_nx
.em_fix_main:
    ldr x7, [x28, kyogre.ST_MCASE_LEN]
    sub x7, x7, 1
    ldr x8, [x28, kyogre.ST_MCASES]
    add x8, x8, x7, lsl 6
    str x9, [x8, kyogre.MC_STMT_IDX]
.em_nx:
    add x23, x23, 1
    b .em_lp
.em_done:
    str xzr, [x19, kyogre.RG_MCASE_LEN]

    // Splice r->marms[0..marm_len) with +base (x20) rebasing for direct-match-dispatch
    ldr x21, [x19, kyogre.RG_MARMS]
    ldr x22, [x19, kyogre.RG_MARM_LEN]
    cbz x21, .em_marm_done
    cbz x22, .em_marm_done
    mov x23, 0
.em_marm_lp:
    cmp x23, x22
    b.ge .em_marm_done
    lsl x24, x23, 6
    add x24, x21, x24           // src MatchArmMeta*
    ldr x0, [x28, kyogre.ST_ACT_REG]
    cmp x0, 0
    b.lt .em_marm_main
    bl reg_ptr
    mov x25, x0
    ldr x8, [x25, kyogre.RG_MARMS]
    cbnz x8, .em_marm_rh
    mov x0, 1024 * kyogre.MAM_SIZE
    bl sys.alloc
    str x0, [x25, kyogre.RG_MARMS]
    mov x8, x0
.em_marm_rh:
    ldr x9, [x25, kyogre.RG_MARM_LEN]
    cmp x9, 1024
    b.ge .em_marm_nx
    add x10, x9, 1
    str x10, [x25, kyogre.RG_MARM_LEN]
    b .em_marm_cp
.em_marm_main:
    ldr x8, [x28, kyogre.ST_MARMS]
    cbnz x8, .em_marm_mh
    mov x0, 1024 * kyogre.MAM_SIZE
    bl sys.alloc
    str x0, [x28, kyogre.ST_MARMS]
    mov x8, x0
.em_marm_mh:
    ldr x9, [x28, kyogre.ST_MARM_LEN]
    cmp x9, 1024
    b.ge .em_marm_nx
    add x10, x9, 1
    str x10, [x28, kyogre.ST_MARM_LEN]
.em_marm_cp:
    lsl x9, x9, 6
    add x8, x8, x9
    ldr x1, [x24, kyogre.MAM_FILE]
    str x1, [x8,  kyogre.MAM_FILE]
    ldr x1, [x24, kyogre.MAM_LINE]
    str x1, [x8,  kyogre.MAM_LINE]
    ldr x1, [x24, kyogre.MAM_CMP_START]
    add x1, x1, x20
    str x1, [x8,  kyogre.MAM_CMP_START]
    ldr x1, [x24, kyogre.MAM_BODY_START]
    add x1, x1, x20
    str x1, [x8,  kyogre.MAM_BODY_START]
    ldr x1, [x24, kyogre.MAM_BODY_END]
    add x1, x1, x20
    str x1, [x8,  kyogre.MAM_BODY_END]
    ldr x1, [x24, kyogre.MAM_HAS_EXIT]
    str x1, [x8,  kyogre.MAM_HAS_EXIT]
    ldr x2, [x24, kyogre.MAM_EXIT_IDX]
    cbz x1, .em_marm_ex0
    add x2, x2, x20
.em_marm_ex0:
    str x2, [x8,  kyogre.MAM_EXIT_IDX]
    ldr x1, [x24, kyogre.MAM_MOD]
    str x1, [x8,  kyogre.MAM_MOD]
.em_marm_nx:
    add x23, x23, 1
    b .em_marm_lp
.em_marm_done:
    str xzr, [x19, kyogre.RG_MARM_LEN]

    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

// parse_reserve_type(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod) -> x0=size, x1=align, x2=ok
align 4
parse_reserve_type:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    str x25, [sp, 64]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prt_fail
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    mov x24, x0
    ldr x5, [x24, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_IDENT
    b.ne .prt_fail
    ldr x25, [x24, kyogre.TK_TEXT]
    add x4, x4, 1
    str x4, [x21]
    mov x0, x25
    mov x1, 64
    bl lookup_prim_type
    cbz x0, .prt_struct
    mov x1, x0
    mov x2, 1
    b .prt_ret
.prt_struct:
    ldr x4, [x21]
    mov x6, x23
    mov x7, x25
    add x8, x4, 1
    cmp x8, x20
    b.ge .prt_unqual
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_DOT
    b.ne .prt_unqual
    mov x0, x19
    add x1, x4, 1
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_IDENT
    b.ne .prt_fail
    ldr x7, [x0, kyogre.TK_TEXT]
    mov x0, x25
    bl find_mod_by_name
    mov x6, x0
    add x4, x4, 2
    str x4, [x21]
.prt_unqual:
    mov x0, x7
    adr x1, .prt_s_size
    bl sys.str_join_dot
    mov x1, x0
    mov x0, x6
    bl find_ordinary_sym
    cmp x0, 0
    b.lt .prt_fail
    mov x24, x0
    bl sym_ptr
    ldr x1, [x0, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_CONST
    b.ne .prt_fail
    ldr x0, [x0, kyogre.SM_ADDR]
    bl expr.eval
    cbz x3, .prt_fail
    mov x24, x0
    mov x25, 8
    b .prt_array
.prt1: mov x24, 1
    mov x25, 1
    b .prt_array
.prt2: mov x24, 2
    mov x25, 2
    b .prt_array
.prt4: mov x24, 4
    mov x25, 4
    b .prt_array
.prt8: mov x24, 8
    mov x25, 8
.prt_array:
    mov x6, 1
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prt_done
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_LBRACKET
    b.ne .prt_done
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .prt_fail
    mov x1, x23
    mov x2, 0
    bl eval_layout_int
    cbz x2, .prt_fail
    cbnz x1, .prt_fail
    cbz x0, .prt_fail
    mov x6, x0
    ldr x4, [x21]
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_RBRACKET
    b.ne .prt_fail
    add x4, x4, 1
    str x4, [x21]
.prt_done:
    mul x0, x24, x6
    mov x1, x25
    mov x2, 1
    b .prt_ret
.prt_fail:
    mov x0, 0
    mov x1, 1
    mov x2, 0
.prt_ret:
    ldr x25, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret
.prt_u8: byte "u8",0
.prt_i8: byte "i8",0
.prt_u16: byte "u16",0
.prt_i16: byte "i16",0
.prt_u32: byte "u32",0
.prt_i32: byte "i32",0
.prt_f32: byte "f32",0
.prt_u64: byte "u64",0
.prt_i64: byte "i64",0
.prt_f64: byte "f64",0
.prt_s_size: byte "SIZE",0
align 4

// bind_region_params(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=rid, x5=caller_mod, x6=caller_scope) -> x0=ok
align 4
bind_region_params:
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
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_no_args
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_LPAREN
    b.ne .brp_no_args
    add x4, x4, 1
    str x4, [x21]
.brp_loop:
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_RPAREN
    b.eq .brp_close
    cmp x5, kyogre.TOK_IDENT
    b.ne .brp_err
    mov x26, x0                 // token*
    ldr x27, [x26, kyogre.TK_TEXT]
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_EQ
    b.ne .brp_err
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .brp_err
    mov x6, x0                 // arg Expr*
    mov x0, x23
    bl reg_ptr
    ldr x7, [x0, kyogre.RG_PARAMS]
    ldr x8, [x0, kyogre.RG_PARAM_LEN]
    mov x9, 0
.brp_find:
    cmp x9, x8
    b.ge .brp_unknown
    mov x10, kyogre.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, kyogre.RP_NAME]
    mov x1, x27
    bl sys.streq
    cbnz x0, .brp_bind
    add x9, x9, 1
    b .brp_find
.brp_bind:
    mov x10, kyogre.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, kyogre.RP_ARG]
    cbnz x0, .brp_err
    str x6, [x11, kyogre.RP_ARG]
    str x24, [x11, kyogre.RP_ARG_MOD]
    str x25, [x11, kyogre.RP_ARG_SCOPE]
    ldr x0, [x28, kyogre.ST_ACT_REG]
    str x0, [x11, kyogre.RP_ARG_REGION]
    ldr x4, [x21]
    cmp x4, x20
    b.ge .brp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_RPAREN
    b.eq .brp_loop
    cmp x5, kyogre.TOK_COMMA
    b.ne .brp_err
    add x4, x4, 1
    str x4, [x21]
    b .brp_loop
.brp_close:
    add x4, x4, 1
    str x4, [x21]
.brp_no_args:
    mov x0, x23
    bl reg_ptr
    ldr x7, [x0, kyogre.RG_PARAMS]
    ldr x8, [x0, kyogre.RG_PARAM_LEN]
    mov x9, 0
.brp_req:
    cmp x9, x8
    b.ge .brp_ok
    mov x10, kyogre.RP_SIZE
    madd x11, x9, x10, x7
    ldr x0, [x11, kyogre.RP_ARG]
    cbnz x0, .brp_req_nx
    ldr x0, [x11, kyogre.RP_DEFAULT]
    cbz x0, .brp_err
.brp_req_nx:
    add x9, x9, 1
    b .brp_req
.brp_ok:
    mov x0, 1
    b .brp_ret
.brp_unknown:
.brp_err:
    mov x0, x22
    mov x1, 1
    adr x2, .m_brp
    bl sys.diag_err
    mov x0, 0
.brp_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret
.m_brp: byte "invalid or incomplete region emit arguments", 0
align 4

// parse_region_params(x0=toks, x1=ntoks, x2=pos_ptr, x3=file) -> x0=params, x1=count
align 4
parse_region_params:
    ldr x4, [x2]
    cmp x4, x1
    b.ge .prp_none
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_LPAREN
    b.ne .prp_none_frame
    add x4, x4, 1
    str x4, [x21]
    mov x0, 14336
    bl sys.alloc
    mov x23, x0
    mov x24, 0
.prp_loop:
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_RPAREN
    b.eq .prp_done
    cmp x5, kyogre.TOK_IDENT
    b.ne .prp_err
    ldr x6, [x0, kyogre.TK_TEXT]
    cmp x24, 256
    b.ge .prp_err
    mov x9, 0
.prp_dup_lp:
    cmp x9, x24
    b.ge .prp_dup_done
    mov x7, kyogre.RP_SIZE
    madd x8, x9, x7, x23
    str x6, [sp, -16]!
    ldr x0, [x8, kyogre.RP_NAME]
    mov x1, x6
    bl sys.streq
    ldr x6, [sp], 16
    cbnz x0, .prp_err
    add x9, x9, 1
    b .prp_dup_lp
.prp_dup_done:
    mov x7, kyogre.RP_SIZE
    madd x8, x24, x7, x23
    str x6, [x8, kyogre.RP_NAME]
    str xzr, [x8, kyogre.RP_DEFAULT]
    str xzr, [x8, kyogre.RP_ARG]
    mov x6, -1
    str x6, [x8, kyogre.RP_ARG_MOD]
    str x6, [x8, kyogre.RP_ARG_SCOPE]
    str x6, [x8, kyogre.RP_ARG_REGION]
    str xzr, [x8, kyogre.RP_EVAL]
    add x4, x4, 1
    str x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_EQ
    b.ne .prp_after_name
    add x4, x4, 1
    str x4, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .prp_err
    mov x7, kyogre.RP_SIZE
    madd x8, x24, x7, x23
    str x0, [x8, kyogre.RP_DEFAULT]
.prp_after_name:
    add x24, x24, 1
    ldr x4, [x21]
    cmp x4, x20
    b.ge .prp_err
    mov x0, x19
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_RPAREN
    b.eq .prp_loop
    cmp x5, kyogre.TOK_COMMA
    b.ne .prp_err
    add x4, x4, 1
    str x4, [x21]
    b .prp_loop
.prp_done:
    add x4, x4, 1
    str x4, [x21]
    mov x0, x23
    mov x1, x24
    b .prp_ret
.prp_none_frame:
    mov x0, 0
    mov x1, 0
.prp_ret:
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret
.prp_none:
    mov x0, 0
    mov x1, 0
    ret
.prp_err:
    mov x0, x22
    mov x1, 1
    adr x2, .m_prp
    bl sys.diag_err
    mov x0, 0
    mov x1, 0
    b .prp_ret
.m_prp: byte "invalid parameter list in 'region'", 0
align 4

// ---- Region Attributes (align=N, requires=feat1+feat2, alloc/write/exec/nobits) ----
// parse_region_attrs(x0=toks, x1=ntoks, x2=pos_ptr, x3=file, x4=mod_idx, x5=cur_scope)
//   -> x0=ok(1/0), x1=reqs_mask, x2=align_val, x3=has_attrs(1/0), x4=elf_attrs
align 4
parse_region_attrs:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    str xzr, [sp, 88]           // [sp, 88] = elf_attrs
    str xzr, [sp, 96]           // [sp, 96] = address expression

    mov x19, x0                 // toks
    mov x20, x1                 // ntoks
    mov x21, x2                 // pos_ptr
    mov x22, x3                 // file
    mov x23, x4                 // mod_idx
    mov x24, x5                 // cur_scope
    mov x25, 0                  // reqs_mask
    mov x26, 1                  // align_val
    mov x27, 0                  // has_attrs

.pra_loop:
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_ok
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_COMMA
    b.ne .pra_ok
    // consume ','
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    cmp x1, x20
    b.ge .pra_err_attr
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_IDENT
    b.ne .pra_err_attr
    ldr x9, [x0, kyogre.TK_TEXT]
    ldr x10, [x0, kyogre.TK_LINE]
    stp x9, x10, [sp, -16]!     // save [sp]=attr_name, [sp+8]=attr_line
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x27, 1

    // Check 'requires'
    mov x0, x9
    adr x1, .ka_requires
    bl sys.strcaseeq
    cbnz x0, .pra_requires

    // Check 'align'
    ldr x0, [sp]
    adr x1, .ka_align
    bl sys.strcaseeq
    cbnz x0, .pra_align

    // Check 'address'
    ldr x0, [sp]
    adr x1, .ka_address
    bl sys.strcaseeq
    cbnz x0, .pra_address

    // Check ELF attributes (alloc/write/exec/nobits) -> allowed only in FMT_ELF64_OBJ
    ldr x0, [sp]
    adr x1, .ka_alloc
    bl sys.strcaseeq
    mov x11, kyogre.REG_ATTR_ALLOC
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_write
    bl sys.strcaseeq
    mov x11, kyogre.REG_ATTR_WRITE
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_exec
    bl sys.strcaseeq
    mov x11, kyogre.REG_ATTR_EXEC
    cbnz x0, .pra_elf_bit
    ldr x0, [sp]
    adr x1, .ka_nobits
    bl sys.strcaseeq
    mov x11, kyogre.REG_ATTR_NOBITS
    cbnz x0, .pra_elf_bit
    add sp, sp, 16
    b .pra_err_attr
.pra_elf_bit:
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.ne .pra_err_elf
    add sp, sp, 16
    ldr x4, [sp, 88]
    orr x4, x4, x11
    str x4, [sp, 88]
    b .pra_loop

.pra_requires:
    add sp, sp, 16
    ldr x4, [sp, 88]
    orr x4, x4, kyogre.REG_ATTR_HAS_REQUIRES
    str x4, [sp, 88]
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_req
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_EQ
    b.ne .pra_err_req
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
.pra_req_item:
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_req
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_IDENT
    b.ne .pra_err_req
    ldr x9, [x0, kyogre.TK_TEXT]
    ldr x10, [x0, kyogre.TK_LINE]
    stp x9, x10, [sp, -16]!
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]

    // Match feature token and validate architecture
    mov x0, x9
    adr x1, kf_asimd
    bl sys.strcaseeq
    cbz x0, .chk_sse2
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_AARCH64
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_ASIMD
    b .pra_req_more
.chk_sse2:
    ldr x0, [sp]
    adr x1, kf_sse2
    bl sys.strcaseeq
    cbz x0, .chk_sse41
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_SSE2
    b .pra_req_more
.chk_sse41:
    ldr x0, [sp]
    adr x1, kf_sse41
    bl sys.strcaseeq
    cbz x0, .chk_avx
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_SSE41
    b .pra_req_more
.chk_avx:
    ldr x0, [sp]
    adr x1, kf_avx
    bl sys.strcaseeq
    cbz x0, .chk_avx2
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_AVX
    b .pra_req_more
.chk_avx2:
    ldr x0, [sp]
    adr x1, kf_avx2
    bl sys.strcaseeq
    cbz x0, .chk_fma3
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_AVX2
    b .pra_req_more
.chk_fma3:
    ldr x0, [sp]
    adr x1, kf_fma3
    bl sys.strcaseeq
    cbz x0, .chk_shani
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_FMA3
    b .pra_req_more
.chk_shani:
    ldr x0, [sp]
    adr x1, kf_shani
    bl sys.strcaseeq
    cbz x0, .pra_err_feat_pop
    ldr x2, [x28, kyogre.ST_ARCH]
    cmp x2, kyogre.ARCH_X86
    b.ne .pra_err_arch_pop
    orr x25, x25, kyogre.CPU_FEAT_SHANI
.pra_req_more:
    add sp, sp, 16
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_loop
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_PLUS
    b.ne .pra_loop
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    b .pra_req_item

.pra_align:
    add sp, sp, 16
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_align
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_EQ
    b.ne .pra_err_align
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .pra_fail
    mov x1, x23
    mov x2, x24
    bl eval_layout_int
    cbz x2, .pra_fail
    cbnz x1, .pra_err_align
    cbz x0, .pra_err_align
    sub x3, x0, 1
    tst x0, x3
    b.ne .pra_err_align
    mov x26, x0
    b .pra_loop

.pra_address:
    add sp, sp, 16
    ldr x4, [x28, kyogre.ST_OUT_FMT]
    cmp x4, kyogre.FMT_ELF64_OBJ
    b.eq .pra_err_addr_obj
    ldr x1, [x21]
    cmp x1, x20
    b.ge .pra_err_attr
    mov x0, x19
    bl lexer.tok_ptr
    ldr x2, [x0, kyogre.TK_KIND]
    cmp x2, kyogre.TOK_EQ
    b.ne .pra_err_attr
    ldr x1, [x21]
    add x1, x1, 1
    str x1, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expr.parse
    cbz x0, .pra_fail
    str x0, [sp, 96]
    ldr x4, [sp, 88]
    orr x4, x4, kyogre.REG_ATTR_ADDRESS
    str x4, [sp, 88]
    b .pra_loop

.pra_ok:
    mov x0, 1
    mov x1, x25
    mov x2, x26
    mov x3, x27
    ldr x4, [sp, 88]
    ldr x5, [sp, 96]
    b .pra_ret
.pra_err_elf:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_elf
    bl sys.diag_err
    b .pra_fail
.pra_err_arch_pop:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_arch
    bl sys.diag_err
    b .pra_fail
.pra_err_feat_pop:
    ldr x1, [sp, 8]
    add sp, sp, 16
    mov x0, x22
    adr x2, .m_ra_feat
    bl sys.diag_err
    b .pra_fail
.pra_err_req:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_feat
    bl sys.diag_err
    b .pra_fail
.pra_err_addr_obj:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_addr_obj
    bl sys.diag_err
    b .pra_fail
.pra_err_align:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_align
    bl sys.diag_err
    b .pra_fail
.pra_err_attr:
    mov x0, x22
    mov x1, 1
    adr x2, .m_ra_attr
    bl sys.diag_err
.pra_fail:
    mov x0, 0
    mov x1, 0
    mov x2, 1
    mov x3, 0
    mov x4, 0
    mov x5, 0
.pra_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.ka_requires: byte "requires", 0
.ka_align:    byte "align", 0
.ka_address:  byte "address", 0
.ka_alloc:    byte "alloc", 0
.ka_write:    byte "write", 0
.ka_exec:     byte "exec", 0
.ka_nobits:   byte "nobits", 0
.m_ra_elf:    byte "region attributes (alloc/write/exec/nobits) cannot be represented in flat-binary output", 0
.m_ra_arch:   byte "CPU feature in 'requires=' is not valid for target architecture", 0
.m_ra_feat:   byte "unknown or invalid CPU feature in 'requires='", 0
.m_ra_align:  byte "'region' align must be a positive power of two", 0
.m_ra_addr_obj: byte "address regions are for raw address spaces; use a 'nobits' region for elf64-obj", 0
.m_ra_attr:   byte "unknown region attribute", 0
kf_asimd:     byte "asimd", 0
kf_sse2:      byte "sse2", 0
kf_sse41:     byte "sse41", 0
kf_avx:       byte "avx", 0
kf_avx2:      byte "avx2", 0
kf_fma3:      byte "fma3", 0
kf_shani:     byte "shani", 0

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
    tst x19, kyogre.CPU_FEAT_ASIMD
    b.eq .ocf_sse2
    adr x0, kf_asimd
    bl sys.out_cstr
    mov x20, 1
.ocf_sse2:
    tst x19, kyogre.CPU_FEAT_SSE2
    b.eq .ocf_sse41
    cbz x20, .ocf_sse2_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_sse2_p:
    adr x0, kf_sse2
    bl sys.out_cstr
    mov x20, 1
.ocf_sse41:
    tst x19, kyogre.CPU_FEAT_SSE41
    b.eq .ocf_avx
    cbz x20, .ocf_sse41_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_sse41_p:
    adr x0, kf_sse41
    bl sys.out_cstr
    mov x20, 1
.ocf_avx:
    tst x19, kyogre.CPU_FEAT_AVX
    b.eq .ocf_avx2
    cbz x20, .ocf_avx_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_avx_p:
    adr x0, kf_avx
    bl sys.out_cstr
    mov x20, 1
.ocf_avx2:
    tst x19, kyogre.CPU_FEAT_AVX2
    b.eq .ocf_fma3
    cbz x20, .ocf_avx2_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_avx2_p:
    adr x0, kf_avx2
    bl sys.out_cstr
    mov x20, 1
.ocf_fma3:
    tst x19, kyogre.CPU_FEAT_FMA3
    b.eq .ocf_shani
    cbz x20, .ocf_fma3_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_fma3_p:
    adr x0, kf_fma3
    bl sys.out_cstr
    mov x20, 1
.ocf_shani:
    tst x19, kyogre.CPU_FEAT_SHANI
    b.eq .ocf_ret
    cbz x20, .ocf_shani_p
    mov w0, '+'
    bl sys.out_push_byte
.ocf_shani_p:
    adr x0, kf_shani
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
    ldr x20, [x28, kyogre.ST_OUT_LEN]   // total binary bytes
    str xzr, [x28, kyogre.ST_OUT_LEN]   // reuse ST_OUT_BUF for map text

    // Accumulate breakdown: x21=code, x22=data, x23=fill, x24=align, x25=padto
    mov x21, 0
    mov x22, 0
    mov x23, 0
    mov x24, 0
    mov x25, 0
    mov x26, 0
    ldr x27, [x28, kyogre.ST_STMT_LEN]
.wm_cnt:
    cmp x26, x27
    b.ge .wm_hdr
    mov x0, x26
    bl stmt_ptr
    ldr x1, [x0, kyogre.SN_KIND]
    ldr x2, [x0, kyogre.SN_SIZE_B]
    cmp x1, kyogre.STMT_INSN
    b.eq .wm_c_code
    cmp x1, kyogre.STMT_DATA
    b.eq .wm_c_data
    cmp x1, kyogre.STMT_FILL
    b.eq .wm_c_fill
    cmp x1, kyogre.STMT_ALIGN
    b.eq .wm_c_align
    cmp x1, kyogre.STMT_PADTO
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
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.eq .wm_arch_a64
    adr x0, .wm_s_x86
    b .wm_arch_p
.wm_arch_a64:
    adr x0, .wm_s_a64
.wm_arch_p:
    bl sys.out_cstr
    ldr x1, [x28, kyogre.ST_ABI]
    cbz x1, .wm_no_abi
    adr x0, .wm_s_abi
    bl sys.out_cstr
    ldr x0, [x28, kyogre.ST_ABI_NAME]
    bl sys.out_cstr
    mov w0, '\n'
    bl sys.out_push_byte
.wm_no_abi:
    adr x0, .wm_s_org
    bl sys.out_cstr
    ldr x0, [x28, kyogre.ST_ORG]
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wm_s_req
    bl sys.out_cstr

    // Aggregate requires across all emitted regions
    mov x26, 0
    mov x27, 0                          // emitted_feats
    ldr x10, [x28, kyogre.ST_REG_LEN]
.wm_rf_lp:
    cmp x26, x10
    b.ge .wm_rf_done
    mov x0, x26
    bl reg_ptr
    ldr x1, [x0, kyogre.RG_EMITTED]
    cbz x1, .wm_rf_nx
    ldr x2, [x0, kyogre.RG_REQS]
    orr x27, x27, x2
.wm_rf_nx:
    add x26, x26, 1
    ldr x10, [x28, kyogre.ST_REG_LEN]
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

    // ## Modules & Regions
    adr x0, .wm_s_mods
    bl sys.out_cstr
    mov x21, 0                          // mod_idx
    ldr x22, [x28, kyogre.ST_MOD_LEN]
.wm_mod_lp:
    cmp x21, x22
    b.ge .wm_syms
    // Sum bytes for mod x21
    mov x23, 0                          // mbytes
    mov x24, 0
    ldr x25, [x28, kyogre.ST_STMT_LEN]
.wm_mb_lp:
    cmp x24, x25
    b.ge .wm_mb_done
    mov x0, x24
    bl stmt_ptr
    ldr x1, [x0, kyogre.SN_MOD]
    cmp x1, x21
    b.ne .wm_mb_nx
    ldr x2, [x0, kyogre.SN_SIZE_B]
    add x23, x23, x2
.wm_mb_nx:
    add x24, x24, 1
    b .wm_mb_lp
.wm_mb_done:
    adr x0, .wm_s_mod
    bl sys.out_cstr
    mov x0, x21
    bl mod_ptr
    mov x26, x0
    ldr x0, [x26, kyogre.MOD_NAME]
    bl sys.out_cstr
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    mov x0, x23
    bl sys.out_dec
    adr x0, .wm_s_bop
    bl sys.out_cstr
    ldr x0, [x26, kyogre.MOD_PATH]
    bl sys.out_cstr
    adr x0, .wm_s_cln
    bl sys.out_cstr

    // Regions belonging to mod x21
    mov x24, 0
    ldr x25, [x28, kyogre.ST_REG_LEN]
.wm_reg_lp:
    cmp x24, x25
    b.ge .wm_mod_nx
    mov x0, x24
    bl reg_ptr
    mov x26, x0
    ldr x1, [x26, kyogre.RG_MOD]
    cmp x1, x21
    b.ne .wm_reg_nx
    // Sum bytes for region x24 (address-only regions use their reservation cursor).
    mov x23, 0
    ldr x1, [x26, kyogre.RG_ATTRS]
    tst x1, kyogre.REG_ATTR_ADDRESS
    b.eq .wm_rb_init
    ldr x23, [x26, kyogre.RG_DATA_LEN]
    b .wm_rb_done
.wm_rb_init:
    mov x27, 0
    ldr x10, [x28, kyogre.ST_STMT_LEN]
.wm_rb_lp:
    cmp x27, x10
    b.ge .wm_rb_done
    mov x0, x27
    bl stmt_ptr
    ldr x1, [x0, kyogre.SN_SRC_REG]
    cmp x1, x24
    b.ne .wm_rb_nx
    ldr x2, [x0, kyogre.SN_SIZE_B]
    add x23, x23, x2
.wm_rb_nx:
    add x27, x27, 1
    ldr x10, [x28, kyogre.ST_STMT_LEN]
    b .wm_rb_lp
.wm_rb_done:
    adr x0, .wm_s_reg
    bl sys.out_cstr
    ldr x0, [x26, kyogre.RG_NAME]
    bl sys.out_cstr
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    mov x0, x23
    bl sys.out_dec
    ldr x1, [x26, kyogre.RG_ATTRS]
    tst x1, kyogre.REG_ATTR_ADDRESS
    b.eq .wm_reg_emit_state
    adr x0, .wm_s_address
    b .wm_reg_ep
.wm_reg_emit_state:
    ldr x1, [x26, kyogre.RG_EMITTED]
    cbz x1, .wm_reg_unem
    adr x0, .wm_s_em
    b .wm_reg_ep
.wm_reg_unem:
    adr x0, .wm_s_unem
.wm_reg_ep:
    bl sys.out_cstr
    ldr x27, [x26, kyogre.RG_REQS]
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
    ldr x22, [x28, kyogre.ST_SYM_LEN]
.wm_sym_lp:
    cmp x21, x22
    b.ge .wm_write
    mov x0, x21
    bl sym_ptr
    mov x23, x0
    ldr x1, [x23, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_ALIAS
    b.eq .wm_sym_alias
    cmp x1, kyogre.SYM_LABEL
    b.ne .wm_sym_nx
    mov x24, x23
    b .wm_sym_emit
.wm_sym_alias:
    mov x0, x21
    bl resolve_alias_sym
    cmp x0, 0
    b.lt .wm_sym_nx
    bl sym_ptr
    mov x24, x0
    ldr x1, [x24, kyogre.SM_KIND]
    cmp x1, kyogre.SYM_LABEL
    b.ne .wm_sym_nx
.wm_sym_emit:
    ldr x1, [x24, kyogre.SM_ADDR_DEF]
    cbz x1, .wm_sym_nx
    adr x0, .wm_s_0x
    bl sys.out_cstr
    ldr x0, [x24, kyogre.SM_ADDR]
    mov x1, 16
    bl sys.out_hex_pad
    adr x0, .wm_s_sp2
    bl sys.out_cstr
    ldr x0, [x23, kyogre.SM_MOD]
    bl mod_ptr
    ldr x0, [x0, kyogre.MOD_NAME]
    bl sys.out_cstr
    mov w0, '.'
    bl sys.out_push_byte
    ldr x0, [x23, kyogre.SM_NAME]
    bl sys.out_cstr
    mov w0, '\n'
    bl sys.out_push_byte
.wm_sym_nx:
    add x21, x21, 1
    b .wm_sym_lp

.wm_write:
    mov x0, x19
    ldp x1, x2, [x28, kyogre.ST_OUT_BUF]
    bl sys.write_file
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.wm_s_hdr:  byte "# Kyogre Binary Map\narch:       ", 0
.wm_s_a64:  byte "aarch64\n", 0
.wm_s_x86:  byte "x86\n", 0
.wm_s_abi:  byte "abi:        ", 0
.wm_s_org:  byte "org:        0x", 0
.wm_s_req:  byte "\nrequires:   ", 0
.wm_s_tot:  byte "\ntotal:      ", 0
.wm_s_acc:  byte " bytes (accounted: ", 0
.wm_s_bk1:  byte " bytes)\nbreakdown:  code=", 0
.wm_s_bk2:  byte "  data=", 0
.wm_s_bk3:  byte "  fill=", 0
.wm_s_bk4:  byte "  align-pad=", 0
.wm_s_bk5:  byte "  padto-pad=", 0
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
// ---- Expanded Assembly Listing (`--list <file>`) ----
// out_origin(x0=mod_idx, x1=reg_idx) — emits "<mod>" or "<mod>.<reg>"
out_origin:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl mod_ptr
    ldr x0, [x0, kyogre.MOD_NAME]
    bl sys.out_cstr
    cmp x20, 0
    b.lt .oo_ret
    mov w0, '.'
    bl sys.out_push_byte
    mov x0, x20
    bl reg_ptr
    ldr x0, [x0, kyogre.RG_NAME]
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
    ldr x3, [x28, kyogre.ST_MOD_LEN]
    cmp x19, x3
    b.ge .osl_ret
    bl mod_ptr
    ldr x22, [x0, kyogre.MOD_SRC]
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
    ldr x2, [x28, kyogre.ST_OUT_LEN]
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
    ldr x4, [x19, kyogre.SN_SUGAR]
    cbz x4, .weo_ret
    ldr x5, [x19, kyogre.SN_KIND]
    cbz x5, .weo_lbl            // STMT_LABEL (0)
    cmp x5, kyogre.STMT_INSN
    b.ne .weo_ret
    ldr x23, [x19, kyogre.SN_SIZE_B]
    cbz x23, .weo_ret
    cbz x20, .weo_ret
    ldr x24, [x19, kyogre.SN_OFFSET]
    add x8, x24, x23
    cmp x8, x21
    b.hi .weo_ret
    ldr x9, [x28, kyogre.ST_ARCH]
    cmp x9, kyogre.ARCH_AARCH64
    b.ne .weo_go
    cmp x23, 4
    b.ne .weo_ret
.weo_go:
    mov w0, '\t'
    bl sys.out_push_byte
    ldr x25, [x28, kyogre.ST_OUT_LEN]       // col_start
    add x26, x22, x24                       // addr
    ldr x9, [x28, kyogre.ST_ARCH]
    cmp x9, kyogre.ARCH_AARCH64
    b.eq .weo_a64
    add x0, x20, x24
    mov x1, x23
    mov x2, x26
    ldr x3, [x19, kyogre.SN_BITS]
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
    ldr x0, [x19, kyogre.SN_FILE]
    adr x1, .we_mem
    cbnz x0, .weo_hf
    mov x0, x1
.weo_hf:
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x19, kyogre.SN_LINE]
    bl sys.out_dec
    mov w0, '\n'
    bl sys.out_push_byte
    b .weo_ret
.weo_lbl:
    adr x0, .we_lpfx
    bl sys.out_cstr
    ldr x0, [x19, kyogre.SN_ARG1]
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
    ldp x19, x20, [x28, kyogre.ST_OUT_BUF]  // x19=out_buf, x20=bin_len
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
    str xzr, [x28, kyogre.ST_OUT_LEN]

    ldr x8, [x28, kyogre.ST_OUT_FMT]
    cmp x8, kyogre.FMT_ELF64_OBJ
    b.eq .we_obj

    // Flat binary mode: walk ST_STMTS[0..ST_STMT_LEN)
    mov x22, 0
    ldr x23, [x28, kyogre.ST_STMT_LEN]
.we_lp:
    cmp x22, x23
    b.ge .we_flush
    mov x0, x22
    bl stmt_ptr
    ldr x1, [sp, 88]
    ldr x2, [sp, 96]
    ldr x3, [x28, kyogre.ST_ORG]
    bl we_emit_one_stmt
    add x22, x22, 1
    b .we_lp

    // ELF64 object mode: walk each emitted region's RG_STMTS[0..RG_STMT_LEN)
.we_obj:
    mov x22, 0
    ldr x23, [x28, kyogre.ST_REG_LEN]
.we_rlp:
    cmp x22, x23
    b.ge .we_flush
    mov x0, x22
    bl reg_ptr
    mov x24, x0
    ldr x4, [x24, kyogre.RG_EMITTED]
    cbz x4, .we_rnx
    ldr x25, [x24, kyogre.RG_STMTS]
    ldr x26, [x24, kyogre.RG_STMT_LEN]
    mov x27, 0
.we_rslp:
    cmp x27, x26
    b.ge .we_rnx
    mov x1, kyogre.SN_SIZE
    madd x0, x27, x1, x25
    ldr x1, [x24, kyogre.RG_DATA_BUF]
    ldr x2, [x24, kyogre.RG_DATA_LEN]
    mov x3, 0
    bl we_emit_one_stmt
    add x27, x27, 1
    b .we_rslp
.we_rnx:
    add x22, x22, 1
    b .we_rlp

.we_flush:
    mov x0, 1                               // stdout
    ldp x1, x2, [x28, kyogre.ST_OUT_BUF]
    cbz x2, .we_restore
    bl sys.write_fd
.we_restore:
    // Restore original binary bytes into ST_OUT_BUF & ST_OUT_LEN for --list / --map
    ldr x1, [sp, 88]                        // bin_copy
    ldr x2, [sp, 96]                        // bin_len
    ldr x3, [x28, kyogre.ST_OUT_BUF]
    str x2, [x28, kyogre.ST_OUT_LEN]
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
    ldp x19, x20, [x28, kyogre.ST_OUT_BUF]  // x19=out_buf, x20=bin_len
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
    str xzr, [x28, kyogre.ST_OUT_LEN]

    // Header
    adr x0, .wl_hdr1
    bl sys.out_cstr
    ldr x1, [x28, kyogre.ST_ARCH]
    cmp x1, kyogre.ARCH_AARCH64
    b.eq .wl_ha64
    adr x0, .wl_x86
    b .wl_harch
.wl_ha64:
    adr x0, .wl_a64
.wl_harch:
    bl sys.out_cstr
    adr x0, .wl_hdr2
    bl sys.out_cstr
    ldr x0, [x28, kyogre.ST_ORG]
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
    ldr x20, [x28, kyogre.ST_STMT_LEN]
.wl_lp:
    cmp x19, x20
    b.ge .wl_finish
    mov x0, x19
    bl stmt_ptr
    mov x21, x0                 // Stmt* st
    ldr x22, [x21, kyogre.SN_KIND]
    cmp x22, kyogre.STMT_ANCHOR
    b.eq .wl_nx

    // Check region transition
    ldr x23, [x21, kyogre.SN_SRC_REG]
    ldr x4, [sp, 112]
    cmp x23, x4
    b.eq .wl_chk_src
    cmp x23, 0
    b.lt .wl_reg_end
    adr x0, .wl_remit
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_MOD]
    mov x1, x23
    bl out_origin
    adr x0, .wl_sp_lp
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_MOD]
    bl mod_ptr
    ldr x0, [x0, kyogre.MOD_PATH]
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
    ldr x24, [x21, kyogre.SN_FILE]
    cbz x24, .wl_stmt
    ldr x25, [x21, kyogre.SN_LINE]
    ldr x26, [x21, kyogre.SN_MOD]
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
    ldr x24, [x28, kyogre.ST_ORG]
    ldr x25, [x21, kyogre.SN_OFFSET]
    add x24, x24, x25           // addr = org + st->offset

    cmp x22, kyogre.STMT_LABEL
    b.eq .wl_label
    cmp x22, kyogre.STMT_INSN
    b.eq .wl_insn
    cmp x22, kyogre.STMT_DATA
    b.eq .wl_data
    // STMT_FILL / STMT_ALIGN / STMT_PADTO
    mov x0, x24
    mov x1, 16
    bl sys.out_hex_pad
    mov w0, ' '
    mov x1, 28
    bl sys.out_fill
    cmp x22, kyogre.STMT_FILL
    b.eq .wl_pf
    cmp x22, kyogre.STMT_ALIGN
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
    ldr x0, [x21, kyogre.SN_SIZE_B]
    bl sys.out_dec
    adr x0, .wl_s_bhex
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_ARG2]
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
    ldr x0, [x21, kyogre.SN_ARG1]
    bl sym_ptr
    mov x26, x0
    ldr x4, [x26, kyogre.SM_KIND]
    cmp x4, kyogre.SYM_PRIVATE_LABEL
    b.eq .wl_priv_lbl
    ldr x0, [x26, kyogre.SM_NAME]
    bl sys.out_cstr
    adr x0, .wl_s_lcol
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_MOD]
    ldr x1, [x21, kyogre.SN_SRC_REG]
    bl out_origin
    mov w0, '\n'
    bl sys.out_push_byte
    b .wl_nx
.wl_priv_lbl:
    adr x0, .wl_s_dotL
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_ARG1]
    bl sys.out_dec
    adr x0, .wl_s_lext
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_MOD]
    ldr x1, [x21, kyogre.SN_SRC_REG]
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
    ldr x26, [x28, kyogre.ST_OUT_LEN]   // hex_col_start
    ldr x27, [x21, kyogre.SN_SIZE_B]    // sz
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
    ldr x26, [x28, kyogre.ST_OUT_LEN]   // dis_col_start
    ldr x4, [x28, kyogre.ST_ARCH]
    ldr x6, [sp, 96]
    ldr x7, [sp, 104]
    add x8, x25, x27
    cmp x8, x7
    b.hi .wl_dis_inv
    cmp x4, kyogre.ARCH_AARCH64
    b.eq .wl_dis_a64
    add x0, x6, x25
    mov x1, x27
    mov x2, x24
    ldr x3, [x21, kyogre.SN_BITS]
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
    ldr x4, [x21, kyogre.SN_SUGAR]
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
    ldr x26, [x28, kyogre.ST_OUT_LEN]
    ldr x27, [x21, kyogre.SN_SIZE_B]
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
    ldr x4, [x21, kyogre.SN_ARG1]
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
    ldr x0, [x21, kyogre.SN_MOD]
    ldr x1, [x21, kyogre.SN_SRC_REG]
    bl out_origin
    adr x0, .wl_sp_lp
    bl sys.out_cstr
    ldr x0, [x21, kyogre.SN_FILE]
    cbnz x0, .wl_tl_f
    adr x0, .wl_s_mem
.wl_tl_f:
    bl sys.out_cstr
    mov w0, ':'
    bl sys.out_push_byte
    ldr x0, [x21, kyogre.SN_LINE]
    bl sys.out_dec
    adr x0, .wl_s_rpn
    bl sys.out_cstr

.wl_nx:
    add x19, x19, 1
    b .wl_lp

.wl_finish:
    ldr x0, [sp, 88]
    ldp x1, x2, [x28, kyogre.ST_OUT_BUF]
    bl sys.write_file
    // Restore ST_OUT_LEN = bin_len so --map sees exact binary byte count
    ldr x1, [sp, 104]
    str x1, [x28, kyogre.ST_OUT_LEN]
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret

.wl_hdr1:    byte "; Kyogre Expanded Assembly Listing (arch=", 0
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

// ============================================================================
// Machine-Checkable Contract Declaration Parser (0-byte advisory directive)
// ============================================================================

align 4
// parse_contract_reg_num(x0=name) -> x0=ok(1/0), x1=reg_num, x2=is_vec(1/0)
parse_contract_reg_num:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x3, [x28, kyogre.ST_ARCH]
    cmp x3, kyogre.ARCH_AARCH64
    b.ne .pcr_x86
    bl a64_enc.parse_reg
    cmp x0, a64_enc.RCLS_X
    b.eq .pcr_a_gp
    cmp x0, a64_enc.RCLS_W
    b.eq .pcr_a_gp
    cmp x0, a64_enc.RCLS_B
    b.lt .pcr_fail
    cmp x0, a64_enc.RCLS_V
    b.gt .pcr_fail
    cmp x1, 32
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 1
    b .pcr_ret
.pcr_a_gp:
    cmp x1, 31
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 0
    b .pcr_ret
.pcr_x86:
    bl x86_enc.parse_reg
    cmp x0, x86_enc.XR_GP8
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP16
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP32
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_GP64
    b.eq .pcr_x_gp
    cmp x0, x86_enc.XR_XMM
    b.eq .pcr_x_vec
    cmp x0, x86_enc.XR_YMM
    b.ne .pcr_fail
.pcr_x_vec:
    cmp x1, 16
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 1
    b .pcr_ret
.pcr_x_gp:
    cmp x1, 16
    b.ge .pcr_fail
    mov x0, 1
    mov x2, 0
    b .pcr_ret
.pcr_fail:
    mov x0, 0
    mov x1, 0
    mov x2, 0
.pcr_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
// parse_contract_reg_list(x0=allow_flags, x1=toks, x2=ntoks, x3=pos_ptr, x4=file, x5=line, x6=gp_ptr, x7=vec_ptr) -> x0=flags_seen(0/1)
parse_contract_reg_list:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // x6=gp_ptr at [sp,88]
    str x7, [sp, 96]            // x7=vec_ptr at [sp,96]

    mov x19, x0                 // allow_flags
    mov x20, x1                 // toks
    mov x21, x2                 // ntoks
    mov x22, x3                 // pos_ptr
    mov x23, x4                 // file
    mov x24, x5                 // line
    mov x27, 0                  // flags_seen = 0

    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_err
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pcrl_err
    ldr x26, [x0, kyogre.TK_TEXT]
    mov x0, x26
    adr x1, pc_none
    bl sys.strcaseeq
    cbz x0, .pcrl_loop
    add x25, x25, 1
    str x25, [x22]
    b .pcrl_ret

.pcrl_loop:
    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_err
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pcrl_err
    ldr x26, [x0, kyogre.TK_TEXT]
    add x25, x25, 1
    str x25, [x22]

    cbz x19, .pcrl_reg
    mov x0, x26
    adr x1, pc_flags
    bl sys.strcaseeq
    cbz x0, .pcrl_reg
    mov x27, 1
    b .pcrl_comma

.pcrl_reg:
    // Check abi.<role> when active ABI is set
    mov x0, x26
    adr x1, pc_abi_ns
    bl sys.streq
    cbz x0, .pcrl_phys
    ldr x25, [x22]
    add x4, x25, 1
    cmp x4, x21
    b.ge .pcrl_phys
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_DOT
    b.ne .pcrl_phys
    mov x0, x20
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_IDENT
    b.ne .pcrl_err
    ldr x0, [x0, kyogre.TK_TEXT]
    add x25, x25, 2
    str x25, [x22]
    bl abi_resolve_role
    cbz x0, .pcrl_err
    cmp x0, 4                   // abi.lr no-op on x86-64
    b.eq .pcrl_comma
    cmp x0, 3                   // mask (x1=gp_mask, x2=vec_mask, x3=flags_bit)
    b.eq .pcrl_abi_mask
    // Single GP (x0==1) or Vec (x0==2) register in x1
    mov x11, 1
    lsl x11, x11, x1
    cmp x0, 2
    b.eq .pcrl_abi_vec
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x11
    str x8, [x6]
    b .pcrl_comma
.pcrl_abi_vec:
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x11
    str x8, [x7]
    b .pcrl_comma
.pcrl_abi_mask:
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x1
    str x8, [x6]
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x2
    str x8, [x7]
    cbz x3, .pcrl_comma
    cbz x19, .pcrl_comma        // flags bit only set when allow_flags=1 (clobbers)
    mov x27, 1
    b .pcrl_comma

.pcrl_phys:
    mov x0, x26
    bl parse_contract_reg_num
    cbz x0, .pcrl_err
    mov x9, x1                  // r0
    mov x10, x2                 // v0
    stp x9, x10, [sp, -16]!

    // Check optional range: TOK_DOT + TOK_DOT_IDENT
    ldr x25, [x22]
    add x4, x25, 1
    cmp x4, x21
    b.ge .pcrl_single
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_DOT
    b.ne .pcrl_single
    mov x0, x20
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, kyogre.TK_KIND]
    cmp x5, kyogre.TOK_DOT_IDENT
    b.ne .pcrl_single
    ldr x0, [x0, kyogre.TK_TEXT]
    add x0, x0, 1               // skip leading '.'
    bl parse_contract_reg_num
    cbz x0, .pcrl_err_pop
    ldp x9, x10, [sp], 16
    cmp x2, x10
    b.ne .pcrl_err
    cmp x1, x9
    b.lt .pcrl_err
    add x25, x25, 2
    str x25, [x22]
    // Set bits r0..r1
    ldr x6, [sp, 88]
    ldr x7, [sp, 96]
    cbnz x10, .pcrl_r_vec
    ldr x8, [x6]
    b .pcrl_r_lp
.pcrl_r_vec:
    ldr x8, [x7]
.pcrl_r_lp:
    cmp x9, x1
    b.gt .pcrl_r_st
    mov x11, 1
    lsl x11, x11, x9
    orr x8, x8, x11
    add x9, x9, 1
    b .pcrl_r_lp
.pcrl_r_st:
    cbnz x10, .pcrl_r_stv
    str x8, [x6]
    b .pcrl_comma
.pcrl_r_stv:
    str x8, [x7]
    b .pcrl_comma

.pcrl_single:
    ldp x9, x10, [sp], 16
    mov x11, 1
    lsl x11, x11, x9
    cbnz x10, .pcrl_s_vec
    ldr x6, [sp, 88]
    ldr x8, [x6]
    orr x8, x8, x11
    str x8, [x6]
    b .pcrl_comma
.pcrl_s_vec:
    ldr x7, [sp, 96]
    ldr x8, [x7]
    orr x8, x8, x11
    str x8, [x7]

.pcrl_comma:
    ldr x25, [x22]
    cmp x25, x21
    b.ge .pcrl_ret
    mov x0, x20
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_COMMA
    b.ne .pcrl_ret
    add x25, x25, 1
    str x25, [x22]
    b .pcrl_loop

.pcrl_err_pop:
    add sp, sp, 16
.pcrl_err:
    mov x0, x23
    mov x1, x24
    adr x2, m_pc_reg
    bl sys.diag_err
.pcrl_ret:
    mov x0, x27
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

align 4
// parse_contract_decl(x0=mod_idx, x1=cur_scope, x2=toks, x3=ntoks, x4=pos_ptr, x5=file, x6=line)
parse_contract_decl:
    stp x29, x30, [sp, -112]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    stp x27, x6, [sp, 80]       // x6=kw_line at [sp,88]

    mov x19, x0                 // mod_idx
    mov x20, x1                 // cur_scope
    mov x21, x2                 // toks
    mov x22, x3                 // ntoks
    mov x23, x4                 // pos_ptr
    mov x24, x5                 // file

    // Expect routine label name
    ldr x25, [x23]
    cmp x25, x22
    b.ge .pcd_bad_name
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, kyogre.TK_KIND]
    cmp x4, kyogre.TOK_IDENT
    b.ne .pcd_bad_name
    ldr x26, [x0, kyogre.TK_TEXT]
    ldr x4, [x0, kyogre.TK_LINE]
    str x4, [sp, 96]            // contract decl line
    add x25, x25, 1
    str x25, [x23]
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expect_eol

    // Allocate ContractDecl slot in ST_CONTRACTS
    ldr x1, [x28, kyogre.ST_CONTRACTS]
    cbnz x1, .pcd_have_arr
    movz x0, (2048 * kyogre.CT_SIZE) & 0xffff
    movk x0, ((2048 * kyogre.CT_SIZE) >> 16) & 0xffff, lsl 16
    bl sys.alloc
    mov x1, x0
    str x1, [x28, kyogre.ST_CONTRACTS]
.pcd_have_arr:
    ldr x2, [x28, kyogre.ST_CONTRACT_LEN]
    cmp x2, 2048
    b.ge .pcd_skip_rest
    mov x3, kyogre.CT_SIZE
    madd x27, x2, x3, x1        // x27 = ContractDecl*
    str x19, [x27, kyogre.CT_MOD]
    str x26, [x27, kyogre.CT_NAME]
    str x24, [x27, kyogre.CT_FILE]
    ldr x4, [sp, 96]
    str x4, [x27, kyogre.CT_LINE]

.pcd_lp:
    ldr x25, [x23]
    cmp x25, x22
    b.ge .pcd_eof
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0
    ldr x4, [x26, kyogre.TK_KIND]
    cbz x4, .pcd_eof
    cmp x4, kyogre.TOK_NEWLINE
    b.ne .pcd_tok
    add x25, x25, 1
    str x25, [x23]
    b .pcd_lp
.pcd_tok:
    cmp x4, kyogre.TOK_IDENT
    b.ne .pcd_bad_clause
    ldr x9, [x26, kyogre.TK_TEXT]
    // Check 'end'
    mov x0, x9
    adr x1, .pc_end
    bl sys.streq
    cbnz x0, .pcd_close

    // Advance past clause keyword
    add x25, x25, 1
    str x25, [x23]

    mov x0, x9
    adr x1, .pc_inputs
    bl sys.strcaseeq
    cbnz x0, .pcd_inputs

    mov x0, x9
    adr x1, .pc_outputs
    bl sys.strcaseeq
    cbnz x0, .pcd_outputs

    mov x0, x9
    adr x1, .pc_clobbers
    bl sys.strcaseeq
    cbnz x0, .pcd_clobbers

    mov x0, x9
    adr x1, .pc_stack_max
    bl sys.strcaseeq
    cbnz x0, .pcd_smax

    mov x0, x9
    adr x1, .pc_stack_net
    bl sys.strcaseeq
    cbnz x0, .pcd_snet

    mov x0, x9
    adr x1, .pc_noreturn
    bl sys.strcaseeq
    cbnz x0, .pcd_noret

.pcd_bad_clause:
    mov x0, x24
    ldr x1, [x26, kyogre.TK_LINE]
    adr x2, .m_pc_clause
    bl sys.diag_err
.pcd_skip_ln:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl skip_eol
    b .pcd_lp

.pcd_inputs:
    mov x0, 0
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    add x6, x27, kyogre.CT_IN_MASK
    add x7, x27, kyogre.CT_IN_VEC
    bl parse_contract_reg_list
    b .pcd_eol

.pcd_outputs:
    mov x0, 0
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    add x6, x27, kyogre.CT_OUT_MASK
    add x7, x27, kyogre.CT_OUT_VEC
    bl parse_contract_reg_list
    b .pcd_eol

.pcd_clobbers:
    mov x0, 1
    mov x1, x21
    mov x2, x22
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, kyogre.TK_LINE]
    add x6, x27, kyogre.CT_CLOB_MASK
    add x7, x27, kyogre.CT_CLOB_VEC
    bl parse_contract_reg_list
    cbz x0, .pcd_eol
    ldr x4, [x27, kyogre.CT_FLAGS]
    orr x4, x4, kyogre.CT_FLG_CLOB_FLAGS
    str x4, [x27, kyogre.CT_FLAGS]
    b .pcd_eol

.pcd_smax:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expr.parse
    cbz x0, .pcd_eol
    mov x1, x19
    mov x2, x20
    bl eval_layout_int
    cbz x2, .pcd_eol
    str x0, [x27, kyogre.CT_STACK_MAX]
    ldr x4, [x27, kyogre.CT_FLAGS]
    orr x4, x4, kyogre.CT_FLG_HAS_SMAX
    str x4, [x27, kyogre.CT_FLAGS]
    b .pcd_eol

.pcd_snet:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expr.parse
    cbz x0, .pcd_eol
    mov x1, x19
    mov x2, x20
    bl eval_layout_int
    cbz x2, .pcd_eol
    str x0, [x27, kyogre.CT_STACK_NET]
    ldr x4, [x27, kyogre.CT_FLAGS]
    orr x4, x4, kyogre.CT_FLG_HAS_SNET
    str x4, [x27, kyogre.CT_FLAGS]
    b .pcd_eol

.pcd_noret:
    ldr x4, [x27, kyogre.CT_FLAGS]
    orr x4, x4, kyogre.CT_FLG_NORETURN
    str x4, [x27, kyogre.CT_FLAGS]

.pcd_eol:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expect_eol
    b .pcd_lp

.pcd_close:
    add x25, x25, 1
    str x25, [x23]
    mov x0, x21
    mov x1, x22
    mov x2, x23
    mov x3, x24
    bl expect_eol
    ldr x2, [x28, kyogre.ST_CONTRACT_LEN]
    add x2, x2, 1
    str x2, [x28, kyogre.ST_CONTRACT_LEN]
    b .pcd_ret

.pcd_skip_rest:
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl skip_eol
    b .pcd_ret

.pcd_bad_name:
    mov x0, x24
    ldr x1, [sp, 88]
    adr x2, .m_pc_name
    bl sys.diag_err
    mov x0, x21
    mov x1, x22
    mov x2, x23
    bl skip_eol
    b .pcd_ret

.pcd_eof:
    mov x0, x24
    ldr x1, [sp, 88]
    adr x2, .m_pc_eof
    bl sys.diag_err

.pcd_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 112
    ret

.pc_end:       byte "end", 0
.pc_inputs:    byte "inputs", 0
.pc_outputs:   byte "outputs", 0
.pc_clobbers:  byte "clobbers", 0
.pc_stack_max: byte "stack_max", 0
.pc_stack_net: byte "stack_net", 0
.pc_noreturn:  byte "noreturn", 0
.m_pc_name:    byte "expected routine label name after 'contract'", 0
.m_pc_clause:  byte "unknown clause in 'contract' block", 0
.m_pc_eof:     byte "unterminated 'contract' block before EOF", 0
pc_none:       byte "none", 0
pc_flags:      byte "flags", 0
pc_abi_ns:     byte "abi", 0
m_pc_reg:      byte "invalid register or register range in contract clause", 0

align 4
// abi_lookup_const(x0=member_name) -> x0=val, x1=found(1/0)
// Purely assembly-time ABI profile constants (0 bytes emitted).
abi_lookup_const:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // member_name
    ldr x20, [x28, kyogre.ST_ABI]
    cbz x20, .alc_no

    mov x0, x19
    adr x1, .ac_shadow
    bl sys.strcaseeq
    cbnz x0, .alc_shadow

    mov x0, x19
    adr x1, .ac_salign
    bl sys.strcaseeq
    cbnz x0, .alc_16

    mov x0, x19
    adr x1, .ac_ptrsz
    bl sys.strcaseeq
    cbnz x0, .alc_8

    mov x0, x19
    adr x1, .ac_longsz
    bl sys.strcaseeq
    cbnz x0, .alc_longsz

    mov x0, x19
    adr x1, .ac_intargs
    bl sys.strcaseeq
    cbnz x0, .alc_intargs

    mov x0, x19
    adr x1, .ac_fpargs
    bl sys.strcaseeq
    cbnz x0, .alc_fpargs

    mov x0, x19
    adr x1, .ac_redzone
    bl sys.strcaseeq
    cbnz x0, .alc_redzone

    mov x0, x19
    adr x1, .ac_iswin
    bl sys.strcaseeq
    cbnz x0, .alc_iswin

    mov x0, x19
    adr x1, .ac_islp64
    bl sys.strcaseeq
    cbnz x0, .alc_islp64

.alc_no:
    mov x0, 0
    mov x1, 0
    b .alc_ret

.alc_shadow:
    mov x0, 0
    cmp x20, kyogre.ABI_WIN64_X64
    mov x2, 32
    csel x0, x2, x0, eq
    mov x1, 1
    b .alc_ret
.alc_16:
    mov x0, 16
    mov x1, 1
    b .alc_ret
.alc_8:
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_longsz:
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .alc_4
    cmp x20, kyogre.ABI_WIN64_A64
    b.eq .alc_4
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_4:
    mov x0, 4
    mov x1, 1
    b .alc_ret
.alc_intargs:
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .alc_4
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .alc_6
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .alc_6
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_6:
    mov x0, 6
    mov x1, 1
    b .alc_ret
.alc_fpargs:
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .alc_4
    mov x0, 8
    mov x1, 1
    b .alc_ret
.alc_redzone:
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .alc_128
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .alc_128
    cmp x20, kyogre.ABI_DARWIN_A64
    b.eq .alc_128
    mov x0, 0
    mov x1, 1
    b .alc_ret
.alc_128:
    mov x0, 128
    mov x1, 1
    b .alc_ret
.alc_iswin:
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .alc_1
    cmp x20, kyogre.ABI_WIN64_A64
    b.eq .alc_1
    mov x0, 0
    mov x1, 1
    b .alc_ret
.alc_islp64:
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .alc_0
    cmp x20, kyogre.ABI_WIN64_A64
    b.eq .alc_0
.alc_1:
    mov x0, 1
    mov x1, 1
    b .alc_ret
.alc_0:
    mov x0, 0
    mov x1, 1
.alc_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret
.ac_shadow:  byte "SHADOW_SIZE", 0
.ac_salign:  byte "STACK_ALIGN", 0
.ac_ptrsz:   byte "PTR_SIZE", 0
.ac_longsz:  byte "LONG_SIZE", 0
.ac_intargs: byte "INT_ARGS", 0
.ac_fpargs:  byte "FP_ARGS", 0
.ac_redzone: byte "RED_ZONE", 0
.ac_iswin:   byte "IS_WINDOWS", 0
.ac_islp64:  byte "IS_LP64", 0

align 4
// abi_resolve_role(x0=role_name) -> x0=kind(0=err, 1=gp_reg, 2=vec_reg, 3=mask, 4=lr_noop), x1=val1, x2=val2, x3=flags_bit
abi_resolve_role:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0                 // role_name
    ldr x20, [x28, kyogre.ST_ABI]
    cbz x20, .arr_err

    // Special named masks / lr
    mov x0, x19
    adr x1, .ar_vol
    bl sys.strcaseeq
    cbnz x0, .arr_vol

    mov x0, x19
    adr x1, .ar_vol_gp
    bl sys.strcaseeq
    cbnz x0, .arr_vol_gp

    mov x0, x19
    adr x1, .ar_cs_gp
    bl sys.strcaseeq
    cbnz x0, .arr_cs_gp

    mov x0, x19
    adr x1, .ar_cs_vec
    bl sys.strcaseeq
    cbnz x0, .arr_cs_vec

    mov x0, x19
    adr x1, .ar_lr
    bl sys.strcaseeq
    cbnz x0, .arr_lr

    // arg0..arg7
    ldrb w2, [x19, 0]
    orr w2, w2, 32
    cmp w2, 'a'
    b.ne .arr_chk_ret
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'r'
    b.ne .arr_err
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'g'
    b.ne .arr_err
    ldrb w3, [x19, 3]
    sub w3, w3, '0'
    cmp w3, 7
    b.hi .arr_err
    ldrb w4, [x19, 4]
    cbnz w4, .arr_err
    // x3 = idx (0..7)
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_arg_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_arg_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_arg_sysv
    // AArch64: x0..x7
    mov x0, 1
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_arg_w64:
    cmp x3, 4
    b.hs .arr_err
    adr x4, .tbl_arg_w64
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_arg_sysv:
    cmp x3, 6
    b.hs .arr_err
    adr x4, .tbl_arg_sysv
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_ret:
    // ret0, ret1
    cmp w2, 'r'
    b.ne .arr_chk_f
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'e'
    b.ne .arr_err
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 3]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 4]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_ret_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_ret_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_ret_sysv
    // AArch64: x0, x1
    mov x0, 1
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_ret_w64:
    cbnz x3, .arr_err           // Win64 has only rax for scalar return
    mov x0, 1
    mov x1, 0                   // rax
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_ret_sysv:
    mov x0, 1
    mov x1, 0                   // rax
    mov x4, 2                   // rdx
    cmp x3, 0
    csel x1, x1, x4, eq
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_f:
    // farg0..farg7, fret0..fret1, fs0..fs9
    cmp w2, 'f'
    b.ne .arr_chk_s
    ldrb w2, [x19, 1]
    orr w2, w2, 32
    cmp w2, 'a'
    b.eq .arr_farg
    cmp w2, 'r'
    b.eq .arr_fret
    cmp w2, 's'
    b.eq .arr_fs
    b .arr_err

.arr_farg:
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'r'
    b.ne .arr_err
    ldrb w2, [x19, 3]
    orr w2, w2, 32
    cmp w2, 'g'
    b.ne .arr_err
    ldrb w3, [x19, 4]
    sub w3, w3, '0'
    cmp w3, 7
    b.hi .arr_err
    ldrb w4, [x19, 5]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_WIN64_X64
    b.ne .arr_farg_ok
    cmp x3, 4
    b.hs .arr_err
.arr_farg_ok:
    mov x0, 2                   // vec_reg
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_fret:
    ldrb w2, [x19, 2]
    orr w2, w2, 32
    cmp w2, 'e'
    b.ne .arr_err
    ldrb w2, [x19, 3]
    orr w2, w2, 32
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 4]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 5]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_WIN64_X64
    b.ne .arr_fret_ok
    cbnz x3, .arr_err
.arr_fret_ok:
    mov x0, 2
    mov x1, x3
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_fs:
    ldrb w3, [x19, 2]
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .arr_err
    ldrb w4, [x19, 3]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_fs_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_err               // SysV x64 has no callee-saved XMM regs
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_err
    // AArch64: d8..d15 (0..7 -> 8..15)
    cmp x3, 8
    b.hs .arr_err
    add x1, x3, 8
    mov x0, 2
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_fs_w64:
    // Win64 x64: xmm6..xmm15 (0..9 -> 6..15)
    add x1, x3, 6
    mov x0, 2
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_s:
    // s0..s9 (callee-saved GP)
    cmp w2, 's'
    b.ne .arr_chk_t
    ldrb w3, [x19, 1]
    sub w3, w3, '0'
    cmp w3, 9
    b.hi .arr_err
    ldrb w4, [x19, 2]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_s_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_s_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_s_sysv
    // AArch64: x19..x28
    add x1, x3, 19
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_s_w64:
    cmp x3, 8
    b.hs .arr_err
    adr x4, .tbl_s_w64
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_s_sysv:
    cmp x3, 6
    b.hs .arr_err
    adr x4, .tbl_s_sysv
    ldrb w1, [x4, x3]
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_chk_t:
    // t0, t1 (dedicated scratch GP outside arg/ret regs)
    cmp w2, 't'
    b.ne .arr_err
    ldrb w3, [x19, 1]
    sub w3, w3, '0'
    cmp w3, 1
    b.hi .arr_err
    ldrb w4, [x19, 2]
    cbnz w4, .arr_err
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_t_x64
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_t_x64
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_t_x64
    // AArch64: x9, x10
    add x1, x3, 9
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_t_x64:
    // x86-64: r10(10), r11(11)
    add x1, x3, 10
    mov x0, 1
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_lr:
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_lr_noop
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_lr_noop
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_lr_noop
    mov x0, 1
    mov x1, 30                  // x30
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_lr_noop:
    mov x0, 4
    mov x1, 0
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_vol:
    mov x0, 3
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_vol_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_vol_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_vol_sysv
    // AArch64: GP x0..x17 (0x3FFFF), Vec v0..v7,v16..v31 (0xFFFF00FF), flags=1
    movz x1, 0xFFFF
    movk x1, 0x0003, lsl 16
    movz x2, 0x00FF
    movk x2, 0xFFFF, lsl 16
    mov x3, 1
    b .arr_ret
.arr_vol_w64:
    // Win64 x64: GP rax,rcx,rdx,r8..r11 (0x0F07), Vec xmm0..xmm5 (0x003F), flags=1
    mov x1, 0x0F07
    mov x2, 0x003F
    mov x3, 1
    b .arr_ret
.arr_vol_sysv:
    // SysV/Darwin x64: GP rax,rcx,rdx,rsi,rdi,r8..r11 (0x0FC7), Vec xmm0..xmm15 (0xFFFF), flags=1
    mov x1, 0x0FC7
    mov x2, 0xFFFF
    mov x3, 1
    b .arr_ret

.arr_vol_gp:
    mov x0, 3
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_vgp_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_vgp_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_vgp_sysv
    movz x1, 0xFFFF
    movk x1, 0x0003, lsl 16
    mov x2, 0
    mov x3, 1
    b .arr_ret
.arr_vgp_w64:
    mov x1, 0x0F07
    mov x2, 0
    mov x3, 1
    b .arr_ret
.arr_vgp_sysv:
    mov x1, 0x0FC7
    mov x2, 0
    mov x3, 1
    b .arr_ret

.arr_cs_gp:
    mov x0, 3
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_csgp_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_csgp_sysv
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_csgp_sysv
    // AArch64: x19..x28 = 0x1FF80000
    movz x1, 0x1FF8, lsl 16
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_csgp_w64:
    // Win64 x64: rbx(3),rbp(5),rsi(6),rdi(7),r12..r15(12..15) = 0xF0E8
    mov x1, 0xF0E8
    mov x2, 0
    mov x3, 0
    b .arr_ret
.arr_csgp_sysv:
    // SysV/Darwin x64: rbx(3),rbp(5),r12..r15(12..15) = 0xF028
    mov x1, 0xF028
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_cs_vec:
    mov x0, 3
    cmp x20, kyogre.ABI_WIN64_X64
    b.eq .arr_csvec_w64
    cmp x20, kyogre.ABI_SYSV_X64
    b.eq .arr_csvec_none
    cmp x20, kyogre.ABI_DARWIN_X64
    b.eq .arr_csvec_none
    // AArch64: v8..v15 (0xFF00)
    mov x1, 0
    mov x2, 0xFF00
    mov x3, 0
    b .arr_ret
.arr_csvec_w64:
    // Win64 x64: xmm6..xmm15 (0xFFC0)
    mov x1, 0
    mov x2, 0xFFC0
    mov x3, 0
    b .arr_ret
.arr_csvec_none:
    mov x1, 0
    mov x2, 0
    mov x3, 0
    b .arr_ret

.arr_err:
    mov x0, 0
    mov x1, 0
    mov x2, 0
    mov x3, 0
.arr_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

.ar_vol:      byte "volatile", 0
.ar_vol_gp:   byte "volatile_gp", 0
.ar_cs_gp:    byte "callee_saved_gp", 0
.ar_cs_vec:   byte "callee_saved_vec", 0
.ar_lr:       byte "lr", 0
.tbl_arg_sysv: byte 7, 6, 2, 1, 8, 9
.tbl_arg_w64:  byte 1, 2, 8, 9
.tbl_s_sysv:   byte 3, 5, 12, 13, 14, 15
.tbl_s_w64:    byte 3, 5, 7, 6, 12, 13, 14, 15

align 4
// parse_dll_import(x0=mod, x1=scope, x2=bits, x3=toks, x4=ntoks, x5=pos_ptr, x6=file, x7=kw_line)
// Declares 0-byte PE32+ import regions: <pfx>_iat, <pfx>_idt, <pfx>_rdata + iat_<fn> labels.
parse_dll_import:
    stp x29, x30, [sp, -144]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    stp x25, x26, [sp, 64]
    str x27, [sp, 80]
    stp x0, x1, [sp, 96]        // [sp,96]=mod, [sp,104]=scope
    stp x2, x7, [sp, 112]       // [sp,112]=bits, [sp,120]=kw_line
    mov x19, x3                 // toks
    mov x20, x4                 // ntoks
    mov x21, x5                 // pos_ptr
    mov x22, x6                 // file

    // Expect: <prefix>, "<DLL>"
    ldr x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_IDENT
    b.ne .pdi_err_hdr
    ldr x23, [x0, kyogre.TK_TEXT] // prefix
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_COMMA
    b.ne .pdi_err_hdr
    add x8, x8, 1
    str x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_hdr
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, kyogre.TK_KIND]
    cmp x9, kyogre.TOK_STRING
    b.ne .pdi_err_hdr
    ldr x24, [x0, kyogre.TK_TEXT] // dll_name
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol

    // Allocate fn_names[256] array
    mov x0, 256 * 8
    bl sys.alloc
    mov x25, x0                 // fn_names[]
    mov x26, 0                  // n_fns = 0

.pdi_lp:
    ldr x8, [x21]
    cmp x8, x20
    b.ge .pdi_err_eof
    mov x0, x19
    mov x1, x8
    bl lexer.tok_ptr
    mov x27, x0
    ldr x9, [x27, kyogre.TK_KIND]
    cbz x9, .pdi_err_eof
    cmp x9, kyogre.TOK_NEWLINE
    b.ne .pdi_item
    add x8, x8, 1
    str x8, [x21]
    b .pdi_lp
.pdi_item:
    cmp x9, kyogre.TOK_IDENT
    b.ne .pdi_err_item
    ldr x10, [x27, kyogre.TK_TEXT]
    mov x0, x10
    adr x1, .pdi_s_end
    str x10, [sp, -16]!
    bl sys.streq
    ldr x10, [sp], 16
    cbnz x0, .pdi_close
    cmp x26, 256
    b.ge .pdi_err_item
    str x10, [x25, x26, lsl 3]
    add x26, x26, 1
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol
    b .pdi_lp

.pdi_close:
    ldr x8, [x21]
    add x8, x8, 1
    str x8, [x21]
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    bl expect_eol

    // Synthesize exact PE32+ regions (<pfx>_iat, <pfx>_idt, <pfx>_rdata) into a 32 KiB arena buffer
    mov x0, 32768
    bl sys.alloc
    str x0, [sp, 128]           // buf_start
    mov x19, x0                 // cursor

    // region <pfx>_iat, align=8\n<pfx>_iat_start:\n
    mov x0, x19
    adr x1, .pdi_reg_iat
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_iat_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_iat_st
    bl frames.buf_cstr
    mov x19, x0

    // iat_<fn>: qword __hn_<pfx>_<fn>\n
    mov x27, 0
.pdi_iat_lp:
    cmp x27, x26
    b.ge .pdi_iat_end
    mov x0, x19
    adr x1, .pdi_iat_pfx
    bl frames.buf_cstr
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_iat_mid
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    mov w2, '\n'
    strb w2, [x0], 1
    mov x19, x0
    add x27, x27, 1
    b .pdi_iat_lp
.pdi_iat_end:
    mov x0, x19
    adr x1, .pdi_q0_end
    bl frames.buf_cstr

    // region <pfx>_idt, align=4\n dword __ilt_<pfx>, 0, 0, __dll_<pfx>, <pfx>_iat_start\nend\n
    adr x1, .pdi_reg_idt
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_mid
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_cm_sp
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_idt_end
    bl frames.buf_cstr

    // region <pfx>_rdata, align=8\n__ilt_<pfx>:\n
    adr x1, .pdi_reg_rd
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_rd_hdr
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_col_nl
    bl frames.buf_cstr
    mov x19, x0

    // ILT qwords
    mov x27, 0
.pdi_ilt_lp:
    cmp x27, x26
    b.ge .pdi_ilt_end
    mov x0, x19
    adr x1, .pdi_qw_hn
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    mov w2, '\n'
    strb w2, [x0], 1
    mov x19, x0
    add x27, x27, 1
    b .pdi_ilt_lp
.pdi_ilt_end:
    mov x0, x19
    adr x1, .pdi_q0_dll
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    adr x1, .pdi_cstr_q
    bl frames.buf_cstr
    mov x1, x24
    bl frames.buf_cstr
    adr x1, .pdi_q_nl
    bl frames.buf_cstr
    mov x19, x0

    // Hint/Name entries: align 2\n__hn_<pfx>_<fn>: word 0\n cstr "<fn>"\n
    mov x27, 0
.pdi_hn_lp:
    cmp x27, x26
    b.ge .pdi_hn_end
    mov x0, x19
    adr x1, .pdi_hn_pfx
    bl frames.buf_cstr
    mov x1, x23
    bl frames.buf_cstr
    mov w2, '_'
    strb w2, [x0], 1
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_hn_mid
    bl frames.buf_cstr
    ldr x1, [x25, x27, lsl 3]
    bl frames.buf_cstr
    adr x1, .pdi_q_nl
    bl frames.buf_cstr
    mov x19, x0
    add x27, x27, 1
    b .pdi_hn_lp
.pdi_hn_end:
    mov x0, x19
    adr x1, .pdi_end_nl
    bl frames.buf_cstr
    strb wzr, [x0]
    ldr x1, [sp, 128]           // buf_start
    sub x2, x0, x1              // buf_len
    mov x0, x22                 // file
    bl lexer.lex_source
    // Parse generated tokens into current module with is_import=1 (0 bytes emitted until explicit `emit`)
    mov x2, x0                  // toks
    mov x3, x1                  // ntoks
    ldr x0, [sp, 96]            // mod
    ldr x1, [sp, 112]           // bits
    mov x4, 0                   // is_root = 0
    mov x5, 1                   // is_import = 1
    bl parse_file_tokens
    b .pdi_ret

.pdi_err_hdr:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_pdi_hdr
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .pdi_ret
.pdi_err_item:
    mov x0, x22
    ldr x1, [x27, kyogre.TK_LINE]
    adr x2, .m_pdi_item
    bl sys.diag_err
    mov x0, x19
    mov x1, x20
    mov x2, x21
    bl skip_eol
    b .pdi_lp
.pdi_err_eof:
    mov x0, x22
    ldr x1, [sp, 120]
    adr x2, .m_pdi_eof
    bl sys.diag_err
.pdi_ret:
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 144
    ret
.pdi_s_end:   byte "end", 0
.pdi_reg_iat: byte "region ", 0
.pdi_iat_hdr: byte "_iat, align=8\n", 0
.pdi_iat_st:  byte "_iat_start:\n", 0
.pdi_iat_pfx: byte "iat_", 0
.pdi_iat_mid: byte ": qword __hn_", 0
.pdi_q0_end:  byte "qword 0\nend\n", 0
.pdi_reg_idt: byte "region ", 0
.pdi_idt_hdr: byte "_idt, align=4\ndword __ilt_", 0
.pdi_idt_mid: byte ", 0, 0, __dll_", 0
.pdi_cm_sp:   byte ", ", 0
.pdi_idt_end: byte "_iat_start\nend\n", 0
.pdi_reg_rd:  byte "region ", 0
.pdi_rd_hdr:  byte "_rdata, align=8\n__ilt_", 0
.pdi_col_nl:  byte ":\n", 0
.pdi_qw_hn:   byte "qword __hn_", 0
.pdi_q0_dll:  byte "qword 0\n__dll_", 0
.pdi_cstr_q:  byte ": cstr \"", 0
.pdi_q_nl:    byte "\"\n", 0
.pdi_hn_pfx:  byte "align 2\n__hn_", 0
.pdi_hn_mid:  byte ": word 0\ncstr \"", 0
.pdi_end_nl:  byte "end\n", 0
.m_pdi_hdr:   byte "malformed 'dll_import' (expected: dll_import <prefix>, \"<DLL>\")", 0
.m_pdi_item:  byte "expected function identifier inside 'dll_import' block", 0
.m_pdi_eof:   byte "unterminated 'dll_import' block before EOF", 0
