# Differential test spec for src/frames.asm:buf_cstr
routine w_buf_cstr
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg dst outbuf
arg s cstr
compare ret0
compare mem dst[0:32]
case empty dst=zero(32) s="" expect ret0=0
case hello dst=zero(32) s="stp x19, x20" expect ret0=12
case one dst=zero(32) s="x" expect ret0=1
