# Differential test spec for src/a64_enc.asm:enc_mov_imm
routine enc_mov_imm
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

arg sf u64
arg rd u64
arg val u64
arg file cstr
arg line u64
aux st struct
pin_state st
compare ret0
compare ret1

case z0     sf=1 rd=0  val=0                  file="t.asm" line=1 st=zero(128)
case z16    sf=1 rd=3  val=0x12340000         file="t.asm" line=2 st=zero(128)
case n1     sf=1 rd=5  val=0xffffffffffffffff file="t.asm" line=3 st=zero(128)
case n32    sf=0 rd=2  val=0xffffff00         file="t.asm" line=4 st=zero(128)
case bm64   sf=1 rd=4  val=0x00ff00ff00ff00ff file="t.asm" line=5 st=zero(128)
case bm32   sf=0 rd=6  val=0x55555555         file="t.asm" line=6 st=zero(128)
case bad_zr sf=1 rd=31 val=0x00ff00ff00ff00ff file="t.asm" line=7 st=zero(128)
case bad_v  sf=1 rd=0  val=0x12345678         file="t.asm" line=8 st=zero(128)
