# Differential test spec for src/core.asm:expect_eol
routine expect_eol
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg toks struct
arg ntoks u64
arg posp struct
arg file cstr
aux st struct
pin_state st
compare mem posp[0:8]
compare mem st[48:56]
case ok_nl toks=u64(1),zero(32),u64(0),zero(32) ntoks=2 posp=u64(0) file="t.asm" st=zero(584),u64(1),zero(408)
case trailing_err toks=u64(2),u64(3),zero(24),u64(1),zero(32) ntoks=2 posp=u64(0) file="t.asm" st=zero(584),u64(1),zero(408)
