# Differential test spec for src/ieee.asm:bi_sub
routine bi_sub
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
arg b struct
compare mem a
compare mem a[0:8]
compare mem a[0:16]
compare mem a[0:24]
case sub_eq     a=u64(42),zero(248)            b=u64(42),zero(248)             expect mem:a[0:16]=hex(00000000000000000000000000000000)
case sub_simple a=u64(100),zero(248)           b=u64(37),zero(248)             expect mem:a[0:8]=hex(3f00000000000000)
case borrow1    a=u64(0),u64(1),zero(240)      b=u64(1),zero(248)              expect mem:a[0:16]=hex(ffffffffffffffff0000000000000000)
case borrow_ch  a=u64(0),u64(0),u64(1),zero(232) b=u64(1),zero(248)            expect mem:a[0:24]=hex(ffffffffffffffffffffffffffffffff0000000000000000)
case borrow_eq  a=u64(5),u64(5),u64(2),zero(232) b=u64(6),u64(5),u64(1),zero(232)
