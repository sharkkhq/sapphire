# Differential test spec for src/shader.asm:find_decl
routine find_decl
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg mod_idx u64
arg name cstr
aux n0 cstr
aux n1 cstr
aux decls struct
aux st struct
pin_state st
compare ret0

case hit0 mod_idx=0 name="foo" n0="foo" n1="bar" decls=u64(0),u64(@ptr:n0),zero(112),u64(1),u64(@ptr:n1),zero(112) st=zero(512),u64(@ptr:decls),u64(2),u64(2),zero(104) expect ret0=0
case hit1 mod_idx=1 name="bar" n0="foo" n1="bar" decls=u64(0),u64(@ptr:n0),zero(112),u64(1),u64(@ptr:n1),zero(112) st=zero(512),u64(@ptr:decls),u64(2),u64(2),zero(104) expect ret0=1
case wrong_mod mod_idx=1 name="foo" n0="foo" n1="bar" decls=u64(0),u64(@ptr:n0),zero(112),u64(1),u64(@ptr:n1),zero(112) st=zero(512),u64(@ptr:decls),u64(2),u64(2),zero(104) expect ret0=-1
case missing mod_idx=0 name="baz" n0="foo" n1="bar" decls=u64(0),u64(@ptr:n0),zero(112),u64(1),u64(@ptr:n1),zero(112) st=zero(512),u64(@ptr:decls),u64(2),u64(2),zero(104) expect ret0=-1
case empty mod_idx=0 name="foo" n0="foo" n1="bar" decls=zero(256) st=zero(512),u64(@ptr:decls),u64(0),u64(2),zero(104) expect ret0=-1
