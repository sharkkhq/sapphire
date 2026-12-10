# Differential test spec for src/a64_dis.asm:out_cond
routine out_cond
source src/a64_dis.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_dis_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd

arg cond u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:8]

case eq   cond=0  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case ne   cond=1  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case hi   cond=8  st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case lt   cond=11 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case al   cond=14 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case nv   cond=15 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case mask cond=31 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
