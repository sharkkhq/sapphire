# Differential test spec for src/core.asm:bind_mod_alias
routine bind_mod_alias
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg cid u64
arg name cstr
arg tid u64
aux arena outbuf
aux a_foo cstr
aux ma struct
aux mods struct
aux st struct
pin_state st
compare ret0
case add_new cid=0 name="bar" tid=2 arena=zero(256) a_foo="foo" ma=u64(@ptr:a_foo),u64(1),u64(0) mods=zero(40),u64(@ptr:ma),zero(8) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(64),u64(@ptr:mods),u64(1),zero(904) expect ret0=1
case same_target cid=0 name="foo" tid=1 arena=zero(256) a_foo="foo" ma=u64(@ptr:a_foo),u64(1),u64(0) mods=zero(40),u64(@ptr:ma),zero(8) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(64),u64(@ptr:mods),u64(1),zero(904) expect ret0=1
case conflict cid=0 name="foo" tid=9 arena=zero(256) a_foo="foo" ma=u64(@ptr:a_foo),u64(1),u64(0) mods=zero(40),u64(@ptr:ma),zero(8) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(64),u64(@ptr:mods),u64(1),zero(904) expect ret0=0
