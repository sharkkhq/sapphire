# Differential test spec for src/core_emit.asm:out_pad_to
routine out_pad_to
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg col_start u64
arg target_w u64
aux out outbuf
aux st struct
pin_state st
compare mem out[0:32]
compare mem st[32:40]

case pad_spaces col_start=2 target_w=10 out=zero(32) st=zero(24),u64(@ptr:out),u64(5),u64(32),zero(464)
case exact_width col_start=2 target_w=3 out=zero(32) st=zero(24),u64(@ptr:out),u64(5),u64(32),zero(464)
case past_width col_start=0 target_w=4 out=zero(32) st=zero(24),u64(@ptr:out),u64(8),u64(32),zero(464)
