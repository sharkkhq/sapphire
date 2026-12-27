// Shared WP11 reference AArch64 test harness (preserved pre-WP11 native AArch64 core.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp11_env.asm" as sapphire
include once "src/sys.asm" as sys
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "src/lexer.asm" as lexer
include once "src/expr.asm" as expr
include once "tests/difftest/fixtures/wp11/stubs_core_abi.asm" as core_abi
include once "tests/difftest/fixtures/wp11/stubs_core_decl.asm" as core_decl
include once "tests/difftest/fixtures/wp11/stubs_linkplan.asm" as linkplan
include once "tests/difftest/fixtures/wp11/stubs_dbg.asm" as debug_info
include once "tests/difftest/fixtures/wp11/stubs_frames.asm" as frames
include once "tests/difftest/fixtures/wp11/stubs_ext.asm" as ext
include once "tests/difftest/fixtures/wp11/stubs_shdr.asm" as shdr
include once "tests/difftest/fixtures/wp11/stubs_enc_a64.asm" as a64_enc
include once "tests/difftest/fixtures/wp11/stubs_enc_x86.asm" as x86_enc
include once "tests/difftest/ref/core_a64.asm" as core

mod_ptr                = core.mod_ptr
sym_ptr                = core.sym_ptr
stmt_ptr               = core.stmt_ptr
reg_ptr                = core.reg_ptr
cur_stmt_count         = core.cur_stmt_count
cur_stmt_ptr           = core.cur_stmt_ptr
mark_org_blocked       = core.mark_org_blocked
emit_obj_reloc         = core.emit_obj_reloc
symbol_needs_reloc     = core.symbol_needs_reloc
is_directive           = core.is_directive
is_reserved            = core.is_reserved
find_mod_alias         = core.find_mod_alias
bind_mod_alias         = core.bind_mod_alias
find_mod_by_canon_name = core.find_mod_by_canon_name
fmt_mod_disambig       = core.fmt_mod_disambig
alloc_unique_mod_name  = core.alloc_unique_mod_name
find_mod_in_scope      = core.find_mod_in_scope
find_mod_by_name       = core.find_mod_by_name
find_ordinary_sym      = core.find_ordinary_sym
find_local_sym         = core.find_local_sym
resolve_alias_sym      = core.resolve_alias_sym
add_sym                = core.add_sym
add_stmt               = core.add_stmt
create_priv_label      = core.create_priv_label
place_priv_label       = core.place_priv_label
emit_insn_stmt         = core.emit_insn_stmt
reset_const_caches     = core.reset_const_caches
skip_eol               = core.skip_eol
expect_eol             = core.expect_eol
layout_address_regions = core.layout_address_regions

// ref_wrap adapter: unpack DefineUserLabelArgs* (x0) into pre-WP11 7-arg signature (x0..x6)
align 4
define_user_label:
    mov x9, x0
    ldr x0, [x9, 0]
    ldr x1, [x9, 8]
    ldr x2, [x9, 16]
    ldr x3, [x9, 24]
    ldr x4, [x9, 32]
    ldr x5, [x9, 40]
    ldr x6, [x9, 48]
    b core.define_user_label

align 4
_wp11_init_tables:
    stp x29, x30, [sp, -16]!
    mov x0, 0
    movi x1, 2097152 + 8 * core.SYM_HT_CAP
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, 222
    svc 0
    mov x9, x0
    str x9, [x28, sapphire.ST_ARENA_CUR]
    movi x10, 2097152 + 8 * core.SYM_HT_CAP
    add x9, x9, x10
    str x9, [x28, sapphire.ST_ARENA_END]
    movi x0, 32 * sapphire.MOD_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_MODS]
    movi x0, 256 * sapphire.SM_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_SYMS]
    movi x0, 256 * sapphire.SN_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_STMTS]
    movi x0, 32 * sapphire.RG_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_REGIONS]
    movi x0, 64 * sapphire.ED_SIZE
    bl sys.alloc
    str x0, [x28, sapphire.ST_EXPORTS]
    movi x0, 65536
    bl sys.alloc
    str x0, [x28, sapphire.ST_TMP_BUF]
    movi x0, core.SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, sapphire.ST_SYM_HT]
    movi x0, core.SYM_HT_CAP * 4
    bl sys.alloc
    str x0, [x28, sapphire.ST_LOC_HT]
    mov x9, -1
    str x9, [x28, sapphire.ST_ACT_REG]
    str x9, [x28, sapphire.ST_EVAL_REGION]
    str x9, [x28, sapphire.ST_EMIT_REG]
    str x9, [x28, sapphire.ST_CUR_SCOPE]
    str x9, [x28, sapphire.ST_EV_RSYM]
    str x9, [x28, sapphire.ST_EV_RREG]
    ldp x29, x30, [sp], 16
    ret

align 4
w_try_eval_region_param:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    bl core.try_eval_region_param
    cbz x4, .wtep_zero
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    str x3, [x19, 24]
    str x4, [x19, 32]
    b .wtep_ret
.wtep_zero:
    str xzr, [x19, 0]
    str xzr, [x19, 8]
    str xzr, [x19, 16]
    str xzr, [x19, 24]
    str xzr, [x19, 32]
.wtep_ret:
    mov x0, x4
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_resolve_sym:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x20, x0
    mov x19, x1
    bl _wp11_alloc_hts
    mov x0, x20
    bl core.resolve_sym
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    str x3, [x19, 24]
    mov x0, x3
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_eval_layout_int:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x3
    bl core.eval_layout_int
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    mov x0, x2
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_fmt_mod_disambig:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x2
    bl core.fmt_mod_disambig
    mov x9, 0
.wfmd_r:
    ldrb w10, [x0, x9]
    strb w10, [x19, x9]
    cbz w10, .wfmd_rd
    add x9, x9, 1
    b .wfmd_r
.wfmd_rd:
    mov x0, x9
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_alloc_unique_mod_name:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x2
    bl core.alloc_unique_mod_name
    mov x9, 0
.waum_r:
    ldrb w10, [x0, x9]
    strb w10, [x19, x9]
    cbz w10, .waum_rd
    add x9, x9, 1
    b .waum_r
.waum_rd:
    mov x0, x9
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_parse_data_src:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _wp11_init_tables
    mov x0, x20
    bl sys.strlen
    mov x2, x0
    adr x0, _wp11_fname
    mov x1, x20
    bl lexer.lex_source
    str xzr, [sp, 48]
    mov x2, x1
    mov x1, x0
    mov x0, x19
    add x3, sp, 48
    adr x4, _wp11_fname
    mov x5, 1
    mov x6, 0
    mov x7, -1
    cbnz x21, .wpds_flt
    bl core.parse_data_stmt
    b .wpds_done
.wpds_flt:
    bl core.parse_float_data_stmt
.wpds_done:
    ldr x9, [x28, sapphire.ST_STMT_LEN]
    str x9, [x22, 0]
    ldr x10, [x28, sapphire.ST_ERR_COUNT]
    str x10, [x22, 8]
    cmp x9, 0
    b.le .wpds_z
    mov x0, 0
    bl core.stmt_ptr
    ldr x10, [x0, sapphire.SN_ARG1]
    str x10, [x22, 16]
    ldr x10, [x0, sapphire.SN_ARG3]
    str x10, [x22, 24]
    b .wpds_ret
.wpds_z:
    str xzr, [x22, 16]
    str xzr, [x22, 24]
.wpds_ret:
    ldr x0, [x28, sapphire.ST_STMT_LEN]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_tokens_src:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _wp11_init_tables
    mov x9, 1
    str x9, [x28, sapphire.ST_MOD_LEN]
    mov x0, 0
    bl core.mod_ptr
    adr x9, _wp11_fname
    str x9, [x0, sapphire.MOD_PATH]
    str x9, [x0, sapphire.MOD_NORM]
    str x9, [x0, sapphire.MOD_NAME]
    mov x9, sapphire.MODF_UNIT
    str x9, [x0, sapphire.MOD_FLAGS]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, _wp11_fname
    mov x1, x19
    bl lexer.lex_source
    mov x2, x0
    mov x3, x1
    mov x0, 0
    mov x1, 64
    mov x4, x20
    mov x5, x21
    bl core.parse_file_tokens
    ldr x9, [x28, sapphire.ST_STMT_LEN]
    str x9, [x22, 0]
    ldr x9, [x28, sapphire.ST_SYM_LEN]
    str x9, [x22, 8]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x22, 16]
    ldr x9, [x28, sapphire.ST_ORG]
    str x9, [x22, 24]
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_parse_include:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    bl _wp11_init_tables
    mov x0, x19
    adr x1, _wp11_fname
    mov x2, 1
    mov x3, 64
    mov x4, 1
    bl core.parse_include
    str x0, [x20, 0]
    ldr x9, [x28, sapphire.ST_MOD_LEN]
    str x9, [x20, 8]
    ldr x9, [x28, sapphire.ST_STMT_LEN]
    str x9, [x20, 16]
    ldr x9, [x28, sapphire.ST_SYM_LEN]
    str x9, [x20, 24]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_parse_include_ex:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    bl _wp11_init_tables
    mov x0, x19
    adr x1, _wp11_fname
    mov x2, 1
    mov x3, 64
    mov x4, 1
    mov x5, x20
    mov x6, x21
    mov x7, x22
    bl core.parse_include_ex
    str x0, [x23, 0]
    ldr x9, [x28, sapphire.ST_MOD_LEN]
    str x9, [x23, 8]
    ldr x9, [x28, sapphire.ST_STMT_LEN]
    str x9, [x23, 16]
    ldr x9, [x28, sapphire.ST_SYM_LEN]
    str x9, [x23, 24]
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
_wp11_alloc_hts:
    mov x0, 0
    movi x1, 8 * core.SYM_HT_CAP
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, 222
    svc 0
    str x0, [x28, sapphire.ST_SYM_HT]
    movi x9, 4 * core.SYM_HT_CAP
    add x0, x0, x9
    str x0, [x28, sapphire.ST_LOC_HT]
    ret

align 4
w_add_sym:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    stp x23, x24, [sp, 48]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    mov x23, x4
    mov x24, x5
    bl _wp11_alloc_hts
    mov x0, x19
    mov x1, x20
    mov x2, x21
    mov x3, x22
    mov x4, x23
    mov x5, x24
    bl core.add_sym
    ldp x23, x24, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_define_user_label:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    bl _wp11_alloc_hts
    mov x0, x19
    bl define_user_label
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_find_ordinary_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _wp11_alloc_hts
    cbz x22, .wfos_go
    ldr x9, [x28, sapphire.ST_SYM_HT]
    str w22, [x9, x21, lsl 2]
.wfos_go:
    mov x0, x19
    mov x1, x20
    bl core.find_ordinary_sym
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_find_local_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x22, x3
    bl _wp11_alloc_hts
    cbz x22, .wfls_go
    ldr x9, [x28, sapphire.ST_LOC_HT]
    str w22, [x9, x21, lsl 2]
.wfls_go:
    mov x0, x19
    mov x1, x20
    bl core.find_local_sym
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_resolve_alias_sym:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str x21, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    bl _wp11_alloc_hts
    cbz x21, .wras_go
    ldr x9, [x28, sapphire.ST_SYM_HT]
    str w21, [x9, x20, lsl 2]
.wras_go:
    mov x0, x19
    bl core.resolve_alias_sym
    ldr x21, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

_wp11_fname: byte "test.asm", 0
align 4
