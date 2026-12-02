# Differential test spec for src/ieee.asm:bi_mul_add
routine bi_mul_add
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
arg mul_v u64
arg add_v u64
compare mem a
compare mem a[0:8]
case zero_add   a=zero(256)                             mul_v=10         add_v=7   expect mem:a[0:8]=hex(0700000000000000)
case simple_10  a=u64(12345),zero(248)                  mul_v=10         add_v=6   expect mem:a[0:8]=hex(40e2010000000000)
case carry_128  a=u64(0xffffffffffffffff),zero(248)     mul_v=10         add_v=9
case mul_1e9    a=u64(0x123456789abcdef0),u64(0xffffffffffffffff),zero(240) mul_v=1000000000 add_v=123456789
case mul_max    a=u64(0xffffffffffffffff),u64(0xffffffffffffffff),zero(240) mul_v=0xffffffffffffffff add_v=0xffffffffffffffff
