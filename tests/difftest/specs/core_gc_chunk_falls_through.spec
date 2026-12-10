# Differential test spec for src/core_gc.asm:chunk_falls_through
routine chunk_falls_through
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

arg ck struct
aux st struct
aux stmts struct
aux insn struct
aux mnem cstr
pin_state st
compare ret0

case empty_ck  ck=u64(@ptr:stmts),u64(0),u64(0),zero(40) st=zero(88),u64(1),zero(152) stmts=zero(120) insn=u64(@ptr:mnem) mnem="ret" expect ret0=1
case a64_ret   ck=u64(@ptr:stmts),u64(0),u64(1),zero(40) st=zero(88),u64(1),zero(152) stmts=u64(4),u64(1),u64(-1),u64(@ptr:insn),zero(88) insn=u64(@ptr:mnem) mnem="ret" expect ret0=0
case a64_add   ck=u64(@ptr:stmts),u64(0),u64(1),zero(40) st=zero(88),u64(1),zero(152) stmts=u64(4),u64(1),u64(-1),u64(@ptr:insn),zero(88) insn=u64(@ptr:mnem) mnem="add" expect ret0=1
case data_stmt ck=u64(@ptr:stmts),u64(0),u64(1),zero(40) st=zero(88),u64(1),zero(152) stmts=u64(2),u64(1),u64(-1),u64(0),zero(88) insn=u64(@ptr:mnem) mnem="ret" expect ret0=0
