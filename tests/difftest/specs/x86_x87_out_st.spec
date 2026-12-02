# Differential test spec for src/x86_x87.asm:out_st
routine out_st
source tests/difftest/fixtures/wp15_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp15_ref_a64.asm

arg idx u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:16]

case st0  idx=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case st1  idx=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case st5  idx=5 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case st7  idx=7 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
