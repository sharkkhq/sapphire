# Differential test spec for src/x86_enc.asm:cand_consider
routine cand_consider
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

arg best outbuf
arg cand buf
compare mem best[0:32]

case empty_best best=hex(0000000000000000000000000000000000000000000000000000000000000000) cand=hex(0102000000000000000000000000000089d80000000000000000000000000000)
case shorter    best=hex(010300000000000000000000000000004889d800000000000000000000000000) cand=hex(0102000000000000000000000000000089d80000000000000000000000000000)
case longer     best=hex(0102000000000000000000000000000089d80000000000000000000000000000) cand=hex(010300000000000000000000000000004889d800000000000000000000000000)
case tie_win    best=hex(0102000000000000000000000000000089d80000000000000000000000000000) cand=hex(0102000000000000000000000000000089c00000000000000000000000000000)
case tie_lose   best=hex(0102000000000000000000000000000089c00000000000000000000000000000) cand=hex(0102000000000000000000000000000089d80000000000000000000000000000)
case invalid_c  best=hex(0102000000000000000000000000000089c00000000000000000000000000000) cand=hex(0001000000000000000000000000000090000000000000000000000000000000)
