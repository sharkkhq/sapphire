# Differential test spec for src/x86_enc.asm:parse_cc
routine parse_cc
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

arg name cstr
compare ret0

case o   name="o"
case no  name="no"
case b   name="b"
case ae  name="ae"
case e   name="e"
case nz  name="nz"
case be  name="be"
case nbe name="nbe"
case s   name="s"
case pe  name="pe"
case po  name="po"
case l   name="l"
case ge  name="ge"
case ng  name="ng"
case nle name="nle"
case bad name="xx"
