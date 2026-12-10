# Differential test spec for src/x86_enc.asm:is_gp_sz
routine is_gp_sz
source src/x86_enc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd
ref_aapcs64 tests/difftest/ref/x86_enc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp16_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp16_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp16_x86_simd_stub.asm" as x86_simd

arg sz u64
compare ret0

case s0  sz=0
case s1  sz=1
case s2  sz=2
case s3  sz=3
case s4  sz=4
case s6  sz=6
case s8  sz=8
case s16 sz=16
