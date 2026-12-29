# Differential test spec for src/debug_info.asm:map_path
routine map_path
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

arg p cstr
aux st struct
aux old_arr struct
aux new_arr struct
aux old0 cstr
aux new0 cstr
aux old1 cstr
aux new1 cstr
pin_state st
compare ret0_cstr

case no_maps   p="/a/b.asm" st=zero(352) old_arr=zero(16) new_arr=zero(16) old0="" new0="" old1="" new1=""
case hit_pfx   p="/home/dev/x.asm" st=zero(328),u64(@ptr:old_arr),u64(@ptr:new_arr),u64(1) old_arr=u64(@ptr:old0),u64(0) new_arr=u64(@ptr:new0),u64(0) old0="/home/dev" new0="/src" old1="" new1=""
case hit_empty p="/home/dev/x.asm" st=zero(328),u64(@ptr:old_arr),u64(@ptr:new_arr),u64(1) old_arr=u64(@ptr:old0),u64(0) new_arr=u64(@ptr:new0),u64(0) old0="/home/dev" new0="" old1="" new1=""
case hit_slash p="/a/b/c.asm"      st=zero(328),u64(@ptr:old_arr),u64(@ptr:new_arr),u64(1) old_arr=u64(@ptr:old0),u64(0) new_arr=u64(@ptr:new0),u64(0) old0="/a/b/" new0="/v/" old1="" new1=""
case exact_dot p="/a/b"            st=zero(328),u64(@ptr:old_arr),u64(@ptr:new_arr),u64(1) old_arr=u64(@ptr:old0),u64(0) new_arr=u64(@ptr:new0),u64(0) old0="/a/b" new0="" old1="" new1=""
case last_wins p="/a/b/c.asm"      st=zero(328),u64(@ptr:old_arr),u64(@ptr:new_arr),u64(2) old_arr=u64(@ptr:old0),u64(@ptr:old1) new_arr=u64(@ptr:new0),u64(@ptr:new1) old0="/a" new0="/first" old1="/a/b" new1="/second"
