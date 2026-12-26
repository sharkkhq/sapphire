# Differential test spec for src/core_gc.asm:remap_asserts
routine remap_asserts
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

arg arr struct
arg len u64
arg o2n struct
arg pfx struct
arg stmts struct
arg old_len u64
aux st struct
pin_state st
compare ret0
compare mem arr

case mix_mod0_imp arr=u64(1),u64(0),u64(0),u64(0x11),zero(32),u64(0),u64(0),u64(0),u64(0x22),zero(32),u64(1),u64(0),u64(2),u64(0x33),zero(32) len=3 o2n=u64(-1),u64(0),u64(1) pfx=u64(0),u64(0),u64(1),u64(2) stmts=u64(0),u64(1),zero(104),u64(0),u64(1),zero(104),u64(0),u64(1),zero(104) old_len=3 st=zero(248) expect ret0=2
