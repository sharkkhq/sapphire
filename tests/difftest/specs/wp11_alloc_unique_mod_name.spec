# Differential test spec for src/core.asm:alloc_unique_mod_name
routine w_alloc_unique_mod_name
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg pref cstr
arg path cstr
arg out outbuf
aux arena outbuf
aux m0 cstr
aux mods struct
aux st struct
pin_state st
compare ret0
compare mem out[0:32]
case unused pref="foo" path="a/foo.asm" out=zero(32) arena=zero(512) m0="root" mods=zero(16),u64(@ptr:m0),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+512),u64(1),zero(56),u64(@ptr:mods),u64(1),zero(904) expect ret0=3
case disambig_stem pref="root" path="dir/alt.asm" out=zero(32) arena=zero(512) m0="root" mods=zero(16),u64(@ptr:m0),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+512),u64(1),zero(56),u64(@ptr:mods),u64(1),zero(904) expect ret0=3
case disambig_num pref="root" path="dir/root.asm" out=zero(32) arena=zero(512) m0="root" mods=zero(16),u64(@ptr:m0),zero(32) st=u64(@ptr:arena),u64(@ptr:arena+512),u64(1),zero(56),u64(@ptr:mods),u64(1),zero(904) expect ret0=6
