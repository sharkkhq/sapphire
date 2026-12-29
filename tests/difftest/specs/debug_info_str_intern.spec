# Differential test spec for src/debug_info.asm:str_intern
routine str_intern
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

arg sbuf struct
arg s cstr
aux buf struct
aux st struct
aux arena outbuf
pin_state st
compare ret0
compare mem sbuf[8:16]
compare mem buf[0:32]

case empty   sbuf=u64(@ptr:buf),u64(1),u64(64) s=""      buf=zero(64) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=0
case add_new sbuf=u64(@ptr:buf),u64(1),u64(64) s="foo"   buf=zero(64) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=1
case dedup   sbuf=u64(@ptr:buf),u64(9),u64(64) s="bar"   buf=hex(00),"foo",hex(00),"bar",hex(00),zero(55) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=5
case add_2nd sbuf=u64(@ptr:buf),u64(5),u64(64) s="baz"   buf=hex(00),"foo",hex(00),zero(59) st=u64(@ptr:arena),u64(@ptr:arena+65536),zero(336) arena=zero(65536) expect ret0=5
