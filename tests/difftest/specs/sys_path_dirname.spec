# Differential test spec for src/sys.asm:path_dirname
routine path_dirname
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg path cstr
aux st struct
aux arena outbuf
pin_state st
compare ret0_cstr
case bare   path="foo.asm"       st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="."
case root   path="/foo.asm"      st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="/"
case nested path="src/a/b.asm"   st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="src/a"
