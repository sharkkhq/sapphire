# Differential test spec for src/debug_info.asm:record_shader_emit
routine record_shader_emit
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
ref_entry ref_record_shader_emit
ref_wrap tests/difftest/fixtures/ref_debug_info_adapter.asm

arg sea struct
aux meta struct
aux st struct
aux sharr outbuf
pin_state st
compare mem st[312:320]
compare mem sharr[0:128]

case noop   sea=zero(64) meta=zero(96) st=zero(352) sharr=zero(128)
case active sea=u64(0x111),u64(0x222),u64(2),u64(@ptr:meta),u64(0x444),u64(0x555),u64(42),u64(7) meta=u64(128),u64(16),u64(8),u64(4),u64(0),u64(0),u64(12),u64(2),u64(64),u64(1),u64(1),u64(3) st=zero(192),u64(1),zero(104),u64(@ptr:sharr),u64(0),u64(4),zero(24) sharr=zero(128)
