# Differential test spec for src/core.asm:cur_stmt_ptr
routine cur_stmt_ptr
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg idx u64
aux regs struct
aux st struct
pin_state st
compare ret0
case main_stream idx=2 regs=zero(224) st=zero(128),u64(0x50000),zero(208),u64(@ptr:regs),zero(8),u64(-1),zero(632) expect ret0=0x50100
case region_stream idx=3 regs=zero(24),u64(0x60000),zero(192) st=zero(128),u64(0x50000),zero(208),u64(@ptr:regs),zero(8),u64(0),zero(632) expect ret0=0x60180
