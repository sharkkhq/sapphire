# Differential test spec for src/debug_info.asm:record_obj_stmt
routine record_obj_stmt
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

arg reg_idx u64
arg stmt struct
arg ob u64
arg oa u64
aux st struct
aux regs struct
aux rbuf outbuf
aux vbuf outbuf
pin_state st
compare mem st[256:264]
compare mem st[280:288]
compare mem rbuf[0:32]
compare mem rbuf[40:48]
compare mem vbuf[0:32]
compare mem vbuf[40:48]

case noop        reg_idx=0 stmt=zero(112) ob=0 oa=4 st=zero(352) regs=zero(160) rbuf=zero(48) vbuf=zero(48)
case normal_insn reg_idx=0 stmt=u64(0),zero(104) ob=8 oa=16 st=zero(144),u64(@ptr:regs),u64(2),zero(32),u64(1),zero(48),u64(@ptr:rbuf),u64(0),u64(4),u64(@ptr:vbuf),u64(0),zero(64) regs=zero(80),zero(48),u64(8),zero(24) rbuf=zero(48) vbuf=zero(48)
case nobits_insn reg_idx=1 stmt=u64(0),zero(104) ob=8 oa=24 st=zero(144),u64(@ptr:regs),u64(2),zero(32),u64(1),zero(48),u64(@ptr:rbuf),u64(0),u64(4),u64(@ptr:vbuf),u64(0),zero(64) regs=zero(80),zero(48),u64(8),zero(24) rbuf=zero(48) vbuf=zero(48)
case nobits_resv reg_idx=1 stmt=u64(5),zero(40),u64(0x40),zero(8),u64(32),zero(40) ob=0 oa=0 st=zero(144),u64(@ptr:regs),u64(2),zero(32),u64(1),zero(48),u64(@ptr:rbuf),u64(0),u64(4),u64(@ptr:vbuf),u64(0),zero(64) regs=zero(80),zero(48),u64(8),zero(24) rbuf=zero(48) vbuf=zero(48)
