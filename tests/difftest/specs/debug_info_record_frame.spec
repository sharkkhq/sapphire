# Differential test spec for src/debug_info.asm:record_frame
routine record_frame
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

arg fr struct
arg mod_id u64
arg scope u64
arg file_p u64
arg line u64
aux st struct
aux fbuf outbuf
pin_state st
compare mem st[240:248]
compare mem fbuf[0:88]

case noop   fr=zero(184) mod_id=1 scope=2 file_p=0x10 line=5 st=zero(352) fbuf=zero(88)
case active fr=u64(1),u64(7),u64(0),u64(10),u64(3),u64(2),u64(0),u64(32),u64(16),u64(0),u64(24),u64(0),u64(64),u64(0),u64(16),hex(030c1e),zero(29),hex(0809),zero(30) mod_id=1 scope=4 file_p=0x99 line=55 st=zero(192),u64(1),zero(32),u64(@ptr:fbuf),u64(0),zero(104) fbuf=zero(88)
