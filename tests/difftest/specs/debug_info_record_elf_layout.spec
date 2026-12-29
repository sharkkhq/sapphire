# Differential test spec for src/debug_info.asm:record_elf_layout
routine record_elf_layout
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

arg ela struct
aux st struct
aux arena outbuf
aux secs struct
pin_state st
compare mem arena[64:80]

case noop   ela=zero(56) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(336) arena=zero(4096) secs=zero(288)
case rela_2 ela=u64(@ptr:secs),u64(3),u64(0),u64(1),u64(0),u64(0x100),u64(0x200) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(176),u64(1),zero(152) arena=zero(4096) secs=zero(96),zero(8),u64(1),zero(80),zero(8),u64(4),zero(24),u64(72),zero(8),u64(1),zero(32) expect mem:arena[64:80]=hex(00000000030000000000000000000000)
