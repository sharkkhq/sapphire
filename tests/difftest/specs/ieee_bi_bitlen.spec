# Differential test spec for src/ieee.asm:bi_bitlen
routine bi_bitlen
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg p struct
compare ret0
case zero      p=zero(256)                              expect ret0=0
case one       p=u64(1),zero(248)                       expect ret0=1
case bit63     p=u64(0x8000000000000000),zero(248)      expect ret0=64
case word1     p=u64(0),u64(1),zero(240)                expect ret0=65
case word1_b5  p=u64(0xffffffffffffffff),u64(0x20),zero(240) expect ret0=70
case top_bit   p=zero(248),u64(0x8000000000000000)      expect ret0=2048
