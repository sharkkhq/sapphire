// Module manager, symbol table, directive/statement parser, layout & relaxation engine

MOD_MAX     = 256
SYM_MAX     = 131072   // kept in sync with src/core.asm capacity (configuration, not behaviour)
STMT_MAX    = 262144
REG_MAX     = 512
SYM_HT_CAP  = 262144
SYM_HT_MASK = 262143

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
contract find_mod_alias
    inputs    x0, x1, x28
    outputs   x0
    clobbers  x1, x2, x3, flags
    stack_max 32
    stack_net 0
end
contract find_mod_in_scope
    inputs    x0, x1, x28
    outputs   x0
    clobbers  x1, x2, x3, flags
    stack_max 80
    stack_net 0
end
contract resolve_alias_sym
    inputs    x0, x28
    outputs   x0
    clobbers  x1..x6, x8..x15, flags
    stack_max 128
    stack_net 0
end

align 4
// ---- Array pointer helpers ----
mod_ptr:
    ldr x1, [x28, sapphire.ST_MODS]
    mov x2, sapphire.MOD_SIZE
    madd x0, x0, x2, x1
    ret

sym_ptr:
    ldr x1, [x28, sapphire.ST_SYMS]
    mov x2, sapphire.SM_SIZE
    madd x0, x0, x2, x1
    ret

stmt_ptr:
    ldr x1, [x28, sapphire.ST_STMTS]
    mov x2, sapphire.SN_SIZE
    madd x0, x0, x2, x1
    ret

reg_ptr:
    ldr x1, [x28, sapphire.ST_REGIONS]
    mov x2, sapphire.RG_SIZE
    madd x0, x0, x2, x1
    ret

cur_stmt_count:
    ldr x1, [x28, sapphire.ST_ACT_REG]
    cmp x1, 0
    b.lt .csc_main
    mov x0, x1
    ldr x2, [x28, sapphire.ST_REGIONS]
    mov x3, sapphire.RG_SIZE
    madd x0, x0, x3, x2
    ldr x0, [x0, sapphire.RG_STMT_LEN]
    ret
.csc_main:
    ldr x0, [x28, sapphire.ST_STMT_LEN]
    ret

// cur_stmt_ptr(x0=idx) -> x0=Stmt* in active region or main ST_STMTS
cur_stmt_ptr:
    ldr x1, [x28, sapphire.ST_ACT_REG]
    cmp x1, 0
    b.lt stmt_ptr
    ldr x2, [x28, sapphire.ST_REGIONS]
    mov x3, sapphire.RG_SIZE
    madd x2, x1, x3, x2
    ldr x1, [x2, sapphire.RG_STMTS]
    mov x2, sapphire.SN_SIZE
    madd x0, x0, x2, x1
    ret

mark_org_blocked:
    ldr x6, [x28, sapphire.ST_ACT_REG]
    cmp x6, 0
    b.ge .mob_skip
    mov x6, 1
    str x6, [x28, sapphire.ST_ORG_BLOCKED]
.mob_skip:
    ret

// emit_obj_reloc(x0=offset, x1=r_type, x2=sym_idx, x3=addend)
emit_obj_reloc:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .eor_ret
    ldr x5, [x28, sapphire.ST_EMIT_REG]
    cmp x5, 0
    b.lt .eor_ret
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x0, x5
    bl reg_ptr
    mov x6, x0                  // RegRec*
    ldr x7, [x6, sapphire.RG_RELOCS]
    cbnz x7, .eor_have
    str x6, [sp, -16]!
    mov x0, 16384 * sapphire.OR_SIZE
    bl sys.alloc
    mov x7, x0
    ldr x6, [sp], 16
    str x7, [x6, sapphire.RG_RELOCS]
.eor_have:
    ldr x8, [x6, sapphire.RG_RELOC_LEN]
    add x9, x8, 1
    str x9, [x6, sapphire.RG_RELOC_LEN]
    mov x9, sapphire.OR_SIZE
    madd x7, x8, x9, x7
    str x19, [x7, sapphire.OR_OFFSET]
    str x20, [x7, sapphire.OR_TYPE]
    str x21, [x7, sapphire.OR_SYM]
    str x22, [x7, sapphire.OR_ADDEND]
.eor_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// symbol_needs_reloc(x0=sym_idx, x1=is_pc_rel) -> x0=1/0
symbol_needs_reloc:
    ldr x2, [x28, sapphire.ST_OUT_FMT]
    cmp x2, sapphire.FMT_ELF64_OBJ
    b.ne .snr_no
    cmp x0, 0
    b.lt .snr_no
    ldr x2, [x28, sapphire.ST_SYM_LEN]
    cmp x0, x2
    b.ge .snr_no
    ldr x2, [x28, sapphire.ST_SYMS]
    mov x3, sapphire.SM_SIZE
    madd x2, x0, x3, x2         // Symbol*
    ldr x3, [x2, sapphire.SM_KIND]
    cmp x3, sapphire.SYM_EXTERN
    b.eq .snr_yes
    cbz x1, .snr_yes            // !is_pc_rel -> always needs reloc
    ldr x3, [x2, sapphire.SM_REG_IDX]
    ldr x4, [x28, sapphire.ST_EMIT_REG]
    cmp x3, x4
    b.ne .snr_yes
    ldr x3, [x2, sapphire.SM_OBJ_META]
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
    do native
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
.d_if_gpu:     byte "if_gpu", 0
.d_eif_gpu:    byte "elseif_gpu", 0
.d_if_const:   byte "if_const", 0
.d_eif_const:  byte "elseif_const", 0
.d_export:     byte "export", 0
.d_extern:     byte "extern", 0
.d_alias:      byte "alias", 0
.d_dll_imp:    byte "dll_import", 0
.d_pin:        byte "pin", 0
align 8
.dir_tbl:
    qword .d_bits, .d_org, .d_byte, .d_cstr, .d_word, .d_dword
    qword .d_qword, .d_f32, .d_f64, .d_fill, .d_align, .d_padto, .d_reserve, .d_include
    qword .d_import, .d_region, .d_emit
    qword .d_struct, .d_enum, .d_assert, .d_contract, .d_frame, .d_shader
    qword .d_if_arch, .d_eif_arch, .d_if_abi, .d_eif_abi, .d_if_gpu, .d_eif_gpu, .d_if_const, .d_eif_const
    qword .d_export, .d_extern, .d_alias, .d_dll_imp, .d_pin, 0

align 4
// is_reserved(x0=name) -> x0=1/0
is_reserved:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl is_directive
    cbnz x0, .ret
    mov x0, x19
    ldr x1, [x28, sapphire.ST_ARCH]
    cmp x1, sapphire.ARCH_AARCH64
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
// find_mod_alias(x0=mod_idx, x1=name) -> x0=target_mid or -1 (clobbers x0..x3)
find_mod_alias:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    cmp x0, 0
    b.lt .fma_none
    ldr x2, [x28, sapphire.ST_MOD_LEN]
    cmp x0, x2
    b.ge .fma_none
    mov x19, x1
    bl mod_ptr
    ldr x20, [x0, sapphire.MOD_ALIASES]
.fma_lp:
    cbz x20, .fma_none
    ldr x0, [x20, sapphire.MA_NAME]
    mov x1, x19
    bl sys.streq
    cbnz x0, .fma_hit
    ldr x20, [x20, sapphire.MA_NEXT]
    b .fma_lp
.fma_hit:
    ldr x0, [x20, sapphire.MA_TARGET]
    b .fma_ret
.fma_none:
    mov x0, -1
.fma_ret:
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// bind_mod_alias(x0=caller_mid, x1=name, x2=target_mid) -> x0=1(ok) or 0(conflict)
bind_mod_alias:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl find_mod_alias
    cmp x0, 0
    b.lt .bma_add
    cmp x0, x21
    cset x0, eq
    b .bma_ret
.bma_add:
    mov x0, sapphire.MA_SIZE
    bl sys.alloc
    str x20, [x0, sapphire.MA_NAME]
    str x21, [x0, sapphire.MA_TARGET]
    mov x21, x0
    mov x0, x19
    bl mod_ptr
    ldr x1, [x0, sapphire.MOD_ALIASES]
    str x1, [x21, sapphire.MA_NEXT]
    str x21, [x0, sapphire.MOD_ALIASES]
    mov x0, 1
.bma_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_mod_by_canon_name(x0=name) -> x0=idx or -1 (clobbers x0..x3)
find_mod_by_canon_name:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, 0
    ldr x21, [x28, sapphire.ST_MOD_LEN]
.fmcn_lp:
    cmp x20, x21
    b.ge .fmcn_none
    mov x0, x20
    bl mod_ptr
    ldr x1, [x0, sapphire.MOD_NAME]
    mov x0, x19
    bl sys.streq
    cbnz x0, .fmcn_hit
    add x20, x20, 1
    b .fmcn_lp
.fmcn_hit:
    mov x0, x20
    b .fmcn_ret
.fmcn_none:
    mov x0, -1
.fmcn_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// fmt_mod_disambig(x0=base_cstr, x1=num) -> x0=arena_cstr ("<base>#<num>")
fmt_mod_disambig:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // base
    mov x20, x1                 // num
    bl sys.strlen
    mov x21, x0                 // base_len
    add x0, x21, 24
    bl sys.alloc
    mov x22, x0                 // dst
    mov x2, 0
.fmd_cp:
    cmp x2, x21
    b.ge .fmd_hash
    ldrb w3, [x19, x2]
    strb w3, [x22, x2]
    add x2, x2, 1
    b .fmd_cp
.fmd_hash:
    mov w3, '#'
    strb w3, [x22, x2]
    add x2, x2, 1
    // Format decimal digits into stack scratch [sp, 48..63]
    add x4, sp, 48
    mov x5, 0
    mov x6, x20
    mov x7, 10
.fmd_dig:
    udiv x8, x6, x7
    msub x9, x8, x7, x6
    add w9, w9, '0'
    strb w9, [x4, x5]
    add x5, x5, 1
    mov x6, x8
    cbnz x6, .fmd_dig
.fmd_rev:
    sub x5, x5, 1
    ldrb w3, [x4, x5]
    strb w3, [x22, x2]
    add x2, x2, 1
    cbnz x5, .fmd_rev
    strb wzr, [x22, x2]
    mov x0, x22
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

// alloc_unique_mod_name(x0=preferred_name, x1=path) -> x0=unique_canon_name
alloc_unique_mod_name:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0                 // preferred
    mov x20, x1                 // path
    bl find_mod_by_canon_name
    cmp x0, 0
    b.lt .aumn_pref
    // Try path stem if valid, non-reserved, and unused
    mov x0, x20
    bl sys.path_module_name
    mov x21, x0
    bl sys.is_valid_ident
    cbz x0, .aumn_num
    mov x0, x21
    bl is_reserved
    cbnz x0, .aumn_num
    mov x0, x21
    bl find_mod_by_canon_name
    cmp x0, 0
    b.ge .aumn_num
    mov x0, x21
    b .aumn_ret
.aumn_num:
    mov x21, 2
.aumn_lp:
    mov x0, x19
    mov x1, x21
    bl fmt_mod_disambig
    mov x20, x0
    bl find_mod_by_canon_name
    cmp x0, 0
    b.lt .aumn_got
    add x21, x21, 1
    b .aumn_lp
.aumn_got:
    mov x0, x20
    b .aumn_ret
.aumn_pref:
    mov x0, x19
.aumn_ret:
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_mod_in_scope(x0=cur_mod, x1=name) -> x0=idx or -1 (clobbers x0..x3)
find_mod_in_scope:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0                 // cur_mod
    mov x20, x1                 // name
    cmp x19, 0
    b.lt .fms_unit
    ldr x22, [x28, sapphire.ST_MOD_LEN]
    cmp x19, x22
    b.ge .fms_unit
    // 1. Lexical alias table of cur_mod
    mov x0, x19
    mov x1, x20
    bl find_mod_alias
    cmp x0, 0
    b.ge .fms_ret
    // 2. Self-name of cur_mod
    mov x0, x19
    bl mod_ptr
    mov x21, x0
    ldr x0, [x21, sapphire.MOD_NAME]
    mov x1, x20
    bl sys.streq
    cbz x0, .fms_chk_unit
    mov x0, x19
    b .fms_ret
.fms_chk_unit:
    // Imported modules resolve strictly lexically; include-unit modules also see unit bindings
    ldr x0, [x21, sapphire.MOD_FLAGS]
    tst x0, sapphire.MODF_UNIT
    b.eq .fms_none
.fms_unit:
    ldr x22, [x28, sapphire.ST_MOD_LEN]
    cbz x22, .fms_none
    // 3a. Root module (mod 0) lexical aliases (shared across include-unit files)
    mov x0, 0
    mov x1, x20
    bl find_mod_alias
    cmp x0, 0
    b.ge .fms_ret
    // 3b. Canonical names of include-unit modules (root + included siblings)
    mov x21, 0
.fms_ulp:
    cmp x21, x22
    b.ge .fms_none
    mov x0, x21
    bl mod_ptr
    ldr x1, [x0, sapphire.MOD_FLAGS]
    tst x1, sapphire.MODF_UNIT
    b.eq .fms_unx
    ldr x0, [x0, sapphire.MOD_NAME]
    mov x1, x20
    bl sys.streq
    cbnz x0, .fms_uhit
.fms_unx:
    add x21, x21, 1
    b .fms_ulp
.fms_uhit:
    mov x0, x21
    b .fms_ret
.fms_none:
    mov x0, -1
.fms_ret:
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

// find_mod_by_name(x0=name) -> x0=idx or -1 (legacy 1-arg wrapper for advise; clobbers x0..x3)
find_mod_by_name:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    ldr x0, [x28, sapphire.ST_CUR_MOD]
    mov x1, x19
    bl find_mod_in_scope
    cmp x0, 0
    b.ge .fmbn_ret
    mov x0, x19
    bl find_mod_by_canon_name
.fmbn_ret:
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// find_ordinary_sym(x0=mod_idx, x1=name) -> x0=sym_idx or -1 (O(1) FNV-1a open-addressed leaf)
find_ordinary_sym:
    ldr x10, [x28, sapphire.ST_SYM_HT]
    ldr x11, [x28, sapphire.ST_SYMS]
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
    mov x9, sapphire.SM_SIZE
.probe:
    ldr w15, [x10, x12, lsl 2]
    cbz w15, .none
    sub x14, x15, 1
    madd x8, x14, x9, x11
    ldr x2, [x8, sapphire.SM_MOD]
    cmp x2, x0
    b.ne .nx
    ldr x3, [x8, sapphire.SM_NAME]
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
    ldr x10, [x28, sapphire.ST_LOC_HT]
    ldr x11, [x28, sapphire.ST_SYMS]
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
    mov x9, sapphire.SM_SIZE
.probe:
    ldr w15, [x10, x12, lsl 2]
    cbz w15, .none
    sub x14, x15, 1
    madd x8, x14, x9, x11
    ldr x2, [x8, sapphire.SM_PARENT]
    cmp x2, x0
    b.ne .nx
    ldr x3, [x8, sapphire.SM_NAME]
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
    ldr x20, [x19, sapphire.EX_KIND]
    cmp x20, sapphire.EXPR_SYM
    b.ne .tep_none
    ldr x20, [x28, sapphire.ST_EVAL_REGION]
    cmp x20, 0
    b.lt .tep_none
    mov x0, x20
    bl reg_ptr
    mov x21, x0
    ldr x22, [x21, sapphire.RG_PARAMS]
    ldr x23, [x21, sapphire.RG_PARAM_LEN]
    mov x24, 0
.tep_find:
    cmp x24, x23
    b.ge .tep_none
    mov x0, sapphire.RP_SIZE
    madd x25, x24, x0, x22
    ldr x0, [x25, sapphire.RP_NAME]
    ldr x1, [x19, sapphire.EX_B]
    bl sys.streq
    cbnz x0, .tep_found
    add x24, x24, 1
    b .tep_find
.tep_found:
    ldr x26, [x25, sapphire.RP_EVAL]
    cbnz x26, .tep_cycle
    mov x26, 1
    str x26, [x25, sapphire.RP_EVAL]
    ldr x26, [x25, sapphire.RP_ARG]
    cbnz x26, .tep_arg
    ldr x26, [x25, sapphire.RP_DEFAULT]
    cbz x26, .tep_none
    ldr x1, [x21, sapphire.RG_MOD]
    mov x2, x20
    b .tep_eval
.tep_arg:
    ldr x1, [x25, sapphire.RP_ARG_MOD]
    ldr x2, [x25, sapphire.RP_ARG_REGION]
.tep_eval:
    ldr x3, [x25, sapphire.RP_ARG_SCOPE]
    ldr x4, [x28, sapphire.ST_CUR_MOD]
    ldr x5, [x28, sapphire.ST_CUR_SCOPE]
    ldr x6, [x28, sapphire.ST_EVAL_REGION]
    stp x4, x5, [sp, -32]!
    stp x6, x3, [sp, 16]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x3, [x25, sapphire.RP_ARG_SCOPE]
    str x3, [x28, sapphire.ST_CUR_SCOPE]
    str x2, [x28, sapphire.ST_EVAL_REGION]
    mov x0, x26
    bl expr.eval
    str xzr, [x25, sapphire.RP_EVAL]
    ldp x4, x5, [sp]
    ldp x6, x3, [sp, 16]
    add sp, sp, 32
    str x4, [x28, sapphire.ST_CUR_MOD]
    str x5, [x28, sapphire.ST_CUR_SCOPE]
    str x6, [x28, sapphire.ST_EVAL_REGION]
    mov x4, 1
    b .tep_ret
.tep_cycle:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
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
    ldr x1, [x21, sapphire.SM_KIND]
    cmp x1, sapphire.SYM_ALIAS
    b.ne .ras_ok
    cmp x20, 32
    b.ge .ras_fail
    add x20, x20, 1
    // Target mod: SM_ADDR is target mod_name cstr or 0 (same mod as alias)
    ldr x0, [x21, sapphire.SM_ADDR]
    cbnz x0, .ras_find_mod
    ldr x22, [x21, sapphire.SM_MOD]
    b .ras_find_sym
.ras_find_mod:
    mov x1, x0
    ldr x0, [x21, sapphire.SM_MOD]
    bl find_mod_in_scope
    mov x22, x0
    cmp x22, 0
    b.lt .ras_fail
.ras_find_sym:
    mov x0, x22
    ldr x1, [x21, sapphire.SM_CACHE_LO]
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
    ldr x4, [x19, sapphire.EX_KIND]
    cmp x4, sapphire.EXPR_PRIV_SYM
    b.eq .res_priv
    cmp x4, sapphire.EXPR_LOCAL
    b.eq .res_local
    cmp x4, sapphire.EXPR_QUAL
    b.eq .res_qual
    // EXPR_SYM: parameterized region bindings have precedence over module symbols.
    mov x0, x19
    bl try_eval_region_param
    cbnz x4, .ret
    ldr x0, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x19, sapphire.EX_B]
    bl find_ordinary_sym
    cmp x0, 0
    b.ge .got_sid
    // Fallback: check CLI -D defines
    ldr x0, [x19, sapphire.EX_B]
    bl core_decl.find_cli_define
    cbz x2, .err_unres
    // x0=lo, x1=hi, x2=1(found)
    mov x2, 0                   // VAL_INT, label_dep=0
    mov x3, 1
    b .ret

.res_priv:
    ldr x0, [x19, sapphire.EX_LO]
    b .got_sid

.res_local:
    ldr x0, [x28, sapphire.ST_CUR_SCOPE]
    cmp x0, 0
    b.lt .err_no_scope
    ldr x1, [x19, sapphire.EX_B]
    bl find_local_sym
    b .got_sid

.res_qual:
    // Check frame.<member> inside an active or evaluated frame
    ldr x0, [x19, sapphire.EX_A]
    adr x1, .s_frame_ns
    bl sys.streq
    cbz x0, .res_qual_abi
    ldr x0, [x28, sapphire.ST_EVAL_FRAME]
    cbnz x0, .res_frame_lu
    ldr x0, [x28, sapphire.ST_ACT_FRAME]
    cbz x0, .res_qual_mod
.res_frame_lu:
    ldr x1, [x19, sapphire.EX_B]
    bl frames.lookup_const
    cbz x1, .err_bad_frame
    mov x4, -1
    str x4,  [x28, sapphire.ST_EV_RSYM]
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]
    mov x1, 0
    mov x2, 0
    mov x3, 1
    b .ret
.res_qual_abi:
    ldr x0, [x28, sapphire.ST_ABI]
    cbz x0, .res_qual_gpu
    ldr x0, [x19, sapphire.EX_A]
    adr x1, .s_abi_ns
    bl sys.streq
    cbz x0, .res_qual_gpu
    ldr x0, [x19, sapphire.EX_B]
    bl core_abi.abi_lookup_const
    cbz x1, .res_qual_mod
    mov x4, -1
    str x4,  [x28, sapphire.ST_EV_RSYM]
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]
    mov x1, 0
    mov x2, 0
    mov x3, 1
    b .ret
.res_qual_gpu:
    ldr x0, [x28, sapphire.ST_GPU]
    cbz x0, .res_qual_mod
    ldr x0, [x19, sapphire.EX_A]
    adr x1, .s_gpu_ns
    bl sys.streq
    cbz x0, .res_qual_mod
    ldr x0, [x19, sapphire.EX_B]
    bl core_abi.gpu_lookup_const
    cbz x1, .res_qual_mod
    mov x4, -1
    str x4,  [x28, sapphire.ST_EV_RSYM]
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]
    mov x1, 0
    mov x2, 0
    mov x3, 1
    b .ret
.res_qual_mod:
    ldr x0, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x19, sapphire.EX_A]
    bl find_mod_in_scope
    cmp x0, 0
    b.lt .res_qual_local
    ldr x1, [x19, sapphire.EX_B]
    bl find_ordinary_sym
    b .got_sid

.res_qual_local:
    // If EX_B has no '.', try local "EX_A.EX_B" in ST_CUR_MOD (struct/enum member)
    ldr x0, [x19, sapphire.EX_B]
    mov x1, '.'
    bl sys.str_has_char
    cbnz x0, .err_bad_mod
    ldr x0, [x19, sapphire.EX_A]
    ldr x1, [x19, sapphire.EX_B]
    bl sys.str_join_dot
    mov x1, x0
    ldr x0, [x28, sapphire.ST_CUR_MOD]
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
    str x4,  [x28, sapphire.ST_EV_RSYM]
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]

    // Follow canonical SYM_ALIAS chain if present
    ldr x6, [x20, sapphire.SM_KIND]
    cmp x6, sapphire.SYM_ALIAS
    b.ne .alias_done
    mov x0, x26
    bl resolve_alias_sym
    cmp x0, 0
    b.lt .err_alias_unres
    // Preserve exported alias sid for ELF reloc if alias itself is exported, else canonical sid
    ldr x4, [x20, sapphire.SM_OBJ_META]
    tst x4, 1
    csel x26, x26, x0, ne
    bl sym_ptr
    mov x20, x0
.alias_done:

    ldr x5, [x28, sapphire.ST_LAYOUT_ONLY]
    cbz x5, .chk_kind
    // Layout expression: must be earlier SYM_CONST
    ldr x6, [x20, sapphire.SM_KIND]
    cmp x6, sapphire.SYM_CONST
    b.ne .err_layout_lbl
    ldr x6, [x20, sapphire.SM_ORDER]
    ldr x7, [x28, sapphire.ST_MAX_ORD]
    cmp x6, x7
    b.ge .err_layout_ord

.chk_kind:
    ldr x6, [x20, sapphire.SM_KIND]
    cmp x6, sapphire.SYM_CONST
    b.eq .res_const
    cmp x6, sapphire.SYM_EXTERN
    b.eq .res_extern

    // Label / Local Label
    ldr x7, [x20, sapphire.SM_ADDR_DEF]
    cbnz x7, .lbl_def
    ldr x8, [x28, sapphire.ST_ALLOW_UNRES]
    cbnz x8, .lbl_allow_unres
    ldr x9, [x20, sapphire.SM_REG_IDX]
    cmp x9, 0
    b.lt .err_unres
    mov x0, x9
    bl reg_ptr
    ldr x10, [x0, sapphire.RG_EMITTED]
    cbz x10, .err_unemit_reg
    b .err_unres
.res_extern:
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .err_ext_raw
    str x26, [x28, sapphire.ST_EV_RSYM]
    mov x4, -1
    str x4,  [x28, sapphire.ST_EV_RREG]
    str xzr, [x28, sapphire.ST_EV_RADD]
    str xzr, [x28, sapphire.ST_EV_ROP]
    mov x0, 0
    mov x1, 0
    mov x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    mov x3, 1
    b .ret
.err_ext_raw:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_ext_raw
    bl sys.diag_err
    b .fail
.lbl_allow_unres:
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .lbl_au_ret
    str x26, [x28, sapphire.ST_EV_RSYM]
    ldr x5, [x20, sapphire.SM_REG_IDX]
    str x5,  [x28, sapphire.ST_EV_RREG]
.lbl_au_ret:
    mov x0, 0
    mov x1, 0
    mov x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP | sapphire.EVF_UNRES
    mov x3, 1
    b .ret
.lbl_def:
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .lbl_def_ret
    str x26, [x28, sapphire.ST_EV_RSYM]
    ldr x5, [x20, sapphire.SM_REG_IDX]
    str x5,  [x28, sapphire.ST_EV_RREG]
.lbl_def_ret:
    ldr x0, [x20, sapphire.SM_ADDR]
    mov x1, 0
    mov x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    mov x3, 1
    b .ret

.res_const:
    ldr x7, [x20, sapphire.SM_EVAL_ST]
    ldr x8, [x28, sapphire.ST_EVAL_GEN]
    sub x7, x7, x8
    cmp x7, 2
    b.eq .const_cached
    cmp x7, 1
    b.eq .err_cycle

    // Mark visiting, save eval env, evaluate const_expr
    orr x7, x8, 1
    str x7, [x20, sapphire.SM_EVAL_ST]

    ldr x21, [x28, sapphire.ST_CUR_MOD]
    ldr x22, [x28, sapphire.ST_CUR_SCOPE]
    ldr x23, [x28, sapphire.ST_CUR_DOLLAR]
    ldr x24, [x28, sapphire.ST_MAX_ORD]
    ldr x25, [x28, sapphire.ST_DOLLAR_INV]

    ldr x0, [x20, sapphire.SM_MOD]
    str x0, [x28, sapphire.ST_CUR_MOD]
    ldr x0, [x20, sapphire.SM_PARENT]
    str x0, [x28, sapphire.ST_CUR_SCOPE]
    ldr x0, [x28, sapphire.ST_LAYOUT_ONLY]
    cbz x0, .const_dollar
    ldr x0, [x20, sapphire.SM_ORDER]
    str x0, [x28, sapphire.ST_MAX_ORD]
    b .const_eval
.const_dollar:
    ldr x0, [x20, sapphire.SM_ADDR_DEF]  // const_stmt_idx (-1 if unplaced)
    cmp x0, 0
    b.lt .const_no_dol
    str xzr, [x28, sapphire.ST_DOLLAR_INV]
    ldr x3, [x28, sapphire.ST_OUT_FMT]
    cmp x3, sapphire.FMT_ELF64_OBJ
    b.ne .const_dol_raw
    ldr x4, [x20, sapphire.SM_REG_IDX]
    cmp x4, 0
    b.lt .const_no_dol
    str x0, [sp, -16]!
    mov x0, x4
    bl reg_ptr
    ldr x4, [x0, sapphire.RG_STMTS]
    ldr x5, [sp], 16
    mov x6, sapphire.SN_SIZE
    madd x4, x5, x6, x4
    ldr x1, [x4, sapphire.SN_OFFSET]
    str x1, [x28, sapphire.ST_CUR_DOLLAR]
    b .const_eval
.const_dol_raw:
    bl stmt_ptr
    ldr x1, [x0, sapphire.SN_OFFSET]
    ldr x2, [x28, sapphire.ST_ORG]
    add x1, x1, x2
    str x1, [x28, sapphire.ST_CUR_DOLLAR]
    b .const_eval
.const_no_dol:
    mov x1, 1
    str x1, [x28, sapphire.ST_DOLLAR_INV]
.const_eval:
    ldr x0, [x20, sapphire.SM_ADDR]      // const_expr
    bl expr.eval

    // Restore eval env
    str x21, [x28, sapphire.ST_CUR_MOD]
    str x22, [x28, sapphire.ST_CUR_SCOPE]
    str x23, [x28, sapphire.ST_CUR_DOLLAR]
    str x24, [x28, sapphire.ST_MAX_ORD]
    str x25, [x28, sapphire.ST_DOLLAR_INV]

    cbz x3, .const_fail
    tst x2, sapphire.EVF_UNRES
    b.ne .const_unres
    str x0, [x20, sapphire.SM_CACHE_LO]
    str x1, [x20, sapphire.SM_CACHE_HI]
    str x2, [x20, sapphire.SM_CACHE_FLG]
    ldr x7, [x28, sapphire.ST_EVAL_GEN]
    orr x7, x7, 2
    str x7, [x20, sapphire.SM_EVAL_ST]
    b .const_chk_layout
.const_unres:
    str xzr, [x20, sapphire.SM_EVAL_ST]
    b .const_chk_layout
.const_fail:
    str xzr, [x20, sapphire.SM_EVAL_ST]
    b .fail

.const_cached:
    ldr x0, [x20, sapphire.SM_CACHE_LO]
    ldr x1, [x20, sapphire.SM_CACHE_HI]
    ldr x2, [x20, sapphire.SM_CACHE_FLG]
.const_chk_layout:
    ldr x5, [x28, sapphire.ST_LAYOUT_ONLY]
    cbz x5, .const_ok
    tst x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .err_layout_lbl
.const_ok:
    mov x3, 1
    b .ret

.err_no_scope:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_noscope
    bl sys.diag_err
    b .fail
.err_bad_mod:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_badmod
    bl sys.diag_err
    b .fail
.err_bad_frame:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_bad_frame
    bl sys.diag_err
    b .fail
.s_frame_ns:  byte "frame", 0
.s_abi_ns:     byte "abi", 0
.s_gpu_ns:     byte "gpu", 0
.m_bad_frame: byte "unknown frame member", 0
.m_ext_raw:   byte "'extern' symbol cannot be resolved in flat-binary ('raw') output", 0
align 4
.err_unres:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_unres
    bl sys.diag_err
    b .fail
.err_alias_unres:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_alias_unres
    bl sys.diag_err
    b .fail
.err_unemit_reg:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_unemit_reg
    bl sys.diag_err
    b .fail
.err_layout_lbl:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_lay_lbl
    bl sys.diag_err
    b .fail
.err_layout_ord:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
    adr x2, .m_lay_ord
    bl sys.diag_err
    b .fail
.err_cycle:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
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
    ldr x6, [x28, sapphire.ST_SYM_LEN]
    cmp x6, SYM_MAX
    b.ge .as_sym_ovf
    add x7, x6, 1
    str x7, [x28, sapphire.ST_SYM_LEN]
    ldr x8, [x28, sapphire.ST_SYMS]
    mov x9, sapphire.SM_SIZE
    madd x8, x6, x9, x8
    str x0, [x8, sapphire.SM_KIND]
    str x1, [x8, sapphire.SM_NAME]
    str x2, [x8, sapphire.SM_MOD]
    str x3, [x8, sapphire.SM_PARENT]
    str x4, [x8, sapphire.SM_FILE]
    str x5, [x8, sapphire.SM_LINE]
    ldr x9, [x28, sapphire.ST_ACT_REG]
    str x9, [x8, sapphire.SM_REG_IDX]
    ldr x9, [x28, sapphire.ST_PARSE_ORD]
    str x9, [x8, sapphire.SM_ORDER]
    add x9, x9, 1
    str x9, [x28, sapphire.ST_PARSE_ORD]
    // Insert into O(1) hash table (ordinary or local; skip private labels)
    cmp x0, sapphire.SYM_PRIVATE_LABEL
    b.eq .as_ret
    cbz x1, .as_ret
    cmp x0, sapphire.SYM_LOCAL_LABEL
    b.eq .as_loc
    ldr x10, [x28, sapphire.ST_SYM_HT]
    mov x11, x2
    b .as_hash
.as_loc:
    ldr x10, [x28, sapphire.ST_LOC_HT]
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
    ldr x10, [x28, sapphire.ST_ACT_REG]
    cmp x10, 0
    b.ge .as_region
    ldr x6, [x28, sapphire.ST_STMT_LEN]
    cmp x6, STMT_MAX
    b.ge .as_stmt_ovf
    add x7, x6, 1
    str x7, [x28, sapphire.ST_STMT_LEN]
    ldr x8, [x28, sapphire.ST_STMTS]
    mov x9, sapphire.SN_SIZE
    madd x8, x6, x9, x8
    str x0, [x8, sapphire.SN_KIND]
    str x1, [x8, sapphire.SN_FILE]
    str x2, [x8, sapphire.SN_LINE]
    str x3, [x8, sapphire.SN_MOD]
    str x4, [x8, sapphire.SN_SCOPE]
    str x5, [x8, sapphire.SN_BITS]
    str x10, [x8, sapphire.SN_SRC_REG]
    ldr x9, [x28, sapphire.ST_ACT_FRAME]
    str x9, [x8, sapphire.SN_FRAME_ID]
    str xzr, [x8, sapphire.SN_SUGAR]
    ldr x9, [x28, sapphire.ST_CUR_EXP]
    str x9, [x8, sapphire.SN_EXP_ID]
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
    ldr x6, [x25, sapphire.RG_STMT_LEN]
    ldr x7, [x25, sapphire.RG_STMT_CAP]
    cmp x6, x7
    b.lt .asr_have
    lsl x8, x7, 1
    mov x9, 64
    cmp x7, 0
    csel x8, x9, x8, eq         // new_cap
    mov x9, sapphire.SN_SIZE
    mul x0, x8, x9
    str x8, [sp, -16]!
    bl sys.alloc
    ldr x8, [sp], 16
    mov x11, x0                 // new_buf
    ldr x1, [x25, sapphire.RG_STMTS]
    ldr x2, [x25, sapphire.RG_STMT_LEN]
    mov x9, sapphire.SN_SIZE
    mul x2, x2, x9
    cbz x2, .asr_nocopy
    mov x3, x11
.asr_cpy:
    ldr x4, [x1], 8
    str x4, [x3], 8
    sub x2, x2, 8
    cbnz x2, .asr_cpy
.asr_nocopy:
    str x11, [x25, sapphire.RG_STMTS]
    str x8,  [x25, sapphire.RG_STMT_CAP]
.asr_have:
    ldr x6, [x25, sapphire.RG_STMT_LEN]
    add x7, x6, 1
    str x7, [x25, sapphire.RG_STMT_LEN]
    ldr x8, [x25, sapphire.RG_STMTS]
    mov x9, sapphire.SN_SIZE
    madd x8, x6, x9, x8
    str x19, [x8, sapphire.SN_KIND]
    str x20, [x8, sapphire.SN_FILE]
    str x21, [x8, sapphire.SN_LINE]
    str x22, [x8, sapphire.SN_MOD]
    str x23, [x8, sapphire.SN_SCOPE]
    str x24, [x8, sapphire.SN_BITS]
    ldr x9, [x28, sapphire.ST_ACT_REG]
    str x9, [x8, sapphire.SN_SRC_REG]
    ldr x9, [x28, sapphire.ST_ACT_FRAME]
    str x9, [x8, sapphire.SN_FRAME_ID]
    str xzr, [x8, sapphire.SN_SUGAR]
    ldr x9, [x28, sapphire.ST_CUR_EXP]
    str x9, [x8, sapphire.SN_EXP_ID]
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
    mov x0, sapphire.SYM_PRIVATE_LABEL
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
    mov x0, sapphire.STMT_LABEL
    mov x7, x1
    mov x1, x4                  // file
    mov x4, x2                  // scope
    mov x2, x5                  // line
    mov x5, x3                  // bits
    mov x3, x7                  // mod
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
    mov x1, 1
    str x1, [x0, sapphire.SN_SUGAR]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

// emit_insn_stmt(x0=insn_ptr, x1=mod, x2=scope, x3=bits, x4=file, x5=line)
emit_insn_stmt:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl mark_org_blocked
    mov x0, sapphire.STMT_INSN
    mov x7, x1
    mov x1, x4                  // file
    mov x4, x2                  // scope
    mov x2, x5                  // line
    mov x5, x3                  // bits
    mov x3, x7                  // mod
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
    mov x1, 1
    str x1, [x0, sapphire.SN_SUGAR]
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
    mov x0, sapphire.SYM_LABEL
    mov x1, x20
    mov x2, x21
    mov x3, -1
    mov x4, x24
    mov x5, x25
    bl add_sym
    str x0, [x22]               // *scope_ptr = sid
    mov x19, x0
    bl mark_org_blocked
    mov x0, sapphire.STMT_LABEL
    mov x1, x24
    mov x2, x25
    mov x3, x21
    mov x4, x19
    mov x5, x23
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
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
    mov x0, sapphire.SYM_LOCAL_LABEL
    mov x1, x20
    mov x2, x21
    ldr x3, [x22]
    mov x4, x24
    mov x5, x25
    bl add_sym
    mov x19, x0
    bl mark_org_blocked
    mov x0, sapphire.STMT_LABEL
    mov x1, x24
    mov x2, x25
    mov x3, x21
    ldr x4, [x22]
    mov x5, x23
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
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
    ldr x0, [x28, sapphire.ST_EVAL_GEN]
    add x0, x0, 4
    str x0, [x28, sapphire.ST_EVAL_GEN]
    ret

// eval_layout_int(x0=Expr*, x1=mod_idx, x2=scope_idx) -> x0=lo, x1=hi, x2=ok(1/0)
eval_layout_int:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    str x1, [x28, sapphire.ST_CUR_MOD]
    str x2, [x28, sapphire.ST_CUR_SCOPE]
    mov x3, 1
    str x3, [x28, sapphire.ST_LAYOUT_ONLY]
    str xzr, [x28, sapphire.ST_ALLOW_UNRES]
    ldr x3, [x28, sapphire.ST_PARSE_ORD]
    str x3, [x28, sapphire.ST_MAX_ORD]
    bl reset_const_caches
    mov x0, x19
    bl expr.eval
    str xzr, [x28, sapphire.ST_LAYOUT_ONLY]
    cbz x3, .fail
    tst x2, sapphire.EVF_ADDR | sapphire.EVF_LABEL_DEP
    b.ne .bad
    mov x2, 1
    b .ret
.bad:
    ldr x0, [x19, sapphire.EX_FILE]
    ldr x1, [x19, sapphire.EX_LINE]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EOF
    b.eq .done
    ldr x3, [x2]
    add x3, x3, 1
    str x3, [x2]
    cmp x4, sapphire.TOK_NEWLINE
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
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EOF
    b.eq .done
    cmp x5, sapphire.TOK_NEWLINE
    b.ne .err
    ldr x4, [x21]
    add x4, x4, 1
    str x4, [x21]
    b .done
.err:
    ldr x1, [x0, sapphire.TK_LINE]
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
    ldr x8, [x28, sapphire.ST_CUR_MOD]
    str x8, [sp, 88]            // [sp,88]=caller_mid

    mov x19, x0                 // path
    mov x20, x1                 // inc_file
    mov x21, x2                 // inc_line
    mov x22, x3                 // inherited_bits
    mov x23, x4                 // is_root

    mov x0, x19
    bl sys.path_normalize
    mov x24, x0                 // norm_path

    ldr x25, [sp, 96]           // alias_or_0
    ldr x0, [x28, sapphire.ST_INC_LOGICAL]
    str xzr, [x28, sapphire.ST_INC_LOGICAL]
    cbnz x25, .have_mname
    cbnz x0, .mname_from_log
    mov x0, x19
.mname_from_log:
    bl sys.path_module_name
    mov x25, x0                 // bind_name
.have_mname:

    // Validate module alias / name
    mov x0, x25
    bl sys.is_valid_ident
    cbz x0, .bad_modname
    mov x0, x25
    bl is_reserved
    cbnz x0, .bad_modname

    // Check caller-local alias collision (same alias bound to a distinct file in this file)
    cbnz x23, .chk_mods_start
    ldr x0, [sp, 88]            // caller_mid
    mov x1, x25                 // bind_name
    bl find_mod_alias
    cmp x0, 0
    b.lt .chk_mods_start
    bl mod_ptr
    ldr x1, [x0, sapphire.MOD_NORM]
    mov x0, x24                 // norm_path
    bl sys.streq
    cbz x0, .dup_modname

.chk_mods_start:
    // Check duplicates and cycles by canonical normalized path
    mov x26, 0
    ldr x27, [x28, sapphire.ST_MOD_LEN]
.chk_mod:
    cmp x26, x27
    b.ge .mod_ok
    mov x0, x26
    bl mod_ptr
    mov x9, x0
    ldr x1, [x9, sapphire.MOD_NORM]
    mov x0, x24
    str x9, [sp, -16]!
    bl sys.streq
    ldr x9, [sp], 16
    cbnz x0, .same_path
    add x26, x26, 1
    b .chk_mod

.same_path:
    ldr x1, [x9, sapphire.MOD_IN_STACK]
    cbnz x1, .err_cycle
    ldr x2, [sp, 104]           // is_once
    ldr x3, [sp, 112]           // is_import
    orr x2, x2, x3
    cbz x2, .err_dup_inc
    cbnz x3, .same_bind
    // Re-included via include once: promote to include-unit visibility
    ldr x1, [x9, sapphire.MOD_FLAGS]
    orr x1, x1, sapphire.MODF_UNIT
    str x1, [x9, sapphire.MOD_FLAGS]
.same_bind:
    cbnz x23, .once_ok
    ldr x0, [sp, 88]            // caller_mid
    mov x1, x25                 // bind_name
    mov x2, x26                 // existing target_mid
    bl bind_mod_alias
    cbz x0, .dup_modname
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
    ldr x5, [x28, sapphire.ST_MOD_LEN]
    cmp x5, MOD_MAX
    b.lt .mod_cap_ok
    adr x0, s_lim_mod_max
    b fatal_limit
.mod_cap_ok:
    // Allocate deterministic unique canonical display name for --map/--list/--defogger
    mov x0, x25                 // bind_name
    mov x1, x19                 // path
    bl alloc_unique_mod_name
    mov x9, x0                  // canon_name
    ldr x5, [x28, sapphire.ST_MOD_LEN]
    add x6, x5, 1
    str x6, [x28, sapphire.ST_MOD_LEN]
    mov x0, x5
    bl mod_ptr
    str x19, [x0, sapphire.MOD_PATH]
    str x24, [x0, sapphire.MOD_NORM]
    str x9,  [x0, sapphire.MOD_NAME]
    str x26, [x0, sapphire.MOD_SRC]
    mov x6, 1
    str x6,  [x0, sapphire.MOD_IN_STACK]
    str xzr, [x0, sapphire.MOD_ALIASES]
    ldr x7,  [sp, 112]          // is_import
    mov x6, 0
    cbnz x23, .mod_set_unit
    cbnz x7, .mod_store_fl
.mod_set_unit:
    mov x6, sapphire.MODF_UNIT
.mod_store_fl:
    str x6,  [x0, sapphire.MOD_FLAGS]
    mov x24, x5                 // mid

    // Bind alias in caller's lexical scope
    cbnz x23, .mod_lex
    ldr x0, [sp, 88]            // caller_mid
    mov x1, x25                 // bind_name
    mov x2, x24                 // new mid
    bl bind_mod_alias

.mod_lex:
    // Lex source
    ldr x25, [x28, sapphire.ST_ERR_COUNT]
    mov x0, x19
    mov x1, x26
    mov x2, x27
    bl lexer.lex_source
    // x0 = toks, x1 = ntoks
    ldr x6, [x28, sapphire.ST_ERR_COUNT]
    cmp x6, x25
    b.ne .pop_fail

    // Parse tokens
    ldr x5, [sp, 112]           // is_import
    ldr x6, [x28, sapphire.ST_ACT_REG]
    str x6, [sp, 120]
    cbz x5, .pft_keep_reg
    mov x6, -1
    str x6, [x28, sapphire.ST_ACT_REG]
.pft_keep_reg:
    stp x0, x1, [sp, -32]!
    mov x0, debug_info.EXP_INCLUDE
    mov x1, x20                 // inc_file
    mov x2, x21                 // inc_line
    mov x3, x19                 // included path
    mov x4, x24                 // mid
    cbnz x23, .pft_root_noexp
    bl debug_info.push_exp
    b .pft_exp_sv
.pft_root_noexp:
    ldr x0, [x28, sapphire.ST_CUR_EXP]
.pft_exp_sv:
    str x0, [sp, 16]
    str x24, [x28, sapphire.ST_CUR_MOD]
    ldp x2, x3, [sp]            // toks, ntoks
    mov x0, x24                 // mid
    mov x1, x22                 // inherited_bits
    mov x4, x23                 // is_root
    bl parse_file_tokens
    ldr x0, [sp, 16]
    add sp, sp, 32
    bl debug_info.pop_exp
    ldr x6, [sp, 120]
    str x6, [x28, sapphire.ST_ACT_REG]
    ldr x6, [sp, 88]
    str x6, [x28, sapphire.ST_CUR_MOD]

    mov x0, x24
    bl mod_ptr
    str xzr, [x0, sapphire.MOD_IN_STACK]

    ldr x6, [x28, sapphire.ST_ERR_COUNT]
    cmp x6, x25
    cset x0, eq
    b .ret

.pop_fail:
    mov x0, x24
    bl mod_ptr
    str xzr, [x0, sapphire.MOD_IN_STACK]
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
.m_inc_cyc: byte "include cycle detected", 0
.m_dup_mod: byte "duplicate module alias in current file", 0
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
    ldr x24, [x0, sapphire.MOD_PATH] // file_path
    str x24, [sp, 96]

.stmt_loop:
    ldr x25, [sp, 88]
    cmp x25, x22
    b.ge .done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    mov x26, x0
    ldr x4, [x26, sapphire.TK_KIND]
    cbz x4, .done
    cmp x4, sapphire.TOK_NEWLINE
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
    cmp x4, sapphire.TOK_IDENT
    b.ne .skip_line
    ldr x27, [x26, sapphire.TK_TEXT]
    // Compute sw_next_eol in x9
    add x10, x25, 1
    mov x9, 1
    cmp x10, x22
    b.ge .inact_got_eol
    mov x0, x21
    mov x1, x10
    bl lexer.tok_ptr
    ldr x11, [x0, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_NEWLINE
    b.eq .inact_got_eol
    cmp x11, sapphire.TOK_EOF
    b.eq .inact_got_eol
    cmp x11, sapphire.TOK_EQ
    b.eq .skip_line
    cmp x11, sapphire.TOK_COLON
    b.eq .skip_line
    cmp x11, sapphire.TOK_IDENT
    b.ne .inact_not_eol
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_portable
    bl sys.streq
    cbz x0, .inact_not_eol
    mov x9, 1
    add x10, x25, 2
    cmp x10, x22
    b.ge .inact_got_eol
    mov x0, x21
    mov x1, x10
    bl lexer.tok_ptr
    mov x9, 1
    ldr x11, [x0, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_NEWLINE
    b.eq .inact_got_eol
    cmp x11, sapphire.TOK_EOF
    b.eq .inact_got_eol
.inact_not_eol:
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
    adr x1, .kw_if_gpu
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
    bl core_decl.is_end_closed_opener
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
    adr x1, .kw_if_gpu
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
    adr x1, .kw_eif_gpu
    bl sys.strcaseeq
    cbnz x0, .inact_eif_gpu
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
    bl core_decl.is_end_closed_opener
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
    ldr x7, [x26, sapphire.TK_LINE]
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
.inact_eif_gpu:
    add sp, sp, 16
    mov x0, 3                   // kind = gpu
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
    cmp x0, 3
    b.eq .inact_ev_gpu
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    mov x4, x20                 // cur_bits
    ldr x5, [x26, sapphire.TK_LINE]
    bl core_decl.eval_arch_cond
    b .inact_ev_done
.inact_ev_abi:
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    ldr x4, [x26, sapphire.TK_LINE]
    bl core_decl.eval_abi_cond
    b .inact_ev_done
.inact_ev_gpu:
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    ldr x4, [x26, sapphire.TK_LINE]
    bl core_decl.eval_gpu_cond
    b .inact_ev_done
.inact_ev_const:
    mov x0, x21
    mov x1, x22
    add x2, sp, 104             // 88 + 16
    mov x3, x24
    mov x4, x19                 // mod_idx
    mov x5, x23                 // cur_scope
    bl core_decl.eval_const_cond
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
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_cond_eif
    bl sys.diag_err
    b .skip_line
.err_dup_else:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_cond_else
    bl sys.diag_err
    b .skip_line

.chk_active_cond:
    // Active branch: check top-level if_arch / if_abi / if_const / elseif_* / else / end
    cmp x4, sapphire.TOK_IDENT
    b.ne .chk_labels
    ldr x27, [x26, sapphire.TK_TEXT]
    mov x0, x27
    adr x1, .kw_if_arch
    bl sys.strcaseeq
    cbnz x0, .act_if_arch
    mov x0, x27
    adr x1, .kw_if_abi
    bl sys.strcaseeq
    cbnz x0, .act_if_abi
    mov x0, x27
    adr x1, .kw_if_gpu
    bl sys.strcaseeq
    cbnz x0, .act_if_gpu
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
    adr x1, .kw_eif_gpu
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
    ldr x11, [x0, sapphire.TK_KIND]
    cmp x11, sapphire.TOK_NEWLINE
    b.eq .act_is_eol
    cmp x11, sapphire.TOK_EOF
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
    ldr x5, [x26, sapphire.TK_LINE]
    bl frames.emit_epilogue
    bl debug_info.pop_frame_exp
    ldr x6, [sp, 176]
    str xzr, [x6, frames.FR_ACTIVE]
    str xzr, [x28, sapphire.ST_ACT_FRAME]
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
    str x6, [x28, sapphire.ST_ACT_REG]
    mov x23, -1                 // reset local label scope
    b .skip_line
.act_end_cond:
    cbz x5, .err_unmatched_end
    sub x5, x5, 1
    str x5, [sp, 128]
    b .skip_line
.err_unmatched_end:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_cond_end
    bl sys.diag_err
    b .skip_line

.act_if_arch:
    mov x0, 1
    b .act_if_common
.act_if_abi:
    mov x0, 2
    b .act_if_common
.act_if_gpu:
    mov x0, 3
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
    cmp x0, 3
    b.eq .act_ev_gpu
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x20
    ldr x5, [x26, sapphire.TK_LINE]
    bl core_decl.eval_arch_cond
    b .act_ev_done
.act_ev_abi:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    ldr x4, [x26, sapphire.TK_LINE]
    bl core_decl.eval_abi_cond
    b .act_ev_done
.act_ev_gpu:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    ldr x4, [x26, sapphire.TK_LINE]
    bl core_decl.eval_gpu_cond
    b .act_ev_done
.act_ev_const:
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    mov x4, x19
    mov x5, x23
    bl core_decl.eval_const_cond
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
    ldr x7,  [x26, sapphire.TK_LINE]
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
    ldr x4, [x26, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.eq .lbl_chk_col
    cmp x4, sapphire.TOK_DOT_IDENT
    b.ne .after_labels
.lbl_chk_col:
    mov x0, x21
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COLON
    b.ne .after_labels

    // Consume label + ':'
    add x25, x25, 2
    str x25, [sp, 88]

    ldr x6, [sp, 144]           // is_import
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8              // forbid outside region if is_import or FMT_ELF64_OBJ
    cbz x6, .lbl_allowed
    ldr x7, [sp, 152]           // cur_region
    cmp x7, 0
    b.lt .err_imp_placed_lbl
.lbl_allowed:
    ldr x4, [x26, sapphire.TK_KIND]
    ldr x27, [x26, sapphire.TK_TEXT]
    ldr x5, [x26, sapphire.TK_LINE]
    cmp x4, sapphire.TOK_DOT_IDENT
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
    mov x0, sapphire.SYM_LABEL
    mov x1, x27
    mov x2, x19
    mov x3, -1
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    bl add_sym
    mov x23, x0                 // cur_scope = sid
    str x0, [sp, 184]           // prev_nonlocal_lbl = sid
    bl mark_org_blocked
    mov x0, sapphire.STMT_LABEL
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x23, [x0, sapphire.SN_ARG1]
    b .chk_labels

.def_local:
    cmp x23, 0
    b.lt .err_loc_early
    mov x0, x23
    mov x1, x27
    bl find_local_sym
    cmp x0, 0
    b.ge .err_dup_lbl
    mov x0, sapphire.SYM_LOCAL_LABEL
    mov x1, x27
    mov x2, x19
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    bl add_sym
    mov x9, x0
    bl mark_org_blocked
    str x9, [sp, -16]!
    mov x0, sapphire.STMT_LABEL
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    ldr x9, [sp], 16
    str x9, [x0, sapphire.SN_ARG1]
    b .chk_labels

.err_imp_placed_lbl:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_imp_placed
    bl sys.diag_err
    b .chk_labels

.err_res_lbl:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_res_name
    bl sys.diag_err
    b .chk_labels
.err_dup_lbl:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_dup_name
    bl sys.diag_err
    b .chk_labels
.err_loc_early:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x4, [x26, sapphire.TK_KIND]
    cbz x4, .done
    cmp x4, sapphire.TOK_NEWLINE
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
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_bad_start
    add x6, x25, 1
    cmp x6, x22
    b.ge .chk_directive
    mov x0, x21
    mov x1, x6
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
    b.ne .chk_directive

    add x25, x25, 2
    str x25, [sp, 88]
    ldr x27, [x26, sapphire.TK_TEXT]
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
    mov x0, sapphire.STMT_ANCHOR
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    mov x10, x0                 // anchor Stmt*
    mov x9, x1                  // anchor_idx
.const_no_anch:
    stp x9, x10, [sp, -16]!
    mov x0, sapphire.SYM_CONST
    mov x1, x27
    mov x2, x19
    mov x3, x23
    mov x4, x24
    ldr x5, [x26, sapphire.TK_LINE]
    bl add_sym
    mov x11, x0                 // sid
    ldp x9, x10, [sp], 16
    bl sym_ptr
    str x25, [x0, sapphire.SM_ADDR]     // const_expr
    str x9,  [x0, sapphire.SM_ADDR_DEF] // anchor stmt_idx (-1 if unplaced)
    cbz x10, .stmt_loop
    str x11, [x10, sapphire.SN_ARG1]    // anchor->sym_idx = sid
    b .stmt_loop

.const_res_err:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_res_name
    bl sys.diag_err
    b .skip_line
.const_dup_err:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_dup_name
    bl sys.diag_err
    b .skip_line

// Directives & scoped do ... end
.chk_directive:
    ldr x27, [x26, sapphire.TK_TEXT]

    // Scoped extension block: exact lowercase "do" [portable] followed by EOL/EOF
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
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_NEWLINE
    b.eq .enter_do
    cmp x5, sapphire.TOK_EOF
    b.eq .enter_do
    cmp x5, sapphire.TOK_IDENT
    b.ne .not_do
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_portable
    bl sys.streq
    cbz x0, .not_do
    add x6, x25, 2
    cmp x6, x22
    b.ge .enter_do
    mov x0, x21
    mov x1, x6
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_NEWLINE
    b.eq .enter_do
    cmp x5, sapphire.TOK_EOF
    b.ne .not_do
.enter_do:
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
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
    adr x1, .kw_incbin
    bl sys.strcaseeq
    cbnz x0, .dir_incbin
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
    adr x1, .kw_pin
    bl sys.strcaseeq
    cbnz x0, .dir_pin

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
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .insn_allowed
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, sapphire.RG_ATTRS]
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

    ldr x0, [x28, sapphire.ST_ARCH]
    cmp x0, sapphire.ARCH_AARCH64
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
    mov x0, sapphire.STMT_INSN
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x25, [x0, sapphire.SN_ARG1]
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
    ldr x3, [x28, sapphire.ST_ARCH]
    cmp x3, sapphire.ARCH_AARCH64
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
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_bits_a64
    bl sys.diag_err
    b .bits_eol
.bits_bad:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.eq .org_in_obj
    ldr x4, [sp, 104]           // is_root
    cbz x4, .org_not_root
    ldr x4, [x28, sapphire.ST_HAS_ORG]
    cbnz x4, .org_dup
    ldr x4, [x28, sapphire.ST_ORG_BLOCKED]
    cbnz x4, .org_late
    cbz x25, .org_eol
    mov x0, x25
    mov x1, x19
    mov x2, x23
    bl eval_layout_int
    cbz x2, .org_eol
    cbnz x1, .org_range
    str x0, [x28, sapphire.ST_ORG]
    mov x4, 1
    str x4, [x28, sapphire.ST_HAS_ORG]
    b .org_eol
.org_not_root:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_org_root
    bl sys.diag_err
    b .org_eol
.org_in_obj:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_org_obj
    bl sys.diag_err
    b .org_eol
.org_dup:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_org_dup
    bl sys.diag_err
    b .org_eol
.org_late:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_org_late
    bl sys.diag_err
    b .org_eol
.org_range:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .data_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    str x0, [sp, -16]!
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, sapphire.RG_ATTRS]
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
    ldr x5, [x26, sapphire.TK_LINE]
    mov x6, x19
    mov x7, x23
    bl parse_data_stmt
    ldr x20, [sp], 16
    b .stmt_loop

.dir_incbin:
    // Enforce placed/nobits region checks identical to .do_data
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .ib_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, sapphire.RG_ATTRS]
    tbnz x8, 3, .err_in_nobits
.ib_ok:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    cmp x25, x22
    b.ge .err_ib_str
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_STRING
    b.ne .err_ib_str
    ldr x27, [x0, sapphire.TK_TEXT]       // rel_path
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl expect_eol
    // Resolve path relative to current file & -I search dirs, then read raw bytes into arena
    mov x0, x24
    mov x1, x27
    bl core_decl.resolve_inc_path
    cbz x0, .err_ib_open
    bl sys.read_file
    cbz x0, .err_ib_open
    stp x0, x1, [sp, -16]!              // [sp,0]=buf, [sp,8]=len
    mov x0, sapphire.DI_SIZE
    bl sys.alloc
    ldp x1, x2, [sp], 16                // x1=buf, x2=len
    mov x4, 1
    str x4, [x0, sapphire.DI_KIND]
    ldr x5, [x26, sapphire.TK_LINE]
    str x5, [x0, sapphire.DI_LINE]
    str x1, [x0, sapphire.DI_PTR]
    str x2, [x0, sapphire.DI_LEN]
    str x0, [sp, -16]!
    bl mark_org_blocked
    mov x0, sapphire.STMT_DATA
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, 64
    bl add_stmt
    ldr x1, [sp], 16                    // item ptr
    mov x2, 1
    str x2, [x0, sapphire.SN_ARG1]        // width = 1 byte
    str x1, [x0, sapphire.SN_ARG2]        // items = &item
    str x2, [x0, sapphire.SN_ARG3]        // nitems = 1
    b .stmt_loop
.err_ib_str:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_ib_str
    bl sys.diag_err
    b .skip_line
.err_ib_open:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_ib_open
    bl sys.diag_err
    b .stmt_loop
.m_ib_str:  byte "incbin expects a string file path", 0
.m_ib_open: byte "incbin cannot open file", 0
align 4

.dir_f32:   mov x0, 4
    b .do_fdata
.dir_f64:   mov x0, 8
.do_fdata:
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .fdata_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    str x0, [sp, -16]!
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, sapphire.RG_ATTRS]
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
    ldr x5, [x26, sapphire.TK_LINE]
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
    ldr x8, [x0, sapphire.RG_ATTRS]
    mov x9, sapphire.REG_ATTR_ADDRESS | sapphire.REG_ATTR_NOBITS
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
    bl core_decl.parse_reserve_type
    cbz x2, .skip_line
    stp x0, x1, [sp, -32]!      // size, alignment
    str xzr, [sp, 16]
    ldr x4, [sp, 88 + 32]
    cmp x4, x22
    b.ge .res_eol
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_NEWLINE
    b.eq .res_eol
    cmp x5, sapphire.TOK_EOF
    b.eq .res_eol
    cmp x5, sapphire.TOK_COMMA
    b.ne .res_bad_pop
    add x4, x4, 1
    str x4, [sp, 88 + 32]
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_align
    bl sys.strcaseeq
    cbz x0, .res_bad_pop
    add x4, x4, 1
    str x4, [sp, 88 + 32]
    mov x0, x21
    mov x1, x4
    bl lexer.tok_ptr
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_EQ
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
    mov x0, sapphire.STMT_RESERVE
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    str x25, [x0, sapphire.SN_ARG1]
    str x27, [x0, sapphire.SN_ARG2]
    b .stmt_loop
.res_bad_pop:
    add sp, sp, 32
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_res_bad
    bl sys.diag_err
    b .skip_line
.err_res_region:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_res_region
    bl sys.diag_err
    b .skip_line
.m_res_bad: byte "invalid reserve declaration (expected type[, align=N])", 0
.m_res_region: byte "'reserve' requires an address or nobits region", 0
align 4
.dir_fill:  mov x0, sapphire.STMT_FILL
    b .do_layout
.dir_align: mov x0, sapphire.STMT_ALIGN
    b .do_layout
.dir_padto: mov x0, sapphire.STMT_PADTO
.do_layout:
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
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
    ldr x5, [x0, sapphire.TK_KIND]
    cmp x5, sapphire.TOK_COMMA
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

    cmp x27, sapphire.STMT_ALIGN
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
    ldr x8, [x0, sapphire.RG_ATTRS]
    tbnz x8, 3, .err_nobits_fill
.lay_emit:
    bl mark_org_blocked
    str x10, [sp, -16]!
    mov x0, x27
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x19
    mov x4, x23
    mov x5, x20
    bl add_stmt
    ldr x10, [sp], 16
    str x25, [x0, sapphire.SN_ARG1]
    str x10, [x0, sapphire.SN_ARG2]
    b .stmt_loop

.lay_neg:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_lay_neg
    bl sys.diag_err
    b .stmt_loop
.lay_pow2:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_pow2
    bl sys.diag_err
    b .stmt_loop
.lay_byte_rng:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .inc_chk_str
    ldr x0, [x0, sapphire.TK_TEXT]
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
    ldr x4, [x0, sapphire.TK_KIND]
.inc_chk_str:
    cmp x4, sapphire.TOK_STRING
    b.ne .inc_bad_pop
    ldr x27, [x0, sapphire.TK_TEXT] // rel path
    add x25, x25, 1
    str x25, [sp, 88 + 16]

    // Optional `as <alias>`
    cmp x25, x22
    b.ge .inc_eol
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .inc_eol
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .inc_eol
    add x25, x25, 1
    cmp x25, x22
    b.ge .inc_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .inc_bad_pop
    ldr x5, [x0, sapphire.TK_TEXT]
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
    bl core_decl.resolve_inc_path
    str x1, [x28, sapphire.ST_INC_LOGICAL]
    ldr x6, [sp]                // is_once
    ldr x5, [sp, 8]             // alias
    add sp, sp, 16
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x20                 // inherited bits
    mov x4, 0                   // is_root = 0
    mov x7, 0                   // is_import = 0
    str x19, [x28, sapphire.ST_CUR_MOD]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_STRING
    b.ne .imp_bad_pop
    ldr x27, [x0, sapphire.TK_TEXT]
    add x25, x25, 1
    str x25, [sp, 88 + 16]

    // Optional `as <alias>`
    cmp x25, x22
    b.ge .imp_eol
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .imp_eol
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .imp_eol
    add x25, x25, 1
    cmp x25, x22
    b.ge .imp_bad_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .imp_bad_pop
    ldr x5, [x0, sapphire.TK_TEXT]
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
    bl core_decl.resolve_inc_path
    str x1, [x28, sapphire.ST_INC_LOGICAL]
    ldr x5, [sp]                // alias
    add sp, sp, 16
    mov x1, x24
    ldr x2, [x26, sapphire.TK_LINE]
    mov x3, x20                 // inherited bits
    mov x4, 0                   // is_root = 0
    mov x6, 1                   // is_once = 1
    mov x7, 1                   // is_import = 1
    str x19, [x28, sapphire.ST_CUR_MOD]
    bl parse_include_ex
    b .stmt_loop
.imp_bad_pop:
    add sp, sp, 16
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_imp_str
    bl sys.diag_err
    b .skip_line
.err_imp_in_reg:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_reg_name
    ldr x27, [x0, sapphire.TK_TEXT] // rname
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x27
    bl is_reserved
    cbnz x0, .err_reg_name
    mov x0, x21
    mov x1, x22
    add x2, sp, 88
    mov x3, x24
    bl core_decl.parse_region_params
    stp x0, x1, [sp, -16]!
    // Parse optional comma-separated attributes: align=N, requires=feat1+feat2, alloc/write/exec/nobits
    mov x0, x21
    mov x1, x22
    add x2, sp, 88 + 16
    mov x3, x24
    mov x4, x19                 // mod_idx
    mov x5, x23                 // cur_scope
    bl core_decl.parse_region_attrs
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
    bl core_decl.find_or_create_region
    mov x25, x0                 // rid
    bl reg_ptr
    ldp x1, x2, [sp]
    ldp x3, x6, [sp, 16]        // x3=has_attrs, x6=elf_attrs
    ldr x7, [sp, 32]             // x7=address_expr
    str x7, [x0, sapphire.RG_ADDR_EXPR]
    str x19, [x0, sapphire.RG_ADDR_MOD]
    str x23, [x0, sapphire.RG_ADDR_SCOPE]
    ldp x7, x8, [sp, 48]
    str x7, [x0, sapphire.RG_PARAMS]
    str x8, [x0, sapphire.RG_PARAM_LEN]
    add sp, sp, 64
    ldr x4, [sp, 144]           // is_import
    cbz x4, .reg_ni
    str x4, [x0, sapphire.RG_FROM_IMP]
.reg_ni:
    ldr x4, [x0, sapphire.RG_EMITTED]
    cbnz x4, .err_reg_reopen
    cbz x3, .reg_attrs_ok
    ldr x4, [x0, sapphire.RG_HAS_ATTRS]
    cbz x4, .reg_set_attrs
    ldr x5, [x0, sapphire.RG_REQS]
    cmp x5, x1
    b.ne .err_reg_attr_conf
    ldr x5, [x0, sapphire.RG_ALIGN]
    cmp x5, x2
    b.ne .err_reg_attr_conf
    ldr x5, [x0, sapphire.RG_ATTRS]
    cmp x5, x6
    b.ne .err_reg_attr_conf
    b .reg_attrs_ok
.reg_set_attrs:
    str x1, [x0, sapphire.RG_REQS]
    str x2, [x0, sapphire.RG_ALIGN]
    str x6, [x0, sapphire.RG_ATTRS]
    mov x4, 1
    str x4, [x0, sapphire.RG_HAS_ATTRS]
.reg_attrs_ok:
    str x25, [sp, 152]          // cur_region = rid
    str x25, [x28, sapphire.ST_ACT_REG]
    ldr x5, [sp, 128]           // cond_len
    str x5, [sp, 160]           // region_cond_depth
    ldr x5, [x26, sapphire.TK_LINE]
    str x5, [sp, 168]           // region_line
    mov x23, -1                 // reset local label scope
    b .stmt_loop
.skip_line_params:
    add sp, sp, 16
    b .skip_line
.err_reg_attr_conf:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_reg_conf
    bl sys.diag_err
    b .stmt_loop
.m_reg_conf: byte "conflicting attributes when reopening region", 0
align 4
.err_reg_nest:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_reg_nest
    bl sys.diag_err
    b .skip_line
.err_reg_name:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_reg_name
    bl sys.diag_err
    b .skip_line
.err_reg_reopen:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_reg_reopen
    bl sys.diag_err
    b .stmt_loop

.dir_emit:
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_emit_syn
    ldr x27, [x0, sapphire.TK_TEXT] // first ident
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
    b.ne .emit_eol
    str x9, [sp, -16]!
    mov x0, x21
    add x1, x25, 1
    bl lexer.tok_ptr
    ldr x9, [sp], 16
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_emit_syn
    ldr x10, [x0, sapphire.TK_TEXT] // rname
    add x25, x25, 2
    str x25, [sp, 88]
    str x10, [sp, -16]!
    mov x0, x19
    mov x1, x27
    bl find_mod_in_scope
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .emit_not_as
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .kw_as
    bl sys.strcaseeq
    cbz x0, .emit_not_as
    ldr x9, [sp], 16
    // Call shdr.emit_as(&EmitAsArgs)
    ldr x10, [x26, sapphire.TK_LINE]
    ldr x11, [sp, 192]          // stmt_prev_lbl
    ldr x12, [sp, 152]          // cur_region
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    sub sp, sp, shdr.EAA_SIZE
    str x19, [sp, shdr.EAA_MID]
    str x23, [sp, shdr.EAA_SCOPE]
    str x20, [sp, shdr.EAA_BITS]
    str x9,  [sp, shdr.EAA_TARGET_MOD]
    str x27, [sp, shdr.EAA_SH_NAME]
    str x21, [sp, shdr.EAA_TOKS]
    str x22, [sp, shdr.EAA_NTOKS]
    str x8,  [sp, shdr.EAA_POS_PTR]
    str x24, [sp, shdr.EAA_FILE]
    str x10, [sp, shdr.EAA_LINE]
    str x11, [sp, shdr.EAA_PREV_LBL]
    str x12, [sp, shdr.EAA_CUR_REGION]
    mov x0, sp
    bl shdr.emit_as
    add sp, sp, shdr.EAA_SIZE
    b .stmt_loop
.emit_not_as:
    ldr x9, [sp], 16
.emit_reg_cont:
    mov x0, x9                  // target_mod
    mov x1, x27                 // rname
    bl core_decl.find_region
    cmp x0, 0
    b.lt .err_emit_reg
    mov x25, x0                 // rid
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    sub sp, sp, 64
    str x21, [sp, core_decl.BRPA_TOKS]
    str x22, [sp, core_decl.BRPA_NTOKS]
    str x8,  [sp, core_decl.BRPA_POS_PTR]
    str x24, [sp, core_decl.BRPA_FILE]
    str x25, [sp, core_decl.BRPA_RID]
    str x19, [sp, core_decl.BRPA_MOD]
    str x23, [sp, core_decl.BRPA_SCOPE]
    mov x0, sp
    bl core_decl.bind_region_params
    add sp, sp, 64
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
    ldr x4, [x0, sapphire.RG_EMITTED]
    cbnz x4, .err_emit_dup
    ldr x4, [x0, sapphire.RG_ATTRS]
    tst x4, sapphire.REG_ATTR_ADDRESS
    b.ne .err_emit_addr
    ldr x5, [x0, sapphire.RG_PARAM_LEN]
    ldr x3, [x0, sapphire.RG_NAME]
    mov x0, debug_info.EXP_REGION_EMIT
    mov x6, debug_info.EXP_REGION_PARAM
    cmp x5, 0
    csel x0, x6, x0, ne
    mov x1, x24                 // emit file
    ldr x2, [x26, sapphire.TK_LINE] // emit line
    mov x4, x25                 // rid
    bl debug_info.push_exp
    str x0, [sp, -16]!
    mov x0, x25
    bl core_decl.emit_region_into_current
    ldr x0, [sp], 16
    bl debug_info.pop_exp
    b .stmt_loop
.err_emit_syn:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_syn
    bl sys.diag_err
    b .skip_line
.err_emit_mod:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_mod
    bl sys.diag_err
    b .skip_line
.err_emit_reg:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_reg
    bl sys.diag_err
    b .stmt_loop
.err_emit_self:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_self
    bl sys.diag_err
    b .stmt_loop
.err_emit_addr:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_addr
    bl sys.diag_err
    b .stmt_loop
.m_emit_addr: byte "address region is non-emitting; reference its labels directly", 0
align 4
.err_emit_dup:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_emit_dup
    bl sys.diag_err
    b .stmt_loop

.err_imp_placed:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_imp_placed
    bl sys.diag_err
    b .skip_line

.inc_bad_pop:
    add sp, sp, 16
.inc_bad:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_inc_str
    bl sys.diag_err
    b .skip_line

.dir_struct:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    ldr x9, [x26, sapphire.TK_LINE]
    sub sp, sp, 64
    str x19, [sp, core_decl.DBA_MOD]
    str x23, [sp, core_decl.DBA_SCOPE]
    str x20, [sp, core_decl.DBA_BITS]
    str x21, [sp, core_decl.DBA_TOKS]
    str x22, [sp, core_decl.DBA_NTOKS]
    str x8,  [sp, core_decl.DBA_POS_PTR]
    str x24, [sp, core_decl.DBA_FILE]
    str x9,  [sp, core_decl.DBA_KW_LINE]
    mov x0, sp
    bl core_decl.parse_struct_decl
    add sp, sp, 64
    b .stmt_loop

.dir_enum:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    ldr x9, [x26, sapphire.TK_LINE]
    sub sp, sp, 64
    str x19, [sp, core_decl.DBA_MOD]
    str x23, [sp, core_decl.DBA_SCOPE]
    str x20, [sp, core_decl.DBA_BITS]
    str x21, [sp, core_decl.DBA_TOKS]
    str x22, [sp, core_decl.DBA_NTOKS]
    str x8,  [sp, core_decl.DBA_POS_PTR]
    str x24, [sp, core_decl.DBA_FILE]
    str x9,  [sp, core_decl.DBA_KW_LINE]
    mov x0, sp
    bl core_decl.parse_enum_decl
    add sp, sp, 64
    b .stmt_loop

.dir_contract:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    ldr x9, [x26, sapphire.TK_LINE]
    sub sp, sp, 64
    str x19, [sp, core_abi.CDA_MOD]
    str x23, [sp, core_abi.CDA_SCOPE]
    str x21, [sp, core_abi.CDA_TOKS]
    str x22, [sp, core_abi.CDA_NTOKS]
    str x8,  [sp, core_abi.CDA_POS_PTR]
    str x24, [sp, core_abi.CDA_FILE]
    str x9,  [sp, core_abi.CDA_LINE]
    mov x0, sp
    bl core_abi.parse_contract_decl
    add sp, sp, 64
    b .stmt_loop

.dir_pin:
    ldr x25, [sp, 88]
    add x25, x25, 1
    str x25, [sp, 88]
    mov x0, x21                 // toks
    mov x1, x22                 // ntoks
    add x2, sp, 88              // pos_ptr
    mov x3, x24                 // file
    ldr x4, [x26, sapphire.TK_LINE]
    bl core_abi.parse_pin_decl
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
    ldr x4, [x0, sapphire.TK_KIND]
    mov x0, x4
    str x4, [sp, -16]!
    bl core_decl.is_cmp_op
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
    ldr x5, [x26, sapphire.TK_LINE]
    mov x7, 0                   // no_dollar = 0
    ldr x8, [sp, 144]           // is_import
    cbz x8, .asrt_rec
    ldr x9, [sp, 152]           // cur_region
    cmp x9, 0
    b.ge .asrt_rec
    mov x7, 1                   // unplaced module top-level: no_dollar = 1
.asrt_rec:
    sub sp, sp, 64
    str x19, [sp, core_decl.RAA_MOD]
    str x23, [sp, core_decl.RAA_SCOPE]
    str x27, [sp, core_decl.RAA_LHS]
    str x3,  [sp, core_decl.RAA_OP]
    str x4,  [sp, core_decl.RAA_RHS]
    str x5,  [sp, core_decl.RAA_LINE]
    str x24, [sp, core_decl.RAA_FILE]
    str x7,  [sp, core_decl.RAA_NO_DOLLAR]
    mov x0, sp
    bl core_decl.record_assert
    add sp, sp, 64
    b .stmt_loop

.dir_frame:
    ldr x6, [sp, 144]
    ldr x8, [x28, sapphire.ST_OUT_FMT]
    orr x6, x6, x8
    cbz x6, .fr_placed_ok
    ldr x7, [sp, 152]
    cmp x7, 0
    b.lt .err_imp_placed
    mov x0, x7
    bl reg_ptr
    ldr x8, [x0, sapphire.RG_ATTRS]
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
    ldr x7, [x26, sapphire.TK_LINE]
    bl frames.parse_open
    add sp, sp, 16
    b .stmt_loop
.err_fr_nest:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_fr_nest
    bl sys.diag_err
    b .skip_line

.err_in_nobits:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_in_nobits
    bl sys.diag_err
    b .skip_line
.err_nobits_fill:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_alias_syn
    ldr x27, [x0, sapphire.TK_TEXT]   // alias name
    ldr x5, [x0, sapphire.TK_LINE]    // line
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_EQ
    b.ne .alias_bad_syn_pop
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .alias_bad_syn_pop
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .alias_bad_syn_pop
    ldr x6, [x0, sapphire.TK_TEXT]    // first ident (target_sym or target_mod)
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_DOT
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .alias_bad_syn_pop
    ldr x6, [x0, sapphire.TK_TEXT]    // target_sym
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
    mov x0, sapphire.SYM_ALIAS
    mov x1, x27
    mov x2, x19                     // declaring mod_idx
    mov x3, x23                     // scope
    mov x4, x24                     // file
    bl add_sym
    bl sym_ptr
    ldp x6, x7, [sp], 16
    str x7, [x0, sapphire.SM_ADDR]    // target mod_name cstr or 0
    str x6, [x0, sapphire.SM_CACHE_LO]// target sym_name cstr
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
    ldr x1, [x26, sapphire.TK_LINE]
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
    add x8, sp, 88              // pos_ptr (compute before sub sp)
    ldr x9, [x26, sapphire.TK_LINE]
    sub sp, sp, 64
    str x19, [sp, core_abi.DIA_MOD]
    str x23, [sp, core_abi.DIA_SCOPE]
    str x20, [sp, core_abi.DIA_BITS]
    str x21, [sp, core_abi.DIA_TOKS]
    str x22, [sp, core_abi.DIA_NTOKS]
    str x8,  [sp, core_abi.DIA_POS_PTR]
    str x24, [sp, core_abi.DIA_FILE]
    str x9,  [sp, core_abi.DIA_KW_LINE]
    mov x0, sp
    bl core_abi.parse_dll_import
    add sp, sp, 64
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_exp_syn
    ldr x27, [x0, sapphire.TK_TEXT] // sname
    ldr x5, [x0, sapphire.TK_LINE]  // sline
    add x25, x25, 1
    str x25, [sp, 88]
    // meta in x6: bind=GLOBAL(1<<1), vis=DEFAULT(0), type=0, has_type=0
    mov x6, sapphire.SYM_BIND_GLOBAL << 1
    stp x5, x6, [sp, -16]!      // [sp]=sline, [sp+8]=meta
.exp_attr_lp:
    ldr x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .exp_attr_done
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_err
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .exp_attr_err
    ldr x9, [x0, sapphire.TK_TEXT]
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
    orr x6, x6, sapphire.SYM_BIND_WEAK << 1
    str x6, [sp, 8]
    b .exp_attr_lp
.ea_func:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .ea_set_f
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, sapphire.SYM_TYPE_FUNC
    b.ne .exp_attr_err
.ea_set_f:
    and x6, x6, ~(3 << 4)
    orr x6, x6, (sapphire.SYM_TYPE_FUNC << 4) | 64
    str x6, [sp, 8]
    b .exp_attr_lp
.ea_obj:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .ea_set_o
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, sapphire.SYM_TYPE_OBJECT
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
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .err_obj_only
    ldr x7, [x28, sapphire.ST_EXPORTS]
    ldr x8, [x28, sapphire.ST_EXPORT_LEN]
    add x9, x8, 1
    str x9, [x28, sapphire.ST_EXPORT_LEN]
    mov x9, sapphire.ED_SIZE
    madd x7, x8, x9, x7
    str x19, [x7, sapphire.ED_MOD]
    str x27, [x7, sapphire.ED_NAME]
    str x6,  [x7, sapphire.ED_META]
    str x24, [x7, sapphire.ED_FILE]
    str x5,  [x7, sapphire.ED_LINE]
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
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .err_exp_syn
    ldr x27, [x0, sapphire.TK_TEXT]
    ldr x5, [x0, sapphire.TK_LINE]
    add x25, x25, 1
    str x25, [sp, 88]
    str x5, [sp, -16]!
    mov x0, x27
    bl is_reserved
    ldr x5, [sp], 16
    cbnz x0, .err_ext_res
    mov x6, sapphire.SYM_BIND_GLOBAL << 1
    stp x5, x6, [sp, -16]!
.ext_attr_lp:
    ldr x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .ext_attr_done
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_COMMA
    b.ne .ext_attr_done
    add x25, x25, 1
    str x25, [sp, 88 + 16]
    cmp x25, x22
    b.ge .exp_attr_err
    mov x0, x21
    mov x1, x25
    bl lexer.tok_ptr
    ldr x4, [x0, sapphire.TK_KIND]
    cmp x4, sapphire.TOK_IDENT
    b.ne .exp_attr_err
    ldr x9, [x0, sapphire.TK_TEXT]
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
    orr x6, x6, sapphire.SYM_BIND_WEAK << 1
    str x6, [sp, 8]
    b .ext_attr_lp
.exa_func:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .exa_set_f
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, sapphire.SYM_TYPE_FUNC
    b.ne .exp_attr_err
.exa_set_f:
    and x6, x6, ~(3 << 4)
    orr x6, x6, (sapphire.SYM_TYPE_FUNC << 4) | 64
    str x6, [sp, 8]
    b .ext_attr_lp
.exa_obj:
    add sp, sp, 16
    ldr x6, [sp, 8]
    tbz x6, 6, .exa_set_o
    lsr x7, x6, 4
    and x7, x7, 3
    cmp x7, sapphire.SYM_TYPE_OBJECT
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
    ldr x4, [x28, sapphire.ST_OUT_FMT]
    cmp x4, sapphire.FMT_ELF64_OBJ
    b.ne .err_obj_only
    stp x5, x6, [sp, -16]!
    mov x0, x19
    mov x1, x27
    bl find_ordinary_sym
    ldp x5, x6, [sp], 16
    cmp x0, 0
    b.lt .ext_add_new
    bl sym_ptr
    ldr x7, [x0, sapphire.SM_KIND]
    cmp x7, sapphire.SYM_EXTERN
    b.ne .err_ext_conf
    ldr x8, [x0, sapphire.SM_OBJ_META]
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
    str x8, [x0, sapphire.SM_OBJ_META]
    b .stmt_loop
.ext_add_new:
    ldr x9, [x28, sapphire.ST_ACT_REG]
    stp x6, x9, [sp, -16]!
    mov x10, -1
    str x10, [x28, sapphire.ST_ACT_REG]
    mov x0, sapphire.SYM_EXTERN
    mov x1, x27
    mov x2, x19
    mov x3, -1
    mov x4, x24
    // x5 = sline
    bl add_sym
    bl sym_ptr
    ldp x6, x9, [sp], 16
    str x9, [x28, sapphire.ST_ACT_REG]
    str x6, [x0, sapphire.SM_OBJ_META]
    b .stmt_loop
.err_exp_syn:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
    adr x2, .m_exp_syn
    bl sys.diag_err
    b .skip_line
.err_obj_only:
    mov x0, x24
    ldr x1, [x26, sapphire.TK_LINE]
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
    ldr x1, [x26, sapphire.TK_LINE]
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
    str xzr, [x28, sapphire.ST_ACT_FRAME]
.done_chk_reg:
    ldr x6, [sp, 152]
    cmp x6, 0
    b.lt .done_chk_cond
    mov x0, x24
    ldr x1, [sp, 168]
    adr x2, .m_reg_eof
    bl sys.diag_err
    mov x6, -1
    str x6, [x28, sapphire.ST_ACT_REG]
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
.kw_portable:  byte "portable", 0
.kw_bits:      byte "bits", 0
.kw_org:       byte "org", 0
.kw_byte:      byte "byte", 0
.kw_cstr:      byte "cstr", 0
.kw_incbin:    byte "incbin", 0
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
.kw_pin:       byte "pin", 0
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
.kw_if_gpu:    byte "if_gpu", 0
.kw_eif_gpu:   byte "elseif_gpu", 0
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
    mov x0, 256 * sapphire.DI_SIZE
    bl sys.alloc
    mov x25, x0                 // items[]
    mov x26, 0                  // count

    ldr x8, [x22]
    cmp x8, x21
    b.ge .err_empty
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_NEWLINE
    b.eq .err_empty
    cmp x9, sapphire.TOK_EOF
    b.eq .err_empty

.item_loop:
    ldr x8, [x22]
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    mov x27, x0                 // tok*
    ldr x9, [x27, sapphire.TK_KIND]
    mov x10, sapphire.DI_SIZE
    madd x10, x26, x10, x25     // &items[count]
    cmp x9, sapphire.TOK_STRING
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
    str xzr, [x10, sapphire.DI_KIND]
    ldr x11, [x27, sapphire.TK_LINE]
    str x11, [x10, sapphire.DI_LINE]
    str x0,  [x10, sapphire.DI_PTR]
    add x26, x26, 1
    b .chk_comma

.is_str:
    cmp x19, 1
    b.hi .err_str_w
    mov x11, 1
    str x11, [x10, sapphire.DI_KIND]
    ldr x11, [x27, sapphire.TK_LINE]
    str x11, [x10, sapphire.DI_LINE]
    ldr x11, [x27, sapphire.TK_TEXT]
    str x11, [x10, sapphire.DI_PTR]
    ldr x11, [x27, sapphire.TK_LO]
    str x11, [x10, sapphire.DI_LEN]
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
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
    b.ne .finish
    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]
    b .item_loop

.finish:
    // If x19 == 0 (cstr), append trailing NUL byte and set width = 1
    cbnz x19, .fin_w_ok
    mov x10, sapphire.DI_SIZE
    madd x10, x26, x10, x25
    mov x11, 1
    str x11, [x10, sapphire.DI_KIND]
    str x24, [x10, sapphire.DI_LINE]
    adr x11, .cstr_nul
    str x11, [x10, sapphire.DI_PTR]
    mov x11, 1
    str x11, [x10, sapphire.DI_LEN]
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
    mov x0, sapphire.STMT_DATA
    mov x1, x23
    mov x2, x24
    mov x5, 64
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
    str x25, [x0, sapphire.SN_ARG2]
    str x26, [x0, sapphire.SN_ARG3]
    b .ret

.err_empty:
    mov x0, x23
    mov x1, x24
    adr x2, .m_empty
    bl sys.diag_err
    b .fail_skip
.err_str_w:
    mov x0, x23
    ldr x1, [x27, sapphire.TK_LINE]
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

    mov x0, 256 * sapphire.DI_SIZE
    bl sys.alloc
    mov x25, x0                 // items[]
    mov x26, 0                  // count

    ldr x8, [x22]
    cmp x8, x21
    b.ge .pf_empty
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_NEWLINE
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
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_MINUS
    b.eq .pf_neg
    cmp x9, sapphire.TOK_PLUS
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
    ldr x9, [x0, sapphire.TK_KIND]

.pf_val:
    str x0, [sp, 104]           // save tok*
    cmp x9, sapphire.TOK_FLOAT
    b.eq .pf_float
    cmp x9, sapphire.TOK_INT
    b.eq .pf_int
    cmp x9, sapphire.TOK_IDENT
    b.ne .pf_bad

    // inf / nan
    ldr x0, [x0, sapphire.TK_TEXT]
    adr x1, .s_inf
    bl sys.strcaseeq
    cbnz x0, .pf_inf
    ldr x0, [sp, 104]
    ldr x0, [x0, sapphire.TK_TEXT]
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
    ldr x0, [x0, sapphire.TK_TEXT]
    cmp x19, 4
    cset x1, eq                 // is_f32
    bl ieee.parse_float_bits
    cbz x1, .pf_bad
    b .pf_sgn

.pf_int:
    ldr x0, [x0, sapphire.TK_LO]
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
    mov x0, sapphire.EX_SIZE
    bl sys.alloc
    ldr x4, [sp], 16
    mov x5, sapphire.EXPR_INT
    str x5, [x0, sapphire.EX_KIND]
    ldr x6, [sp, 104]
    ldr x6, [x6, sapphire.TK_LINE]
    str x6, [x0, sapphire.EX_LINE]
    str x4, [x0, sapphire.EX_LO]
    str xzr, [x0, sapphire.EX_HI]
    str x23, [x0, sapphire.EX_FILE]

    mov x10, sapphire.DI_SIZE
    madd x10, x26, x10, x25
    str xzr, [x10, sapphire.DI_KIND]
    str x6,  [x10, sapphire.DI_LINE]
    str x0,  [x10, sapphire.DI_PTR]
    add x26, x26, 1

    ldr x8, [x22]
    add x8, x8, 1
    str x8, [x22]
    cmp x8, x21
    b.ge .pf_done
    mov x0, x20
    mov x1, x8
    bl lexer.tok_ptr
    ldr x9, [x0, sapphire.TK_KIND]
    cmp x9, sapphire.TOK_COMMA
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
    mov x0, sapphire.STMT_DATA
    mov x1, x23
    mov x2, x24
    ldr x3, [sp, 88]            // mid
    ldr x4, [sp, 96]            // scope
    mov x5, 64
    bl add_stmt
    str x19, [x0, sapphire.SN_ARG1]
    str x25, [x0, sapphire.SN_ARG2]
    str x26, [x0, sapphire.SN_ARG3]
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
    ldr x19, [x28, sapphire.ST_REG_LEN]
    mov x20, 0
.lar_loop:
    cmp x20, x19
    b.ge .lar_ok
    mov x0, x20
    bl reg_ptr
    mov x21, x0
    ldr x0, [x21, sapphire.RG_ATTRS]
    tst x0, sapphire.REG_ATTR_ADDRESS
    b.eq .lar_next
    ldr x0, [x21, sapphire.RG_FROM_IMP]
    cbnz x0, .lar_next
    ldr x0, [x21, sapphire.RG_ADDR_EXPR]
    cbz x0, .lar_fail
    ldr x22, [x28, sapphire.ST_CUR_MOD]
    ldr x23, [x28, sapphire.ST_CUR_SCOPE]
    str x20, [x28, sapphire.ST_EVAL_REGION]
    ldr x1, [x21, sapphire.RG_ADDR_MOD]
    str x1, [x28, sapphire.ST_CUR_MOD]
    ldr x1, [x21, sapphire.RG_ADDR_SCOPE]
    str x1, [x28, sapphire.ST_CUR_SCOPE]
    bl expr.eval
    str x22, [x28, sapphire.ST_CUR_MOD]
    str x23, [x28, sapphire.ST_CUR_SCOPE]
    cbz x3, .lar_fail
    tst x2, sapphire.EVF_UNRES
    b.ne .lar_fail
    mov x24, x0                 // address cursor
    mov x25, x24                // base
    ldr x22, [x21, sapphire.RG_STMTS]
    ldr x23, [x21, sapphire.RG_STMT_LEN]
    mov x26, 0
.lar_stmt:
    cmp x26, x23
    b.ge .lar_reg_done
    mov x1, sapphire.SN_SIZE
    madd x27, x26, x1, x22
    ldr x0, [x27, sapphire.SN_KIND]
    cbnz x0, .lar_chk_res
    add x1, x26, 1
    cmp x1, x23
    b.ge .lar_set_label
    mov x2, sapphire.SN_SIZE
    madd x2, x1, x2, x22
    ldr x3, [x2, sapphire.SN_KIND]
    cmp x3, sapphire.STMT_RESERVE
    b.ne .lar_set_label
    ldr x3, [x2, sapphire.SN_ARG2]
    sub x4, x3, 1
    and x5, x24, x4
    cbz x5, .lar_set_label
    sub x24, x24, x5
    add x24, x24, x3
.lar_set_label:
    ldr x0, [x27, sapphire.SN_ARG1]
    bl sym_ptr
    str x24, [x0, sapphire.SM_ADDR]
    mov x1, 1
    str x1, [x0, sapphire.SM_ADDR_DEF]
    str x24, [x27, sapphire.SN_OFFSET]
    b .lar_stmt_next
.lar_chk_res:
    cmp x0, sapphire.STMT_RESERVE
    b.ne .lar_fail
    ldr x0, [x27, sapphire.SN_ARG2]
    sub x1, x0, 1
    and x2, x24, x1
    cbz x2, .lar_res_size
    sub x24, x24, x2
    add x24, x24, x0
.lar_res_size:
    ldr x0, [x27, sapphire.SN_ARG1]
    str x24, [x27, sapphire.SN_OFFSET]
    str x0, [x27, sapphire.SN_SIZE_B]
    add x24, x24, x0
.lar_stmt_next:
    add x26, x26, 1
    b .lar_stmt
.lar_reg_done:
    sub x0, x24, x25
    str x0, [x21, sapphire.RG_DATA_LEN]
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
    str x1, [x28, sapphire.ST_EVAL_REGION]
    ldr x27, [sp, 80]
    ldp x25, x26, [sp, 64]
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 96
    ret

