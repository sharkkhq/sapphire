# Differential test spec for src/x86_enc.asm:imm_fits_sz
routine imm_fits_sz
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

arg lo u64
arg hi u64
arg flags u64
arg nbytes u64
arg mode u64
compare ret0

case unres      lo=0xffffffffffffffff hi=0xffffffffffffffff flags=4 nbytes=1 mode=2
case sz8        lo=0x123456789abcdef0 hi=0 flags=0 nbytes=8 mode=0
case u8_ok      lo=255 hi=0 flags=0 nbytes=1 mode=1
case u8_ovf     lo=256 hi=0 flags=0 nbytes=1 mode=1
case s8_neg_ok  lo=0xffffffffffffff80 hi=0xffffffffffffffff flags=0 nbytes=1 mode=2
case s8_neg_ovf lo=0xffffffffffffff7f hi=0xffffffffffffffff flags=0 nbytes=1 mode=2
case s32_ok     lo=0x7fffffff hi=0 flags=0 nbytes=4 mode=2
case s32_ovf    lo=0x80000000 hi=0 flags=0 nbytes=4 mode=2
case u32_ok     lo=0xffffffff hi=0 flags=0 nbytes=4 mode=0
case u16_ovf    lo=0x10000 hi=0 flags=0 nbytes=2 mode=0
