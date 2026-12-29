# Differential test spec for src/debug_info.asm:emit_dir_entry
routine emit_dir_entry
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
arg kind u64
arg off u64
arg sz u64
arg cnt u64
arg esz u64
aux buf outbuf
aux st struct
aux arena outbuf
pin_state st
compare ret0
compare mem db[8:16]
compare mem buf[0:32]

case strings_unaligned db=u64(@ptr:buf),u64(0),u64(64) kind=1 off=272 sz=13 cnt=13 esz=0  buf=zero(64) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=288
case files_aligned     db=u64(@ptr:buf),u64(0),u64(64) kind=2 off=288 sz=96 cnt=2  esz=48 buf=zero(64) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=384
