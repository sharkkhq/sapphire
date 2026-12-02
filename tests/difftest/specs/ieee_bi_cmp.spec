# Differential test spec for src/ieee.asm:bi_cmp
routine bi_cmp
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
arg b struct
compare ret0
case eq_zero   a=zero(256)                     b=zero(256)                     expect ret0=0
case eq_val    a=u64(123),u64(456),zero(240)   b=u64(123),u64(456),zero(240)   expect ret0=0
case lt_low    a=u64(5),zero(248)              b=u64(6),zero(248)              expect ret0=-1
case gt_low    a=u64(0xffffffffffffffff),zero(248) b=u64(0x7fffffffffffffff),zero(248) expect ret0=1
case lt_high   a=u64(999),u64(1),zero(240)     b=u64(0),u64(2),zero(240)       expect ret0=-1
case gt_top    a=zero(248),u64(1)              b=fill(248,0xff),u64(0)         expect ret0=1
