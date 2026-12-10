# Differential test spec for src/elf64_obj.asm:bb_push_u64
routine bb_push_u64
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
arg val u64
aux data outbuf
compare mem bb[8:24]
compare mem data

case le64  bb=u64(@ptr:data),u64(0),u64(16) val=0x0102030405060708 data=fill(16,0xaa) expect mem:bb[8:24]=hex(08000000000000001000000000000000) expect mem:data=hex(0807060504030201aaaaaaaaaaaaaaaa)
case hi64  bb=u64(@ptr:data),u64(8),u64(16) val=0xdeadbeefcafebabe data=fill(16,0x00) expect mem:bb[8:24]=hex(10000000000000001000000000000000) expect mem:data=hex(0000000000000000bebafecaefbeadde)
