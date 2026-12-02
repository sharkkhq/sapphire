# Differential test spec for src/ieee.asm:bi_mul_pow10
routine bi_mul_pow10
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
arg exp u64
compare mem a
compare mem a[0:8]
case exp0   a=u64(7),zero(248)  exp=0   expect mem:a[0:8]=hex(0700000000000000)
case exp1   a=u64(7),zero(248)  exp=1   expect mem:a[0:8]=hex(4600000000000000)
case exp9   a=u64(1),zero(248)  exp=9   expect mem:a[0:8]=hex(00ca9a3b00000000)
case exp19  a=u64(1),zero(248)  exp=19
case exp50  a=u64(314159),zero(248) exp=50
