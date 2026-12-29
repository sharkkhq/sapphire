# Differential test spec for src/debug_info.asm:emit_range_row
routine emit_range_row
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

arg rdb struct
arg sbuf struct
arg rec struct
arg sec_id u64
arg smap struct
aux rbuf outbuf
aux sb outbuf
aux stmt struct
aux mods struct
aux fp cstr
aux src cstr
aux st struct
aux arena outbuf
pin_state st
compare mem rdb[8:16]
compare mem rbuf[0:56]

case elf_meta rdb=u64(@ptr:rbuf),u64(0),u64(128) sbuf=u64(@ptr:sb),u64(1),u64(64) rec=u64(0),u64(0),u64(64),u64(-1),u64(0),u64(0) sec_id=0 smap=u32(0) rbuf=zero(128) sb=zero(64) stmt=zero(112) mods=zero(32) fp="a.asm" src="nop\n" st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(384) arena=zero(65536)
case insn_row rdb=u64(@ptr:rbuf),u64(0),u64(128) sbuf=u64(@ptr:sb),u64(1),u64(64) rec=u64(0x400100),u64(0x100),u64(4),u64(0),u64(@ptr:stmt),u64(0) sec_id=1 smap=u32(7) rbuf=zero(128) sb=zero(64) stmt=u64(0),u64(@ptr:fp),u64(1),u64(0),u64(0),u64(64),u64(0),u64(4),u64(0),u64(0),u64(0),u64(2),u64(1),u64(1) mods=u64(@ptr:fp),u64(@ptr:fp),u64(@ptr:fp),u64(@ptr:src) fp="a.asm" src="  nop\n" st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(112),u64(@ptr:mods),u64(1),zero(24),u64(1),zero(224) arena=zero(65536)
