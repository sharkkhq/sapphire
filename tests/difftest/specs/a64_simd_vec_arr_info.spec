# Differential test spec for src/a64_simd.asm:vec_arr_info
routine vec_arr_info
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

arg arr u64
compare ret0

case none arr=0
case a8b  arr=1
case a16b arr=2
case a4h  arr=3
case a8h  arr=4
case a2s  arr=5
case a4s  arr=6
case a1d  arr=7
case a2d  arr=8
case a2h  arr=9
case a1q  arr=10
