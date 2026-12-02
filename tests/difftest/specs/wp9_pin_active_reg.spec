# Differential test spec for src/core_abi.asm:pin_active_reg
routine pin_active_reg
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg rec struct
aux st struct
pin_state st
compare ret0

case a64_hit  rec=u64(0),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(192),u64(3),zero(312) expect ret0=28
case x64_hit  rec=u64(0),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(192),u64(1),zero(312) expect ret0=15
case unmapped rec=u64(0),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(192),u64(2),zero(312) expect ret0=0xffffffffffffffff
case no_abi   rec=u64(0),u64(15),u64(-1),u64(28),u64(-1),u64(-1),u64(-1),u64(1) st=zero(512)                  expect ret0=0xffffffffffffffff
