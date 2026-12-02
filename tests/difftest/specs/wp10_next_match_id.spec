# Differential test spec for src/core_emit.asm:next_match_id
routine next_match_id
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

aux st struct
pin_state st
compare ret0
compare mem st[472:480]

case from_zero st=zero(472),u64(0),zero(32) expect ret0=1
case from_41 st=zero(472),u64(41),zero(32) expect ret0=42
case large st=zero(472),u64(0x100000),zero(32) expect ret0=0x100001
