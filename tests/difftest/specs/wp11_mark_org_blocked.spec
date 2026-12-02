# Differential test spec for src/core.asm:mark_org_blocked
routine mark_org_blocked
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

aux st struct
pin_state st
compare mem st[40:48]
case main_sets st=zero(40),u64(0),zero(312),u64(-1),zero(632)
case region_skips st=zero(40),u64(0),zero(312),u64(0),zero(632)
