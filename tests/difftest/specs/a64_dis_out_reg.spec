# Differential test spec for src/a64_dis.asm:out_reg
routine out_reg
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

arg rnum u64
arg is64 u64
arg sp_mode u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:8]

case w0   rnum=0  is64=0 sp_mode=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case x0   rnum=0  is64=1 sp_mode=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case w15  rnum=15 is64=0 sp_mode=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case x30  rnum=30 is64=1 sp_mode=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case wzr  rnum=31 is64=0 sp_mode=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case wsp  rnum=31 is64=0 sp_mode=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case xzr  rnum=31 is64=1 sp_mode=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case sp   rnum=31 is64=1 sp_mode=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case mask rnum=63 is64=1 sp_mode=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
