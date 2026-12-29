# Differential test spec for src/debug_info.asm:record_raw_stmt
routine record_raw_stmt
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

arg stmt struct
arg ob u64
arg oa u64
aux st struct
aux rbuf outbuf
aux vbuf outbuf
pin_state st
compare mem st[256:264]
compare mem st[280:288]
compare mem rbuf[0:32]
compare mem rbuf[40:48]
compare mem vbuf[0:32]
compare mem vbuf[40:48]

case noop   stmt=zero(112) ob=0 oa=4 st=zero(352) rbuf=zero(48) vbuf=zero(48)
case insn   stmt=u64(0),zero(72),u64(2),zero(24) ob=16 oa=20 st=zero(112),u64(0x400000),zero(72),u64(1),zero(48),u64(@ptr:rbuf),u64(0),u64(4),u64(@ptr:vbuf),u64(0),zero(64) rbuf=zero(48) vbuf=zero(48)
case resv   stmt=u64(5),zero(40),u64(0x200),zero(8),u64(128),zero(8),u64(3),zero(24) ob=0 oa=0 st=zero(112),u64(0x400000),zero(72),u64(1),zero(48),u64(@ptr:rbuf),u64(0),u64(4),u64(@ptr:vbuf),u64(0),zero(64) rbuf=zero(48) vbuf=zero(48)
