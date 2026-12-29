# Differential test spec for src/debug_info.asm:db_u64
routine db_u64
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
arg val u64
aux buf outbuf
aux st struct
aux arena outbuf
pin_state st
compare mem db[8:16]
compare mem buf[0:16]

case le_64  db=u64(@ptr:buf),u64(0),u64(16) val=0x0102030405060708 buf=zero(16) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:buf[0:16]=hex(08070605040302010000000000000000)
case le_off db=u64(@ptr:buf),u64(3),u64(16) val=0xdeadbeefcafebabe buf=zero(16) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:buf[0:16]=hex(000000bebafecaefbeadde0000000000)
