# Differential test spec for src/elf64_obj.asm:push_sym (parameter record)
routine push_sym
source src/elf64_obj.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info
ref_aapcs64 tests/difftest/ref/elf64_obj_a64.asm
ref_entry ref_push_sym
ref_wrap tests/difftest/fixtures/ref_elf64_obj_adapter.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info

arg bb struct
arg psa struct
aux data outbuf
compare mem bb[8:16]
compare mem data

case undef_sym  bb=u64(@ptr:data),u64(0),u64(48)  psa=u64(0),u64(0),u64(0),u64(0),u64(0),u64(0) data=fill(48,0xaa) expect mem:bb[8:16]=hex(1800000000000000)
case func_sym   bb=u64(@ptr:data),u64(24),u64(48) psa=u64(7),u64(0x12),u64(2),u64(1),u64(0x1040),u64(0x28) data=fill(48,0x00) expect mem:bb[8:16]=hex(3000000000000000)
