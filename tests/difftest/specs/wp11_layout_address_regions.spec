# Differential test spec for src/core.asm:layout_address_regions
routine layout_address_regions
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

aux aex struct
aux syms struct
aux stmts struct
aux regs struct
aux st struct
pin_state st
compare ret0
compare mem regs[144:152]
compare mem syms[56:72]
compare mem stmts[48:64]
compare mem stmts[184:200]
case addr_reg_layout aex=u64(0),u64(1),u64(0x1004),u64(0),zero(32) syms=zero(128) stmts=u64(0),zero(56),u64(0),zero(64),u64(6),zero(56),u64(16),u64(8),zero(56) regs=zero(24),u64(@ptr:stmts),u64(2),zero(80),u64(64),u64(0),zero(32),u64(@ptr:aex),zero(48) st=zero(104),u64(@ptr:syms),u64(1),zero(224),u64(@ptr:regs),u64(1),zero(232),u64(-1),zero(400) expect ret0=1
