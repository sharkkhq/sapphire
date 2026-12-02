# Differential test spec for src/shader.asm:resolve_vreg
routine resolve_vreg
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg arr struct
arg n u64
arg name cstr
aux s0 cstr
aux s1 cstr
compare ret0

case raw_v3 s0="px" s1="fb" arr=u64(@ptr:s0),u64(0),u64(9),u64(@ptr:s1),u64(1),u64(0) n=2 name="v3" expect ret0=3
case alias_px s0="px" s1="fb" arr=u64(@ptr:s0),u64(0),u64(9),u64(@ptr:s1),u64(1),u64(0) n=2 name="px" expect ret0=9
case buf_not_vreg s0="px" s1="fb" arr=u64(@ptr:s0),u64(0),u64(9),u64(@ptr:s1),u64(1),u64(0) n=2 name="fb" expect ret0=-1
case unknown s0="px" s1="fb" arr=u64(@ptr:s0),u64(0),u64(9),u64(@ptr:s1),u64(1),u64(0) n=2 name="nope" expect ret0=-1
