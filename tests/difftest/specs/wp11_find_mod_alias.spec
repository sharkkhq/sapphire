# Differential test spec for src/core.asm:find_mod_alias
routine find_mod_alias
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg mid u64
arg name cstr
aux a_foo cstr
aux ma struct
aux mods struct
aux st struct
pin_state st
compare ret0
# ModAlias(24B): +0 name, +8 target, +16 next; Module(56B): +40 aliases
case hit mid=0 name="foo" a_foo="foo" ma=u64(@ptr:a_foo),u64(3),u64(0) mods=zero(40),u64(@ptr:ma),zero(8) st=zero(80),u64(@ptr:mods),u64(1),zero(904) expect ret0=3
case miss mid=0 name="bar" a_foo="foo" ma=u64(@ptr:a_foo),u64(3),u64(0) mods=zero(40),u64(@ptr:ma),zero(8) st=zero(80),u64(@ptr:mods),u64(1),zero(904) expect ret0=-1
case oob mid=5 name="foo" a_foo="foo" ma=zero(24) mods=zero(56) st=zero(80),u64(@ptr:mods),u64(1),zero(904) expect ret0=-1
