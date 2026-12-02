# Differential test spec for src/x86_x87.asm:emit_fixed_x87
routine emit_fixed_x87
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg es outbuf
arg best outbuf
arg packed u64
arg oplen u64
compare ret0
compare ret1
compare mem es[0:64]
compare mem best[0:64]

case wait_1b   es=zero(64) best=zero(64) packed=0x9b     oplen=1 expect ret0=1
case fnop_2b   es=zero(64) best=zero(64) packed=0xd0d9   oplen=2 expect ret0=1
case finit_3b  es=zero(64) best=zero(64) packed=0xe3db9b oplen=3 expect ret0=1
