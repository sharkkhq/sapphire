# Differential test spec for src/debug_info.asm:pop_frame_exp
routine pop_frame_exp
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

aux st struct
aux ebuf struct
pin_state st
compare mem st[224:232]

case noop       st=zero(224),u64(1),zero(120) ebuf=zero(96)
case is_frame   st=zero(192),u64(1),u64(@ptr:ebuf),u64(2),u64(4),u64(1),zero(120) ebuf=zero(48),u64(0),u64(9),zero(32)
case not_frame  st=zero(192),u64(1),u64(@ptr:ebuf),u64(2),u64(4),u64(1),zero(120) ebuf=zero(48),u64(0),u64(3),zero(32)
