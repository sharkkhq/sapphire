// Shared WP9 reference AArch64 test harness (exposes pre-WP9 native AArch64 core_abi + core_decl)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp9_env.asm" as sapphire
include once "src/sys.asm" as sys
include once "src/lexer.asm" as lexer
import "src/ieee.hydro" as ieee
include once "src/ieee.hydro" as ieee
emit ieee.text
include once "tests/difftest/fixtures/wp9_a64_enc.asm" as a64_enc
include once "tests/difftest/fixtures/wp9_x86_enc.asm" as x86_enc
include once "tests/difftest/fixtures/wp9_core.asm" as core
include once "tests/difftest/fixtures/wp9_frames.asm" as frames
include once "tests/difftest/fixtures/wp9_ext.asm" as ext
include once "tests/difftest/fixtures/wp9_advise_contracts.asm" as advise_contracts
include once "tests/difftest/fixtures/wp9_debug_info.asm" as debug_info
include once "tests/difftest/fixtures/wp9_core_emit_ref.asm" as core_emit
include once "src/expr.asm" as expr
include once "tests/difftest/ref/core_decl_a64.asm" as core_decl
include once "tests/difftest/ref/core_abi_a64.asm" as core_abi

abi_lookup_const         = core_abi.abi_lookup_const
gpu_lookup_const         = core_abi.gpu_lookup_const
abi_canon_name           = core_abi.abi_canon_name
abi_phys_reg_name        = core_abi.abi_phys_reg_name
pin_buf_app              = core_abi.pin_buf_app
pin_find                 = core_abi.pin_find
pin_find_by_reg          = core_abi.pin_find_by_reg
pin_active_reg           = core_abi.pin_active_reg
err_pin_unmapped         = core_abi.err_pin_unmapped
err_pin_reserved         = core_abi.err_pin_reserved
err_pin_alias_conflict   = core_abi.err_pin_alias_conflict
is_cmp_op                = core_decl.is_cmp_op
eval_cmp_i128            = core_decl.eval_cmp_i128
is_end_closed_opener     = core_decl.is_end_closed_opener
lookup_prim_type         = core_decl.lookup_prim_type
make_tag_variant_path    = core_decl.make_tag_variant_path
make_gpu_abi_combo_path  = core_decl.make_gpu_abi_combo_path
// probe_dir_variants wrapped below so sys.read_file gets a real 16 MiB+ mmap arena (required under qemu-aarch64)
resolve_inc_path         = core_decl.resolve_inc_path
add_inc_dir              = core_decl.add_inc_dir
add_cli_define           = core_decl.add_cli_define
find_region              = core_decl.find_region
find_or_create_region    = core_decl.find_or_create_region
validate_asserts         = core_decl.validate_asserts
emit_region_into_current = core_decl.emit_region_into_current

align 4
probe_dir_variants:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x0
    mov x20, x1
    mov x0, 0
    movi x1, 16 * 1024 * 1024 + 65536
    mov x2, 3
    mov x3, 0x22
    mov x4, -1
    mov x5, 0
    mov x8, 222
    svc 0
    str x0, [x28, sapphire.ST_ARENA_CUR]
    movi x1, 16 * 1024 * 1024 + 65536
    add x0, x0, x1
    str x0, [x28, sapphire.ST_ARENA_END]
    mov x0, x19
    mov x1, x20
    bl core_decl.probe_dir_variants
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_abi_resolve_role:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    bl core_abi.abi_resolve_role
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    str x3, [x19, 24]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_parse_contract_reg_num:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    bl core_abi.parse_contract_reg_num
    str x0, [x19, 0]
    str x1, [x19, 8]
    str x2, [x19, 16]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_parse_contract_reg_list:
    stp x29, x30, [sp, -80]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    // [sp, 48]=pos, [sp, 56]=gp, [sp, 64]=vec
    mov x19, x0
    mov x20, x1
    mov x21, x2
    str xzr, [sp, 48]
    str xzr, [sp, 56]
    str xzr, [sp, 64]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x1
    mov x1, x0
    mov x0, x20
    add x3, sp, 48
    adr x4, f_test
    mov x5, 1
    add x6, sp, 56
    add x7, sp, 64
    bl core_abi.parse_contract_reg_list
    ldr x9, [sp, 56]
    str x9, [x21, 0]
    ldr x9, [sp, 64]
    str x9, [x21, 8]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x21, 16]
    ldr x9, [sp, 48]
    str x9, [x21, 24]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 80
    ret

align 4
w_parse_contract_decl:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x2, x0
    mov x3, x1
    mov x0, 0
    mov x1, -1
    add x4, sp, 32
    adr x5, f_test
    mov x6, 1
    bl core_abi.parse_contract_decl
    ldr x1, [x28, sapphire.ST_CONTRACT_LEN]
    cmp x1, 0
    b.le .wcd_no
    ldr x2, [x28, sapphire.ST_CONTRACTS]
    ldr x9, [x2, sapphire.CT_IN_MASK]
    str x9, [x20, 0]
    ldr x9, [x2, sapphire.CT_IN_VEC]
    str x9, [x20, 8]
    ldr x9, [x2, sapphire.CT_OUT_MASK]
    str x9, [x20, 16]
    ldr x9, [x2, sapphire.CT_OUT_VEC]
    str x9, [x20, 24]
    ldr x9, [x2, sapphire.CT_CLOB_MASK]
    str x9, [x20, 32]
    ldr x9, [x2, sapphire.CT_CLOB_VEC]
    str x9, [x20, 40]
    ldr x9, [x2, sapphire.CT_STACK_MAX]
    str x9, [x20, 48]
    ldr x9, [x2, sapphire.CT_STACK_NET]
    str x9, [x20, 56]
    ldr x9, [x2, sapphire.CT_FLAGS]
    str x9, [x20, 64]
.wcd_no:
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 72]
    str x1, [x20, 80]
    mov x0, x1
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_dll_import:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x3, x0
    mov x4, x1
    mov x0, 0
    mov x1, -1
    mov x2, 64
    add x5, sp, 32
    adr x6, f_test
    mov x7, 1
    bl core_abi.parse_dll_import
    ldr x0, [x28, sapphire.ST_PFT_CALLS]
    str x0, [x20, 0]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 8]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_pin_decl:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 1
    bl core_abi.parse_pin_decl
    ldr x1, [x28, sapphire.ST_PIN_LEN]
    str x1, [x20, 0]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 8]
    cmp x1, 0
    b.le .wpd_no
    ldr x2, [x28, sapphire.ST_PINS]
    ldr x9, [x2, core_abi.PIN_REGS + 0]
    str x9, [x20, 16]
    ldr x9, [x2, core_abi.PIN_REGS + 8]
    str x9, [x20, 24]
    ldr x9, [x2, core_abi.PIN_REGS + 16]
    str x9, [x20, 32]
    ldr x9, [x2, core_abi.PIN_REGS + 24]
    str x9, [x20, 40]
    ldr x9, [x2, core_abi.PIN_REGS + 32]
    str x9, [x20, 48]
    ldr x9, [x2, core_abi.PIN_REGS + 40]
    str x9, [x20, 56]
.wpd_no:
    mov x0, x1
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_find_cli_define:
    stp x29, x30, [sp, -32]!
    stp x19, x20, [sp, 16]
    mov x19, x1
    mov x20, x2
    cbz x0, .wfcd_q
    bl core_decl.add_cli_define
.wfcd_q:
    mov x0, x19
    bl core_decl.find_cli_define
    str x0, [x20, 0]
    str x1, [x20, 8]
    str x2, [x20, 16]
    mov x0, x2
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_eval_arch_cond:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, x20
    mov x5, 1
    bl core_decl.eval_arch_cond
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_eval_abi_cond:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 1
    bl core_decl.eval_abi_cond
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_eval_gpu_cond:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 1
    bl core_decl.eval_gpu_cond
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_eval_const_cond:
    stp x29, x30, [sp, -48]!
    str x19, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 0
    mov x5, -1
    bl core_decl.eval_const_cond
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_add_const_int:
    stp x29, x30, [sp, -16]!
    mov x3, x0
    mov x4, x1
    mov x5, x2
    mov x0, 0
    mov x1, -1
    mov x2, 64
    adr x6, f_test
    mov x7, 1
    bl core_decl.add_const_int
    ldr x0, [x28, sapphire.ST_SYM_LEN]
    ldr x1, [x28, sapphire.ST_ERR_COUNT]
    ldp x29, x30, [sp], 16
    ret

align 4
w_parse_struct_decl:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str xzr, [sp, 48]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x3, x0
    mov x4, x1
    mov x0, 0
    mov x1, -1
    mov x2, 64
    add x5, sp, 48
    adr x6, f_test
    mov x7, 1
    bl core_decl.parse_struct_decl
    ldr x21, [x28, sapphire.ST_SYM_LEN]
    str x21, [x20, 0]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 8]
    ldr x9, [x28, sapphire.ST_CB_CALLS]
    str x9, [x20, 16]
    mov x22, 0
.wsd_lp:
    cmp x22, x21
    b.ge .wsd_dn
    cmp x22, 5
    b.ge .wsd_dn
    mov x0, x22
    bl core.sym_ptr
    ldr x9, [x0, sapphire.SM_ADDR]
    ldr x9, [x9, sapphire.EX_LO]
    add x10, x22, 3
    str x9, [x20, x10, lsl 3]
    add x22, x22, 1
    b .wsd_lp
.wsd_dn:
    mov x0, x21
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_enum_decl:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str xzr, [sp, 48]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    mov x3, x0
    mov x4, x1
    mov x0, 0
    mov x1, -1
    mov x2, 64
    add x5, sp, 48
    adr x6, f_test
    mov x7, 1
    bl core_decl.parse_enum_decl
    ldr x21, [x28, sapphire.ST_SYM_LEN]
    str x21, [x20, 0]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 8]
    mov x22, 0
.wed_lp:
    cmp x22, x21
    b.ge .wed_dn
    cmp x22, 4
    b.ge .wed_dn
    mov x0, x22
    bl core.sym_ptr
    ldr x9, [x0, sapphire.SM_ADDR]
    ldr x10, [x9, sapphire.EX_LO]
    ldr x11, [x9, sapphire.EX_HI]
    lsl x12, x22, 1
    add x12, x12, 2
    str x10, [x20, x12, lsl 3]
    add x12, x12, 1
    str x11, [x20, x12, lsl 3]
    add x22, x22, 1
    b .wed_lp
.wed_dn:
    mov x0, x21
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_record_and_validate_assert:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    str x23, [sp, 48]
    mov x19, x1
    mov x20, x2
    mov x21, x3
    mov x1, 0
    mov x2, 1
    adr x3, f_test
    bl expr.make_int
    mov x22, x0
    mov x23, 0
    cbz x19, .wrv_rec
    mov x0, x20
    mov x1, 0
    mov x2, 1
    adr x3, f_test
    bl expr.make_int
    mov x23, x0
.wrv_rec:
    mov x0, 0
    mov x1, -1
    mov x2, x22
    mov x3, x19
    mov x4, x23
    mov x5, 1
    adr x6, f_test
    mov x7, x21
    bl core_decl.record_assert
    bl core_decl.validate_asserts
    ldr x0, [x28, sapphire.ST_ERR_COUNT]
    ldr x9, [x28, sapphire.ST_ASSERTS]
    ldr x1, [x9, sapphire.AS_STMT]
    ldr x23, [sp, 48]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_reserve_type:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 0
    bl core_decl.parse_reserve_type
    str x0, [x20, 0]
    str x1, [x20, 8]
    str x2, [x20, 16]
    mov x0, x2
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_region_params_and_bind:
    stp x29, x30, [sp, -64]!
    stp x19, x20, [sp, 16]
    stp x21, x22, [sp, 32]
    mov x19, x0
    mov x20, x1
    mov x21, x2
    mov x0, 0
    adr x1, s_reg
    bl core_decl.find_or_create_region
    mov x22, x0

    str xzr, [sp, 48]
    mov x0, x19
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 48
    adr x3, f_test
    bl core_decl.parse_region_params
    str x1, [x21, 0]
    mov x10, x0
    mov x11, x1
    mov x0, x22
    bl core.reg_ptr
    str x10, [x0, sapphire.RG_PARAMS]
    str x11, [x0, sapphire.RG_PARAM_LEN]

    str xzr, [sp, 48]
    mov x0, x20
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x20
    bl lexer.lex_source
    add x2, sp, 48
    adr x3, f_test
    mov x4, x22
    mov x5, 0
    mov x6, -1
    bl core_decl.bind_region_params
    str x0, [x21, 8]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x21, 16]
    ldp x21, x22, [sp, 32]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 64
    ret

align 4
w_parse_region_attrs:
    stp x29, x30, [sp, -48]!
    stp x19, x20, [sp, 16]
    str xzr, [sp, 32]
    mov x19, x0
    mov x20, x1
    bl sys.strlen
    mov x2, x0
    adr x0, f_test
    mov x1, x19
    bl lexer.lex_source
    add x2, sp, 32
    adr x3, f_test
    mov x4, 0
    mov x5, -1
    bl core_decl.parse_region_attrs
    str x0, [x20, 0]
    str x1, [x20, 8]
    str x2, [x20, 16]
    str x3, [x20, 24]
    str x4, [x20, 32]
    cmp x5, 0
    cset x9, ne
    str x9, [x20, 40]
    ldr x9, [x28, sapphire.ST_ERR_COUNT]
    str x9, [x20, 48]
    ldp x19, x20, [sp, 16]
    ldp x29, x30, [sp], 48
    ret

align 4
w_emit_region:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x1
    bl core_decl.emit_region_into_current
    ldr x0, [x28, sapphire.ST_STMT_LEN]
    str x0, [x19, 0]
    ldr x9, [x28, sapphire.ST_ASSERT_LEN]
    str x9, [x19, 8]
    ldr x9, [x28, sapphire.ST_MCASE_LEN]
    str x9, [x19, 16]
    ldr x9, [x28, sapphire.ST_MARM_LEN]
    str x9, [x19, 24]
    ldr x9, [x28, sapphire.ST_RMC_LAST_FILE]
    str x9, [x19, 32]
    ldr x9, [x28, sapphire.ST_ORG_BLOCKED]
    str x9, [x19, 40]
    mov x10, 0
    ldr x9, [x28, sapphire.ST_MARMS]
    cbz x9, .wer_nm
    ldr x10, [x9, sapphire.MAM_CMP_START]
.wer_nm:
    str x10, [x19, 48]
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

f_test: byte "test.asm", 0
s_reg:  byte "r0", 0

align 4
w_pin_buf_app:
    stp x29, x30, [sp, -32]!
    str x19, [sp, 16]
    mov x19, x0
    add x1, x0, x1
    bl core_abi.pin_buf_app
    sub x0, x0, x19
    ldr x19, [sp, 16]
    ldp x29, x30, [sp], 32
    ret

align 4
w_err_pin_reserved:
    stp x29, x30, [sp, -16]!
    ldrb w9, [x3]
    cbnz w9, .wepr_go
    mov x3, 0
.wepr_go:
    bl core_abi.err_pin_reserved
    ldp x29, x30, [sp], 16
    ret
