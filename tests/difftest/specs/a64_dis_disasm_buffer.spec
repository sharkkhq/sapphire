# Differential test spec for src/a64_dis.asm:disasm_buffer
routine disasm_buffer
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

arg code struct
arg len u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:256]

# Default hex+asm mode (org=0, dis_src=0): nop, ret, + 2 trailing bytes
case hex_tail  code=hex(1f2003d5c0035fd6abef) len=10 st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(0),u64(0)       out=zero(256)
# Default hex+asm mode (org=0x400000, dis_src=0)
case hex_org   code=hex(1f2003d5c0035fd6)     len=8  st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(0x400000),u64(0) out=zero(256)
# Source mode (org=0, dis_src=1) + 1 trailing byte
case src_tail  code=hex(1f2003d5c0035fd6ff)   len=9  st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(0),u64(1)       out=zero(256)
# Source mode (org=0x1000, dis_src=1)
case src_org   code=hex(1f2003d5c0035fd6)     len=8  st=zero(24),u64(@ptr:out),u64(0),u64(256),zero(40),u64(0x1000),u64(1)  out=zero(256)
