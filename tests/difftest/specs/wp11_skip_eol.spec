# Differential test spec for src/core.asm:skip_eol
routine skip_eol
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg toks struct
arg ntoks u64
arg posp struct
compare mem posp[0:8]
# Token(40B): +0 kind (0=EOF, 1=NEWLINE, 2=IDENT)
case to_nl toks=u64(2),zero(32),u64(1),zero(32),u64(2),zero(32) ntoks=3 posp=u64(0)
case to_eof toks=u64(2),zero(32),u64(0),zero(32) ntoks=2 posp=u64(0)
