# Differential test spec for src/x86_simd.asm:out_mm
routine out_mm
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg idx u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:16]

case mm0   idx=0  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case mm3   idx=3  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case mm7   idx=7  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case mm_w  idx=13 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
