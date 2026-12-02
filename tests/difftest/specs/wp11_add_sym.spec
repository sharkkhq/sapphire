# Differential test spec for src/core.asm:add_sym
routine w_add_sym
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg kind u64
arg name cstr
arg mod u64
arg parent u64
arg file cstr
arg line u64
aux syms struct
aux st struct
pin_state st
compare ret0
compare mem st[112:120]
compare mem syms[0:8]
compare mem syms[16:32]
compare mem syms[40:128]
case ord_lbl kind=0 name="foo" mod=0 parent=-1 file="t.asm" line=10 syms=zero(256) st=zero(104),u64(@ptr:syms),u64(0),zero(32),u64(1),zero(200),u64(-1),zero(632) expect ret0=0
case priv_lbl kind=2 name="" mod=0 parent=-1 file="t.asm" line=20 syms=zero(256) st=zero(104),u64(@ptr:syms),u64(0),zero(32),u64(5),zero(200),u64(-1),zero(632) expect ret0=0
