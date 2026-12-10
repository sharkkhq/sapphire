# Differential test spec for src/a64_enc.asm:parse_mod
routine parse_mod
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

arg s cstr
compare ret0

case lsl   s="lsl"
case LSR   s="LSR"
case asr   s="asr"
case ror   s="ror"
case uxtb  s="uxtb"
case sxtw  s="sxtw"
case sxtx  s="sxtx"
case msl   s="msl"
case bad   s="nope"
