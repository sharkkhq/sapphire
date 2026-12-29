# Differential test spec for src/debug_info.asm:db_ensure
routine db_ensure
source src/debug_info.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
preamble import "tests/difftest/fixtures/wp8_frames_consts.asm" as frames
preamble import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
preamble import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
preamble import "std/gpu/shader_ir.hydro" as shir
preamble include once "tests/difftest/fixtures/wp8_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp8_core_stub.asm" as core
ref_aapcs64 tests/difftest/ref/debug_info_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp8_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp8_frames_ref.asm" as frames
ref_const import "tests/difftest/fixtures/wp8_elf_consts.asm" as elf64_obj
ref_const import "tests/difftest/fixtures/wp8_shdr_consts.asm" as shdr
ref_const import "std/gpu/shader_ir.hydro" as shir
ref_const include once "tests/difftest/fixtures/wp8_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp8_core_stub.asm" as core

arg db struct
arg add u64
aux buf struct
aux st struct
aux arena outbuf
pin_state st
compare mem db[8:24]
compare mem arena[0:8]

case no_grow db=u64(@ptr:buf),u64(4),u64(16) add=8  buf="ABCD",zero(12) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:24]=hex(04000000000000001000000000000000)
case grow_2x db=u64(@ptr:buf),u64(4),u64(8)  add=6  buf="ABCD",zero(4)  st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:24]=hex(04000000000000001000000000000000) expect mem:arena[0:8]=hex(4142434400000000)
case grow_4x db=u64(@ptr:buf),u64(3),u64(4)  add=10 buf="XYZ",zero(1)   st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:24]=hex(03000000000000001000000000000000) expect mem:arena[0:8]=hex(58595a0000000000)
