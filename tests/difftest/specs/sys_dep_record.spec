# Differential test spec for src/sys.asm:dep_record
routine dep_record
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg path cstr
aux st struct
aux arena outbuf
pin_state st
# ST_DEP_LEN is offset 64..72, ST_DEP_CAP is offset 72..80
compare mem st[64:80]
case first path="src/./foo/../bar.asm" st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect mem:st[64:80]=hex(01000000000000000001000000000000)
case root  path="/a/b/../c.asm"        st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect mem:st[64:80]=hex(01000000000000000001000000000000)
