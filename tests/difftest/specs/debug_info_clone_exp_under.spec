# Differential test spec for src/debug_info.asm:clone_exp_under
routine clone_exp_under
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

arg orig u64
arg par u64
aux st struct
aux ebuf struct
pin_state st
compare ret0
compare mem st[208:216]
compare mem ebuf[0:240]

case noop      orig=1 par=2 st=zero(352) ebuf=zero(240) expect ret0=0
case zero_orig orig=0 par=5 st=zero(192),u64(1),u64(@ptr:ebuf),u64(3),u64(5),zero(128) ebuf=zero(240) expect ret0=5
case chain_2   orig=2 par=1 st=zero(192),u64(1),u64(@ptr:ebuf),u64(3),u64(5),zero(128) ebuf=zero(48),u64(0),u64(1),u64(0x10),u64(10),u64(0x20),u64(1),u64(1),u64(3),u64(0x30),u64(20),u64(0x40),u64(2),zero(96) expect ret0=4
