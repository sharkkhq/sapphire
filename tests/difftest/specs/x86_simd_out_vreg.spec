# Differential test spec for src/x86_simd.asm:out_vreg
routine out_vreg
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg is_ymm u64
arg idx u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:16]

case xmm0  is_ymm=0 idx=0  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case xmm15 is_ymm=0 idx=15 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case ymm0  is_ymm=1 idx=0  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
case ymm14 is_ymm=1 idx=14 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(96) out=zero(16)
