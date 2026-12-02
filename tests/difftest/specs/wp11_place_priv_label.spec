# Differential test spec for src/core.asm:place_priv_label
routine place_priv_label
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg sid u64
arg mod u64
arg scope u64
arg bits u64
arg file cstr
arg line u64
aux stmts struct
aux st struct
pin_state st
compare mem st[40:48]
compare mem st[136:144]
compare mem stmts[64:112]
case basic sid=3 mod=0 scope=1 bits=64 file="t.asm" line=12 stmts=zero(256) st=zero(128),u64(@ptr:stmts),u64(0),zero(216),u64(-1),zero(632)
