# Differential test spec for src/a64_dis.asm:sign_ext
routine sign_ext
source src/a64_dis.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_dis_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd

arg val u64
arg nbits u64
compare ret0

case s7_pos   val=0x3f      nbits=7  expect ret0=63
case s7_neg   val=0x40      nbits=7  expect ret0=-64
case s9_neg1  val=0x1ff     nbits=9  expect ret0=-1
case s10_neg  val=0x200     nbits=10 expect ret0=-512
case s14_pos  val=0x1fff    nbits=14 expect ret0=8191
case s14_neg  val=0x2000    nbits=14 expect ret0=-8192
case s19_neg  val=0x7ffff   nbits=19 expect ret0=-1
case s21_neg  val=0x100000  nbits=21 expect ret0=-1048576
case s26_pos  val=0x1ffffff nbits=26 expect ret0=33554431
case s26_neg  val=0x2000000 nbits=26 expect ret0=-33554432
