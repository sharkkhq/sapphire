# Differential test spec for src/core.asm:create_priv_label
routine create_priv_label
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg mod u64
arg file cstr
arg line u64
aux syms struct
aux st struct
pin_state st
compare ret0
compare mem st[112:120]
case basic mod=0 file="t.asm" line=5 syms=zero(256) st=zero(104),u64(@ptr:syms),u64(1),zero(240),u64(-1),zero(632) expect ret0=1
