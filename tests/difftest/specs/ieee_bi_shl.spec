# Differential test spec for src/ieee.asm:bi_shl
routine bi_shl
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
arg shift u64
compare mem a
case sh0     a=u64(0x123456789abcdef0),zero(248) shift=0
case sh1     a=u64(0x8000000000000001),zero(248) shift=1
case sh13    a=u64(0xfedcba9876543210),u64(0x1122334455667788),zero(240) shift=13
case sh64    a=u64(0xdeadbeefcafebabe),zero(248) shift=64
case sh100   a=u64(0xffffffffffffffff),u64(0x0123456789abcdef),zero(240) shift=100
case sh255   a=u64(0x55aa55aa55aa55aa),zero(248) shift=255
