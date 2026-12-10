// Portable harness for WP17 (src/x86_simd.asm) unit differential specs
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
include once "src/x86_enc.asm" as x86_enc
include once "src/x86_dis.asm" as x86_dis
include once "src/x86_x87.asm" as x86_x87
include once "src/x86_simd.asm" as x86_simd

set_vex        = x86_simd.set_vex
set_mand_pp    = x86_simd.set_mand_pp
set_legacy_op  = x86_simd.set_legacy_op
finish_cand    = x86_simd.finish_cand
check_imm8     = x86_simd.check_imm8
tbl_expect_msz = x86_simd.tbl_expect_msz
out_vreg       = x86_simd.out_vreg
out_mm         = x86_simd.out_mm
apply_rm_op    = x86_simd.apply_rm_op
