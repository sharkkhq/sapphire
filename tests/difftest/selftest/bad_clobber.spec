routine bad_clobber
source tests/difftest/selftest/bad_clobber.asm

arg x u64
compare ret0

case clobber_s0 x=7 expect ret0=7
