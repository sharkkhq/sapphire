# Differential test spec for src/a64_enc.asm:decode_bitmask
routine decode_bitmask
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

arg n u64
arg immr u64
arg imms u64
arg rbits u64
compare ret0
compare ret1

case b64_ff    n=1 immr=0  imms=7  rbits=64
case b64_hi    n=1 immr=1  imms=0  rbits=64
case b64_rep8  n=0 immr=0  imms=51 rbits=64
case b32_ff    n=0 immr=0  imms=7  rbits=32
case b32_badn  n=1 immr=0  imms=7  rbits=32
case all_ones  n=1 immr=0  imms=63 rbits=64
