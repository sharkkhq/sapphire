# Differential test spec for src/sys.asm:out_hex_pad
routine out_hex_pad
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg val u64
arg width u64
aux st struct
aux out outbuf
pin_state st
compare mem st[32:40]
compare mem out[0:24]
case w0  val=0x1234            width=0  st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0000000000000000)
case w4  val=0x2a              width=4  st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0400000000000000)
case w16 val=0x0123456789abcdef width=16 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(1000000000000000)
