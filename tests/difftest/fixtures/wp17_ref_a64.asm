// AArch64 reference harness for WP17 (preserves original native AArch64 src/x86_simd.asm)
pin state @ sysv_x64:r15, aapcs64:x28
include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
include once "src/sys.asm" as sys
include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
include once "src/x86_enc.asm" as x86_enc
include once "src/x86_dis.asm" as x86_dis
include once "tests/difftest/ref/x86_x87_a64.asm" as x86_x87
include once "tests/difftest/ref/x86_simd_a64.asm" as x86_simd

set_vex        = x86_simd.set_vex
set_mand_pp    = x86_simd.set_mand_pp
set_legacy_op  = x86_simd.set_legacy_op
finish_cand    = x86_simd.finish_cand
check_imm8     = x86_simd.check_imm8
tbl_expect_msz = x86_simd.tbl_expect_msz
out_vreg       = x86_simd.out_vreg
out_mm         = x86_simd.out_mm

align 4
// Adapter: unpack ApplyRmArgs* -> original 7-arg apply_rm_op(x0..x6)
apply_rm_op:
    mov x8, x0
    ldr x0, [x8, 0]
    ldr x1, [x8, 8]
    ldr x2, [x8, 16]
    ldr x3, [x8, 24]
    ldr x4, [x8, 32]
    ldr x5, [x8, 40]
    ldr x6, [x8, 48]
    b x86_simd.apply_rm_op
