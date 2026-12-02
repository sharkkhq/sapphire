# Differential test spec for src/core.asm:mod_ptr
routine mod_ptr
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg idx u64
aux st struct
pin_state st
compare ret0
case idx0 idx=0 st=zero(80),u64(0x10000),zero(912) expect ret0=0x10000
case idx5 idx=5 st=zero(80),u64(0x10000),zero(912) expect ret0=0x10118
