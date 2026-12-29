# Differential test spec for src/debug_info.asm:push_exp
routine push_exp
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

arg kind u64
arg file u64
arg line u64
arg name u64
arg detail u64
aux st struct
aux ebuf outbuf
pin_state st
compare ret0
compare mem st[208:232]
compare mem ebuf[0:96]

case noop   kind=1 file=0x100 line=10 name=0x200 detail=7 st=zero(352) ebuf=zero(96) expect ret0=0
case push_1 kind=3 file=0x100 line=42 name=0x200 detail=9 st=zero(192),u64(1),u64(@ptr:ebuf),u64(1),u64(4),u64(0),zero(120) ebuf=zero(96) expect ret0=0
case full   kind=3 file=0x100 line=42 name=0x200 detail=9 st=zero(192),u64(1),u64(@ptr:ebuf),u64(2),u64(2),u64(1),zero(120) ebuf=zero(96) expect ret0=1
