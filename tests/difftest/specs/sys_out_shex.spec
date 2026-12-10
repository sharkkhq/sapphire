# Differential test spec for src/sys.asm:out_shex
routine out_shex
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
compare mem out[0:24]
case zero    val=0                  st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0300000000000000)
case pos     val=0x2a               st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0400000000000000)
case neg     val=-16                st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0500000000000000)
case i64_min val=0x8000000000000000 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(1300000000000000)
