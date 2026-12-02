# Differential test spec for src/expr.asm:clear_ev_reloc
routine clear_ev_reloc
source tests/difftest/fixtures/wp3_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp3_ref_a64.asm

aux st struct
pin_state st
compare mem st[120:184]
compare mem st[152:184]

case from_nonzero st=zero(120),u64(0x400000),u64(1),u64(0),u64(0),u64(42),u64(7),u64(0x1234),u64(3) expect mem:st[152:184]=hex(ffffffffffffffffffffffffffffffff00000000000000000000000000000000)
case from_zero    st=zero(184)                                                                       expect mem:st[152:184]=hex(ffffffffffffffffffffffffffffffff00000000000000000000000000000000)
case from_allones st=zero(120),u64(0x99),u64(0),u64(1),u64(1),u64(0xffffffffffffffff),u64(0xffffffffffffffff),u64(0xffffffffffffffff),u64(0xffffffffffffffff) expect mem:st[152:184]=hex(ffffffffffffffffffffffffffffffff00000000000000000000000000000000)
