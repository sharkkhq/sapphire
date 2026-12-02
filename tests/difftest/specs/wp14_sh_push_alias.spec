# Differential test spec for src/shader.asm:sh_push_alias (ShAliasBuf*, dynamic grow)
routine w_sh_push_alias
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg count u64
arg init_cap u64
arg kind u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:32]

case no_grow count=2 init_cap=4 kind=0 out=zero(32) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=2
case grow_once count=5 init_cap=4 kind=1 out=zero(32) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=5
case grow_multi count=17 init_cap=2 kind=2 out=zero(32) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=17
