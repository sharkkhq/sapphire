# Differential test spec for src/frames.asm:buf_u64
routine w_buf_u64
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg dst outbuf
arg v u64
compare ret0
compare mem dst[0:32]
case zero dst=zero(32) v=0 expect ret0=1
case one dst=zero(32) v=1 expect ret0=1
case nine dst=zero(32) v=9 expect ret0=1
case ten dst=zero(32) v=10 expect ret0=2
case fortytwo dst=zero(32) v=42 expect ret0=2
case big dst=zero(32) v=1234567890123456789 expect ret0=19
case max_u64 dst=zero(32) v=18446744073709551615 expect ret0=20
