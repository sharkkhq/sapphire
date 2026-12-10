# Differential test spec for src/core_emit.asm:out_dep_escaped
routine out_dep_escaped
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg path cstr
aux out outbuf
aux st struct
pin_state st
compare mem out[0:64]
compare mem st[32:40]

case plain path="src/sapphire.asm" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case spaces path="my dir/a b.asm" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case hash_dollar path="a#b$c.asm" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
case empty path="" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(464)
