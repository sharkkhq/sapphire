# Differential test spec for src/core.asm:find_mod_in_scope
routine find_mod_in_scope
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg cmod u64
arg name cstr
aux m0 cstr
aux m1 cstr
aux mods struct
aux st struct
pin_state st
compare ret0
# Module(56B): +16 name, +40 aliases, +48 flags (MODF_UNIT=1)
case self_name cmod=0 name="root" m0="root" m1="sub" mods=zero(16),u64(@ptr:m0),zero(24),u64(1),zero(16),u64(@ptr:m1),zero(24),u64(1) st=zero(80),u64(@ptr:mods),u64(2),zero(904) expect ret0=0
case unit_sibling cmod=0 name="sub" m0="root" m1="sub" mods=zero(16),u64(@ptr:m0),zero(24),u64(1),zero(16),u64(@ptr:m1),zero(24),u64(1) st=zero(80),u64(@ptr:mods),u64(2),zero(904) expect ret0=1
case imported_isolated cmod=1 name="root" m0="root" m1="sub" mods=zero(16),u64(@ptr:m0),zero(24),u64(1),zero(16),u64(@ptr:m1),zero(24),u64(0) st=zero(80),u64(@ptr:mods),u64(2),zero(904) expect ret0=-1
