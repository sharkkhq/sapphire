# Differential test spec for src/core_decl.asm:parse_enum_decl (8-arg param record + 128-bit carry)
routine w_parse_enum_decl
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:80]

case basic   src="E\nA\nB = 10\nC\nend\n"                          out=zero(80) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(424) expect ret0=4
case carry   src="W\nX = 0xffffffffffffffff\nY\nend\n"             out=zero(80) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(424) expect ret0=3
case bad_hdr src="struct\nend\n"                                   out=zero(80) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(424) expect ret0=0
