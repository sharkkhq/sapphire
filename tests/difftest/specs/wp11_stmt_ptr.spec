# Differential test spec for src/core.asm:stmt_ptr
routine stmt_ptr
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg idx u64
aux st struct
pin_state st
compare ret0
case idx0 idx=0 st=zero(128),u64(0x30000),zero(864) expect ret0=0x30000
case idx4 idx=4 st=zero(128),u64(0x30000),zero(864) expect ret0=0x301e0
