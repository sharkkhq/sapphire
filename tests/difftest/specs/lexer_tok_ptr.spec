# Differential test spec for src/lexer.asm:tok_ptr
routine tok_ptr
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg toks u64
arg idx u64
compare ret0
case idx0    toks=0x10000 idx=0     expect ret0=0x10000
case idx1    toks=0x10000 idx=1     expect ret0=0x10028
case idx10   toks=0x20000 idx=10    expect ret0=0x20190
case idx1000 toks=0x50000 idx=1000  expect ret0=0x59c40
