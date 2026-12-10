# Differential test spec for src/sys.asm:out_cstr
routine out_cstr
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg s cstr
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:16]
case empty  s=""           st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0000000000000000)
case sapphire s="Sapphire!"    st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0900000000000000)
