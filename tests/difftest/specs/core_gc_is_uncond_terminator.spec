# Differential test spec for src/core_gc.asm:is_uncond_terminator
routine is_uncond_terminator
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

arg mnem cstr
aux st struct
pin_state st
compare ret0

case a64_ret  mnem="RET"  st=zero(88),u64(1),zero(152) expect ret0=1
case a64_b    mnem="b"    st=zero(88),u64(1),zero(152) expect ret0=1
case a64_bl   mnem="bl"   st=zero(88),u64(1),zero(152) expect ret0=0
case x86_jmp  mnem="JMP"  st=zero(88),u64(0),zero(152) expect ret0=1
case x86_ud2  mnem="ud2"  st=zero(88),u64(0),zero(152) expect ret0=1
case x86_b    mnem="b"    st=zero(88),u64(0),zero(152) expect ret0=0
case x86_call mnem="call" st=zero(88),u64(0),zero(152) expect ret0=0
