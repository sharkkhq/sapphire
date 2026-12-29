# Differential test spec for src/debug_info.asm:resolve_file_id
routine resolve_file_id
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

arg fp cstr
aux st struct
aux mods struct
aux p0 cstr
aux p1 cstr
pin_state st
compare ret0

case hit_str  fp="b.asm" st=zero(128),u64(@ptr:mods),u64(2),zero(208) mods=u64(@ptr:p0),zero(24),u64(@ptr:p1),zero(24) p0="a.asm" p1="b.asm" expect ret0=1
case miss_str fp="c.asm" st=zero(128),u64(@ptr:mods),u64(2),zero(208) mods=u64(@ptr:p0),zero(24),u64(@ptr:p1),zero(24) p0="a.asm" p1="b.asm" expect ret0=0xffffffff
