# Differential test spec for src/core.asm:find_mod_by_name
routine find_mod_by_name
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg name cstr
aux m0 cstr
aux m1 cstr
aux mods struct
aux st struct
pin_state st
compare ret0
case canon_fallback name="sub" m0="root" m1="sub" mods=zero(16),u64(@ptr:m0),zero(24),u64(1),zero(16),u64(@ptr:m1),zero(24),u64(0) st=zero(80),u64(@ptr:mods),u64(2),zero(104),u64(0),zero(792) expect ret0=1
case miss name="ghost" m0="root" m1="sub" mods=zero(16),u64(@ptr:m0),zero(24),u64(1),zero(16),u64(@ptr:m1),zero(24),u64(0) st=zero(80),u64(@ptr:mods),u64(2),zero(104),u64(0),zero(792) expect ret0=-1
