# Differential test spec for src/debug_info.asm:push_rec_range
routine push_rec_range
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

arg addr u64
arg foff u64
arg sz u64
arg reg u64
arg stmt u64
arg flg u64
aux st struct
aux rbuf outbuf
pin_state st
compare mem st[256:272]
compare mem rbuf[0:96]

case append_have addr=0x401000 foff=0x1000 sz=4 reg=0 stmt=0x500 flg=1 st=zero(248),u64(@ptr:rbuf),u64(0),u64(2),zero(80) rbuf=zero(96)
case grow_init   addr=0x402000 foff=0x2000 sz=8 reg=1 stmt=0x600 flg=2 st=zero(352) rbuf=zero(96)
