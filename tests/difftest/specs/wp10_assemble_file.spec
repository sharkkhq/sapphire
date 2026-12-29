# Differential test spec for src/core_emit.asm:assemble_file
routine assemble_file
source tests/difftest/fixtures/wp10/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp10/ref_a64.asm

arg root_path cstr
aux out outbuf
aux st struct
pin_state st 2080
compare ret0
compare mem out[0:16]
compare mem st[32:40]

case raw_a64 root_path="test.asm" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(136),u64(1),zero(40),u64(0x400000),zero(272) expect ret0=1
case raw_x86 root_path="test.asm" out=zero(64) st=zero(24),u64(@ptr:out),u64(0),u64(64),zero(136),u64(0),zero(40),u64(0x400000),zero(272) expect ret0=1
