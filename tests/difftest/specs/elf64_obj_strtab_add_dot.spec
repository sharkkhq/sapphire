# Differential test spec for src/elf64_obj.asm:strtab_add_dot
routine strtab_add_dot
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
arg pfx cstr
arg name cstr
aux data outbuf
compare ret0
compare mem bb[8:16]
compare mem data

case dot_text  bb=u64(@ptr:data),u64(1),u64(32) pfx="."     name="text"  data=fill(32,0x00) expect ret0=1 expect mem:bb[8:16]=hex(0700000000000000)
case rela_dot  bb=u64(@ptr:data),u64(4),u64(32) pfx=".rela." name="data" data=fill(32,0x00) expect ret0=4 expect mem:bb[8:16]=hex(0f00000000000000)
case rela_raw  bb=u64(@ptr:data),u64(0),u64(32) pfx=".rela"  name=".bss" data=fill(32,0x00) expect ret0=0 expect mem:bb[8:16]=hex(0a00000000000000)
