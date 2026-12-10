# Differential test spec for src/sys.asm:strndup
routine strndup
source src/sys.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/sys_env.asm" as sapphire
ref_aapcs64 tests/difftest/ref/sys_a64.asm
ref_const import "tests/difftest/fixtures/sys_env.asm" as sapphire

arg src cstr
arg len u64
aux st struct
aux arena outbuf
pin_state st
compare ret0_cstr
case empty src="abcdef"           len=0  st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr=""
case sub3  src="Sapphire"           len=3  st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="Sap"
case wide  src="0123456789abcdef" len=15 st=u64(@ptr:arena),u64(@ptr:arena+4096),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) arena=zero(4096) expect ret0_cstr="0123456789abcde"
