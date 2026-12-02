# Differential test spec for src/frames.asm:buf_hex
routine w_buf_hex
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg dst outbuf
arg v u64
compare ret0
compare mem dst[0:32]
case zero dst=zero(32) v=0 expect ret0=3
case one dst=zero(32) v=1 expect ret0=3
case hex_a dst=zero(32) v=10 expect ret0=3
case hex_ff dst=zero(32) v=255 expect ret0=4
case deadbeef dst=zero(32) v=0xdeadbeef expect ret0=10
case max_u64 dst=zero(32) v=0xffffffffffffffff expect ret0=18
