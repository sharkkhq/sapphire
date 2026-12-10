# Differential test spec for src/sys.asm:out_push_byte
routine out_push_byte
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg val u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:8]
case b0  val=0x00             st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0100000000000000) expect mem:out[0:8]=hex(0000000000000000)
case b42 val=0x42             st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0100000000000000) expect mem:out[0:8]=hex(4200000000000000)
case bff val=0xdeadbeef0000ff st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0100000000000000) expect mem:out[0:8]=hex(ff00000000000000)
