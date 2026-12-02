# Differential test spec for src/shader.asm:sh_push_op (7-arg -> 6-arg ShOpBuf*, dynamic grow)
routine w_sh_push_op
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg count u64
arg init_cap u64
arg op_base u64
arg imm32 u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:40]

case no_grow count=3 init_cap=8 op_base=4 imm32=100 out=zero(40) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=3
case grow_once count=5 init_cap=4 op_base=18 imm32=0x1000 out=zero(40) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=5
case grow_multi count=20 init_cap=4 op_base=1 imm32=42 out=zero(40) arena=zero(32768) st=u64(@ptr:arena),u64(@ptr:arena+32768),zero(624) expect ret0=20
