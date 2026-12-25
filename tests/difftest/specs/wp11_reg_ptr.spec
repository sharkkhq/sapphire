# Differential test spec for src/core.asm:reg_ptr
routine reg_ptr
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg idx u64
aux st struct
pin_state st
compare ret0
case idx0 idx=0 st=zero(344),u64(0x40000),zero(648) expect ret0=0x40000
case idx2 idx=2 st=zero(344),u64(0x40000),zero(648) expect ret0=0x40210
