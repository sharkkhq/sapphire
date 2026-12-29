# Differential test spec for src/debug_info.asm:build_gpu_tables
routine build_gpu_tables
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
ref_entry ref_build_gpu_tables
ref_wrap tests/difftest/fixtures/ref_debug_info_adapter.asm

arg sbuf struct
arg shbuf struct
arg shrbuf struct
arg shrgbuf struct
arg out_cnts outbuf
aux sb outbuf
aux b1 outbuf
aux b2 outbuf
aux b3 outbuf
aux st struct
aux sharr struct
aux sd struct
aux prov struct
aux precs struct
aux pregs struct
aux oplines struct
aux mods struct
aux modname cstr
aux shname cstr
aux src cstr
pin_state st
compare mem out_cnts[0:24]
compare mem b1[0:80]
compare mem b2[0:96]
compare mem b3[0:32]

case one_shader sbuf=u64(@ptr:sb),u64(1),u64(256) shbuf=u64(@ptr:b1),u64(0),u64(256) shrbuf=u64(@ptr:b2),u64(0),u64(256) shrgbuf=u64(@ptr:b3),u64(0),u64(256) out_cnts=zero(24) sb=zero(256) b1=zero(256) b2=zero(256) b3=zero(256) st=zero(128),u64(@ptr:mods),u64(1),zero(160),u64(@ptr:sharr),u64(1),u64(4),zero(24) sharr=u64(0x10),u64(@ptr:sd),u64(2),u64(@ptr:prov),u64(@ptr:modname),u64(10),u64(0),u64(64),u64(1),u64(4),u64(2),u64(64),u64(1),u64(1),u64(0),u64(5) sd=u64(0),u64(@ptr:shname),u64(64),u64(1),u64(1),u32(1),u32(0),u64(0),u64(1),u64(@ptr:modname),u64(1),u64(0),u64(@ptr:oplines),u64(0),u64(0),zero(16) prov=u64(@ptr:precs),u64(2),u64(4),u64(@ptr:pregs),u64(1),u64(4) precs=u32(0),u32(4),u32(0),u32(0),u32(4),u32(4),u32(0xffffffff),u32(1) pregs=u32(0),u32(8),u16(0xffff),hex(0100),u32(3) oplines=u32(1) mods=u64(@ptr:modname),u64(@ptr:modname),u64(@ptr:modname),u64(@ptr:src) modname="main" shname="cs0" src="  v0 = fadd v1, v2\n"
