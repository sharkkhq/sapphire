# Differential test spec for src/shader.asm:find_alias
routine find_alias
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg arr struct
arg n u64
arg name cstr
arg kind u64
aux s0 cstr
aux s1 cstr
aux s2 cstr
compare ret0

case hit_vreg s0="px" s1="fb" s2="w" arr=u64(@ptr:s0),u64(0),u64(7),u64(@ptr:s1),u64(1),u64(2),u64(@ptr:s2),u64(2),u64(5) n=3 name="px" kind=0 expect ret0=7
case hit_buf s0="px" s1="fb" s2="w" arr=u64(@ptr:s0),u64(0),u64(7),u64(@ptr:s1),u64(1),u64(2),u64(@ptr:s2),u64(2),u64(5) n=3 name="fb" kind=1 expect ret0=2
case hit_any s0="px" s1="fb" s2="w" arr=u64(@ptr:s0),u64(0),u64(7),u64(@ptr:s1),u64(1),u64(2),u64(@ptr:s2),u64(2),u64(5) n=3 name="w" kind=-1 expect ret0=5
case wrong_kind s0="px" s1="fb" s2="w" arr=u64(@ptr:s0),u64(0),u64(7),u64(@ptr:s1),u64(1),u64(2),u64(@ptr:s2),u64(2),u64(5) n=3 name="fb" kind=0 expect ret0=-1
case missing s0="px" s1="fb" s2="w" arr=u64(@ptr:s0),u64(0),u64(7),u64(@ptr:s1),u64(1),u64(2),u64(@ptr:s2),u64(2),u64(5) n=3 name="zz" kind=-1 expect ret0=-1
case empty s0="px" s1="fb" s2="w" arr=zero(24) n=0 name="px" kind=-1 expect ret0=-1
