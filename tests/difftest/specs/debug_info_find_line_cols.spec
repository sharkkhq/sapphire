# Differential test spec for src/debug_info.asm:find_line_cols
routine find_line_cols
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

arg fid u64
arg line u64
arg skip u64
aux st struct
aux mods struct
aux src cstr
pin_state st
compare ret0
compare ret1

case bad_fid    fid=5 line=1 skip=0 st=zero(128),u64(@ptr:mods),u64(1),zero(208) mods=zero(24),u64(@ptr:src) src="  nop // c\n" expect ret0=0 expect ret1=0
case line1_trim fid=0 line=1 skip=0 st=zero(128),u64(@ptr:mods),u64(1),zero(208) mods=zero(24),u64(@ptr:src) src="  mov x0, 1 // hi\nfoo: ret\n" expect ret0=3 expect ret1=11
case line2_lbl  fid=0 line=2 skip=1 st=zero(128),u64(@ptr:mods),u64(1),zero(208) mods=zero(24),u64(@ptr:src) src="  mov x0, 1 // hi\nfoo: ret\n" expect ret0=6 expect ret1=8
case line2_keep fid=0 line=2 skip=0 st=zero(128),u64(@ptr:mods),u64(1),zero(208) mods=zero(24),u64(@ptr:src) src="  mov x0, 1 // hi\nfoo: ret\n" expect ret0=1 expect ret1=8
case quoted_sl  fid=0 line=1 skip=0 st=zero(128),u64(@ptr:mods),u64(1),zero(208) mods=zero(24),u64(@ptr:src) src="  byte \"a//b\" // c\n" expect ret0=3 expect ret1=13
