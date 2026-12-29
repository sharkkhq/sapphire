# Differential test spec for src/debug_info.asm:fmt_priv_label
routine fmt_priv_label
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
ref_entry ref_fmt_priv_label
ref_wrap tests/difftest/fixtures/ref_debug_info_adapter.asm

arg dst outbuf
arg id u64
compare mem dst[0:16]

case id_0     dst=zero(16) id=0     expect mem:dst[0:16]=hex(2e4c3000000000000000000000000000)
case id_42    dst=zero(16) id=42    expect mem:dst[0:16]=hex(2e4c3432000000000000000000000000)
case id_99999 dst=zero(16) id=99999 expect mem:dst[0:16]=hex(2e4c3939393939000000000000000000)
