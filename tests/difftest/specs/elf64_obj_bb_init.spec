# Differential test spec for src/elf64_obj.asm:bb_init
routine bb_init
source src/elf64_obj.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info
ref_aapcs64 tests/difftest/ref/elf64_obj_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info

arg bb struct
arg cap u64
aux st struct
aux arena outbuf
pin_state st
compare mem bb[8:24]

case cap_16  bb=zero(24) cap=16  st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(232) arena=zero(4096) expect mem:bb[8:24]=hex(00000000000000001000000000000000)
case cap_256 bb=zero(24) cap=256 st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(232) arena=zero(4096) expect mem:bb[8:24]=hex(00000000000000000001000000000000)
