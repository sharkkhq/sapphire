# Differential test spec for src/core_gc.asm:run_gc (end-to-end)
routine run_gc
source src/core_gc.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
preamble import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc
ref_aapcs64 tests/difftest/ref/core_gc_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const import "tests/difftest/fixtures/wp7_a64_consts.asm" as a64_enc
ref_const import "tests/difftest/fixtures/wp7_x86_consts.asm" as x86_enc

aux st struct
aux regs struct
aux syms struct
aux stmts struct
pin_state st
compare mem st[144:152]
compare mem st[216:240]
compare mem stmts[0:120]

case prune_dead_imp st=zero(88),u64(1),u64(0),u64(@ptr:regs),u64(0),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(3),zero(96) regs=zero(184) syms=u64(0),u64(0),u64(1),u64(-1),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) stmts=u64(2),u64(0),u64(-1),u64(0x55),zero(88),u64(0),u64(1),u64(-1),u64(0),zero(88),u64(2),u64(1),u64(-1),u64(0x99),zero(88) expect mem:st[144:152]=hex(0100000000000000) expect mem:st[216:240]=hex(000000000000000001000000000000000200000000000000)
case zero_root st=zero(88),u64(1),u64(0),u64(@ptr:regs),u64(0),u64(@ptr:syms),u64(1),u64(@ptr:stmts),u64(2),zero(96) regs=zero(184) syms=u64(0),u64(0),u64(1),u64(-1),u64(0),u64(0),u64(0),u64(1),u64(0),u64(0),u64(0),u64(0) stmts=u64(0),u64(1),u64(-1),u64(0),zero(88),u64(2),u64(1),u64(-1),u64(0x99),zero(88) expect mem:st[144:152]=hex(0000000000000000) expect mem:st[216:240]=hex(000000000000000001000000000000000200000000000000)
