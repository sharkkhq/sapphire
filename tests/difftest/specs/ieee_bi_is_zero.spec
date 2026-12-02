# Differential test spec for src/ieee.asm:bi_is_zero
routine bi_is_zero
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg p struct
compare ret0
case all_zero   p=zero(256)                             expect ret0=1
case low_bit    p=u64(1),zero(248)                      expect ret0=0
case high_word  p=zero(248),u64(0x8000000000000000)     expect ret0=0
case mid_word   p=zero(120),u64(42),zero(128)           expect ret0=0
