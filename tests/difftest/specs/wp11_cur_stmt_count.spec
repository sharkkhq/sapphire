# Differential test spec for src/core.asm:cur_stmt_count
routine cur_stmt_count
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

aux regs struct
aux st struct
pin_state st
compare ret0
case main_stream regs=zero(224) st=zero(136),u64(19),zero(200),u64(@ptr:regs),zero(8),u64(-1),zero(632) expect ret0=19
case region_stream regs=zero(32),u64(7),zero(184) st=zero(136),u64(19),zero(200),u64(@ptr:regs),zero(8),u64(0),zero(632) expect ret0=7
