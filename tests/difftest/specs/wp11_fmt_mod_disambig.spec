# Differential test spec for src/core.asm:fmt_mod_disambig
routine w_fmt_mod_disambig
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg base cstr
arg num u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:32]
case num2 base="util" num=2 out=zero(32) arena=zero(256) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(984) expect ret0=6
case num1024 base="mod" num=1024 out=zero(32) arena=zero(256) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(984) expect ret0=8
case num0 base="x" num=0 out=zero(32) arena=zero(256) st=u64(@ptr:arena),u64(@ptr:arena+256),zero(984) expect ret0=3
