# Differential test spec for src/a64_dis.asm:is_movwide
routine is_movwide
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
arg sf u64
compare ret0

case w32_lo    val=0x00001234         sf=0 expect ret0=1
case w32_hi    val=0x56780000         sf=0 expect ret0=1
case w32_inv0  val=0xffff1234         sf=0 expect ret0=1
case w32_inv1  val=0x1234ffff         sf=0 expect ret0=1
case w32_no    val=0x12345678         sf=0 expect ret0=0
case x64_l0    val=0x000000000000abcd sf=1 expect ret0=1
case x64_l1    val=0x00000000abcd0000 sf=1 expect ret0=1
case x64_l2    val=0x0000abcd00000000 sf=1 expect ret0=1
case x64_l3    val=0xabcd000000000000 sf=1 expect ret0=1
case x64_inv2  val=0xffff1234ffffffff sf=1 expect ret0=1
case x64_no    val=0x00ff00ff00ff00ff sf=1 expect ret0=0
