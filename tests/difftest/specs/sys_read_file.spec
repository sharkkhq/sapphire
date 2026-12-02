# Differential test spec for src/sys.asm:read_file
routine read_file
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as kyogre
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as kyogre

arg path cstr
aux st struct
aux arena outbuf
pin_state st
compare ret1
compare ret0_cstr
case missing   path="/nonexistent_kyogre_difftest_file" st=u64(@ptr:arena),u64(@ptr:arena+16777216),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret1=0 expect ret0_cstr=""
case small_mem path="tests/difftest/specs/strlen.spec"  st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret1=0 expect ret0_cstr=""
