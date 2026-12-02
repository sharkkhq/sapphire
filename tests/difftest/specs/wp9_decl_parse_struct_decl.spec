# Differential test spec for src/core_decl.asm:parse_struct_decl (8-arg param record)
routine w_parse_struct_decl
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:64]

# st[80]=DIAG_QUIET=1, st[96]=ST_COLLECT_ADV=1
case packed   src="P\na: u8\nb: u32\nend\n"                        out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(8),u64(1),zero(408) expect ret0=4
case layout_c src="C, layout=c\na: u8\nb: u32\nc: u8\nend\n"       out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(8),u64(0),zero(408) expect ret0=5
case pad_al   src="Q\na: u8\nalign 8\nb: u16[3]\npad 2\nend\n"     out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(8),u64(0),zero(408) expect ret0=4
case bad_hdr  src="struct\nend\n"                                  out=zero(64) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(64),u64(1),zero(8),u64(0),zero(408) expect ret0=0
