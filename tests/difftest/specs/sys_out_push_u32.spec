# Differential test spec for src/sys.asm:out_push_u32
routine out_push_u32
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
case v1 val=0x12345678 st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0400000000000000) expect mem:out[0:8]=hex(7856341200000000)
case v2 val=0xdeadbeef st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(64),u64(0),u64(0),u64(0),u64(0),u64(0) out=zero(64) expect mem:st[32:40]=hex(0400000000000000) expect mem:out[0:8]=hex(efbeadde00000000)
