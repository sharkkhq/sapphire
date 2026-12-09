# Differential test spec for src/core.asm:eval_layout_int
routine w_eval_layout_int
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg ex struct
arg mod u64
arg scope u64
arg out outbuf
aux syms struct
aux st struct
pin_state st
compare ret0
compare mem out[0:24]
case int_42 ex=u64(0),u64(1),u64(42),u64(0),zero(32) mod=0 scope=-1 out=zero(24) syms=zero(128) st=zero(104),u64(@ptr:syms),u64(0),zero(480),u64(-1),zero(488) expect ret0=1
