# Differential test spec for src/a64_simd.asm:out_vreg
routine out_vreg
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

arg rnum u64
arg qv u64
arg sz u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:12]

case v0_8b   rnum=0  qv=0 sz=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case v5_16b  rnum=5  qv=1 sz=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case v12_4s  rnum=12 qv=1 sz=2 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
case v31_2d  rnum=31 qv=1 sz=3 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(168) out=zero(64)
