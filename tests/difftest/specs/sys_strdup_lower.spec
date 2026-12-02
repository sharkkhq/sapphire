# Differential test spec for src/sys.asm:strdup_lower
routine strdup_lower
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as kyogre
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as kyogre

arg src cstr
aux st struct
aux arena outbuf
pin_state st
compare ret0_cstr
case empty src=""          st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr=""
case mixed src="KyOgRe_64" st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="kyogre_64"
