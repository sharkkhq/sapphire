# Differential test spec for src/core.asm:sym_ptr
routine sym_ptr
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg idx u64
aux st struct
pin_state st
compare ret0
case idx0 idx=0 st=zero(104),u64(0x20000),zero(888) expect ret0=0x20000
case idx3 idx=3 st=zero(104),u64(0x20000),zero(888) expect ret0=0x20180
