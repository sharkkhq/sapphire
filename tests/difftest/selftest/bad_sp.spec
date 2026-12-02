routine bad_sp
source tests/difftest/selftest/bad_sp.asm

arg x u64
compare ret0

case sp_leak x=99 expect ret0=99
