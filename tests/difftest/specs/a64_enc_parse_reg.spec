# Differential test spec for src/a64_enc.asm:parse_reg
routine parse_reg
source src/a64_enc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj
preamble include once "src/sys.asm" as sys
preamble include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
preamble include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
preamble include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_enc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const include once "tests/difftest/fixtures/wp18b_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18b_elf_consts.asm" as elf64_obj
ref_const include once "src/sys.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18b_lexer_stub.asm" as lexer
ref_const include once "tests/difftest/fixtures/wp18b_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp9_expr_stub.asm" as expr
ref_const include once "tests/difftest/fixtures/wp18b_a64_simd_stub.asm" as a64_simd

arg name cstr
compare ret0
compare ret1

case x0    name="x0"
case x30   name="x30"
case X19   name="X19"
case w0    name="w0"
case w29   name="w29"
case sp    name="sp"
case SP    name="SP"
case wsp   name="wsp"
case xzr   name="xzr"
case wzr   name="wzr"
case lr    name="lr"
case fp    name="fp"
case v0    name="v0"
case v31   name="v31"
case d15   name="d15"
case q7    name="q7"
case b3    name="b3"
case h1    name="h1"
case s31   name="s31"
case x31   name="x31"
case x00   name="x00"
case foo   name="foo"
