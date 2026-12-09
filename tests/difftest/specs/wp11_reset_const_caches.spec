# Differential test spec for src/core.asm:reset_const_caches
routine reset_const_caches
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

aux st struct
pin_state st
compare mem st[1008:1016]
# State(1096B): +1008 eval_gen (step = 4)
case bump_from_zero st=zero(1008),u64(0),zero(80)
case bump_from_eight st=zero(1008),u64(8),zero(80)
