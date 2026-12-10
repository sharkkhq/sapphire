# Differential test spec for src/elf64_obj.asm:bb_push_u16
routine bb_push_u16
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

case le16  bb=u64(@ptr:data),u64(0),u64(8) val=0x1234 data=fill(8,0xaa) expect mem:bb[8:24]=hex(02000000000000000800000000000000) expect mem:data=hex(3412aaaaaaaaaaaa)
case mid16 bb=u64(@ptr:data),u64(3),u64(8) val=0xffffbeef data=fill(8,0x00) expect mem:bb[8:24]=hex(05000000000000000800000000000000) expect mem:data=hex(000000efbe000000)
case end16 bb=u64(@ptr:data),u64(6),u64(8) val=0x00ff data=fill(8,0x55) expect mem:bb[8:24]=hex(08000000000000000800000000000000) expect mem:data=hex(555555555555ff00)
