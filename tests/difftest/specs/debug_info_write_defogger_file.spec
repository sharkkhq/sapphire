# Differential test spec for src/debug_info.asm:write_defogger_file
routine write_defogger_file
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
aux outbuf struct
aux mods struct
aux syms struct
aux rngs struct
aux stmt struct
aux fp cstr
aux mname cstr
aux sname cstr
aux src cstr
aux kpath cstr
pin_state st
compare ret0
compare mem st[32:40]
compare mem outbuf[0:640]

case minimal_raw st=u64(0),u64(0),u64(0),u64(@ptr:outbuf),u64(4),u64(4096),zero(40),u64(1),u64(1),u64(0),u64(0x400000),u64(0),u64(@ptr:mods),u64(1),u64(0),u64(0),u64(@ptr:syms),u64(2),u64(0),u64(0),u64(@ptr:kpath),zero(48),u64(@ptr:rngs),u64(1),u64(4),zero(128) outbuf=hex(909090c3),zero(4092) mods=u64(@ptr:fp),u64(@ptr:fp),u64(@ptr:mname),u64(@ptr:src) syms=u64(0x400000),u64(1),u64(@ptr:fp),u64(0),u64(1),u64(0),u64(@ptr:sname),u64(0),u64(-1),u64(-1),u64(4),u64(0x400002),u64(1),u64(@ptr:fp),u64(4),u64(2),u64(0),u64(0),u64(0),u64(0),u64(-1),u64(0) rngs=u64(0x400000),u64(0),u64(4),u64(-1),u64(@ptr:stmt),u64(0) stmt=u64(0),u64(@ptr:fp),u64(1),u64(0),u64(0),u64(64),u64(0),u64(4),u64(0),u64(0),u64(-1),u64(0),u64(0),u64(0) fp="t.asm" mname="t" sname="main" src="main: nop\n.L1: ret\n" kpath="out.defogger" expect ret0=0
