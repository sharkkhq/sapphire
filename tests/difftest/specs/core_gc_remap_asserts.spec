# Differential test spec for src/core_gc.asm:remap_asserts (non-SP pair replacement)
routine remap_asserts
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_kyogre_env.asm" as kyogre
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_kyogre_env.asm" as kyogre
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg arr struct
arg len u64
arg o2n struct
arg old_len u64
compare ret0
compare mem arr

case mix_mod0_imp arr=u64(1),u64(0),u64(0),u64(0x11),zero(32),u64(0),u64(0),u64(0),u64(0x22),zero(32),u64(1),u64(0),u64(2),u64(0x33),zero(32) len=3 o2n=u64(-1),u64(0),u64(1) old_len=3 expect ret0=2
