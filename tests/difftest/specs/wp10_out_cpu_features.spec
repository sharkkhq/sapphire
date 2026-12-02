# Differential test spec for src/core_emit.asm:out_cpu_features
routine out_cpu_features
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg mask u64
aux out outbuf
aux st struct
pin_state st
compare mem out[0:64]
compare mem st[32:40]

# st: +24 ST_OUT_BUF, +32 ST_OUT_LEN=0, +40 ST_OUT_CAP=64
case none mask=0 out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case asimd mask=1 out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case x86_mix mask=50 out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case all_bits mask=127 out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
