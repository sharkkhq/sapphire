# Differential test spec for src/debug_info.asm:db_align8
routine db_align8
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
aux buf outbuf
aux st struct
aux arena outbuf
pin_state st
compare mem db[8:16]
compare mem buf[0:8]

case already_8 db=u64(@ptr:buf),u64(8),u64(16) buf=zero(16) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:16]=hex(0800000000000000)
case from_3    db=u64(@ptr:buf),u64(3),u64(16) buf=hex(aabbcc11223344556677889900000000) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:16]=hex(0800000000000000) expect mem:buf[0:8]=hex(aabbcc0000000000)
case from_7    db=u64(@ptr:buf),u64(7),u64(16) buf=hex(11223344556677ff0000000000000000) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect mem:db[8:16]=hex(0800000000000000) expect mem:buf[0:8]=hex(1122334455667700)
