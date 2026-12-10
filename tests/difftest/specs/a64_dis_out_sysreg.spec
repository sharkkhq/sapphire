# Differential test spec for src/a64_dis.asm:out_sysreg
routine out_sysreg
source src/a64_dis.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp18a_a64_enc_stub_pic.asm" as a64_enc
preamble include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd
ref_aapcs64 tests/difftest/ref/a64_dis_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp18a_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp18a_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp18a_a64_enc_stub.asm" as a64_enc
ref_const include once "tests/difftest/fixtures/wp18a_a64_simd_stub.asm" as a64_simd

arg enc15 u64
arg is_msr u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:32]

case dtrrx    enc15=0x1828 is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case dtrtx    enc15=0x1828 is_msr=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case nzcv     enc15=0x5a10 is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case tpidr0   enc15=0x5e82 is_msr=1 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case dbgbvr3  enc15=0x001c is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case dbgwcr15 enc15=0x007f is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case pmevc5   enc15=0x5f45 is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case pmevt12  enc15=0x5f6c is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
case generic  enc15=0x7a99 is_msr=0 st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(56) out=zero(64)
