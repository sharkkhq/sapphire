# Differential test spec for src/elf64_obj.asm:meta_to_info
routine meta_to_info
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

arg meta u64
arg force_local u64
compare ret0
compare ret1

case local_notype   meta=0x00 force_local=0 expect ret0=0x00 expect ret1=0
case global_func    meta=0x23 force_local=0 expect ret0=0x12 expect ret1=0
case weak_obj_hid   meta=0x1d force_local=0 expect ret0=0x21 expect ret1=2
case force_loc_func meta=0x2b force_local=1 expect ret0=0x02 expect ret1=0
