# Differential test spec for src/ieee.asm:bi_shl1
routine bi_shl1
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg a struct
compare mem a
compare mem a[0:8]
compare mem a[0:16]
compare mem a[0:24]
case zero      a=zero(256)                             expect mem:a=zero(256)
case one       a=u64(1),zero(248)                      expect mem:a[0:8]=hex(0200000000000000)
case carry_w0  a=u64(0x8000000000000000),zero(248)     expect mem:a[0:16]=hex(00000000000000000100000000000000)
case carry_all a=fill(16,0xff),zero(240)               expect mem:a[0:24]=hex(feffffffffffffffffffffffffffffff0100000000000000)
