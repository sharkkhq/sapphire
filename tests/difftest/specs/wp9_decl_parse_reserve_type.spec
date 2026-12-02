# Differential test spec for src/core_decl.asm:parse_reserve_type (3-reg return)
routine w_parse_reserve_type
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]

case prim     src="u64"     out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=1
case prim_arr src="u32[4]"  out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=1
case bad_arr  src="u8[0]"   out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
case bad_type src="NoType"  out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
