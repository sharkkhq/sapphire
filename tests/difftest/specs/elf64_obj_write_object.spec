# Differential test spec for src/elf64_obj.asm:write_object
routine write_object
source src/elf64_obj.asm
preamble pin state @ sysv_x64:r15, aapcs64:x28
preamble import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
preamble include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
preamble include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
preamble include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info
ref_aapcs64 tests/difftest/ref/elf64_obj_a64.asm
ref_const pin state @ sysv_x64:r15, aapcs64:x28
ref_const import "tests/difftest/fixtures/wp7_sapphire_env.asm" as sapphire
ref_const include once "tests/difftest/fixtures/wp7_sys_stub.asm" as sys
ref_const include once "tests/difftest/fixtures/wp7_core_stub.asm" as core
ref_const include once "tests/difftest/fixtures/wp7_dbg_stub.asm" as debug_info

aux st struct
aux out outbuf
aux regs struct
aux syms struct
aux rels struct
aux rdata struct
aux s_text cstr
aux s_fn cstr
aux s_ext cstr
pin_state st
compare ret0
compare mem st[32:40]
compare mem out

case mini_a64_obj st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(4096),zero(40),u64(1),u64(1),u64(@ptr:regs),u64(1),u64(@ptr:syms),u64(2),zero(112) out=zero(4096) regs=u64(0),u64(@ptr:s_text),u64(1),zero(48),u64(16),u64(5),u64(@ptr:rdata),u64(4),u64(@ptr:rels),u64(1),zero(56) syms=u64(0),u64(@ptr:s_fn),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0x23),u64(4),u64(2),u64(@ptr:s_ext),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),u64(0x22),u64(0) rels=u64(0),u64(283),u64(1),u64(0) rdata=hex(c0035fd6) s_text="text" s_fn="my_fn" s_ext="ext_fn" expect ret0=1
case mini_x64_obj st=u64(0),u64(0),u64(0),u64(@ptr:out),u64(0),u64(4096),zero(40),u64(0),u64(1),u64(@ptr:regs),u64(1),u64(@ptr:syms),u64(2),zero(112) out=zero(4096) regs=u64(0),u64(@ptr:s_text),u64(1),zero(48),u64(16),u64(5),u64(@ptr:rdata),u64(4),u64(@ptr:rels),u64(1),zero(56) syms=u64(0),u64(@ptr:s_fn),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0x23),u64(4),u64(2),u64(@ptr:s_ext),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(0),u64(-1),u64(0x22),u64(0) rels=u64(0),u64(4),u64(1),u64(-4) rdata=hex(e8000000) s_text=".text" s_fn="my_fn" s_ext="ext_fn" expect ret0=1
