# Differential test spec for src/a64_simd.asm:is_fp_scalar
routine is_fp_scalar
source src/a64_simd.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp19_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble import "src/ieee.hydro" as ieee
preamble include once "src/ieee.hydro" as ieee
preamble emit ieee.text
preamble include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis
ref_aapcs64 tests/difftest/ref/a64_simd_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp19_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp19_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/ref/ieee_a64.asm" as ieee
ref_const include once "tests/difftest/fixtures/wp19_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp19_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp19_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp19_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp19_a64_dis_stub.asm" as a64_dis

arg rcls u64
compare ret0

case none rcls=0
case x    rcls=1
case sys  rcls=5
case b    rcls=6
case h    rcls=7
case s    rcls=8
case d    rcls=9
case q    rcls=10
case v    rcls=11
