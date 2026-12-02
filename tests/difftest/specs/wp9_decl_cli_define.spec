# Differential test spec for src/core_decl.asm:add_cli_define & find_cli_define
routine w_find_cli_define
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg spec cstr
arg query cstr
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]

case flag_hit  spec="FOO"       query="FOO" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=1
case val_pos   spec="BAR=42"    query="BAR" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=1
case val_neg   spec="NEG=-7"    query="NEG" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=1
case miss      spec="FOO=1"     query="BAZ" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
case bad_ident spec="123=1"     query="123" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
case reserved  spec="struct=1"  query="struct" out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
case bad_val   spec="X=abc"     query="X"   out=zero(24) arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(496) expect ret0=0
