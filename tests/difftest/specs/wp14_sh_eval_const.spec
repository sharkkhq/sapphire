# Differential test spec for src/shader.asm:sh_eval_const (8-arg -> ShEvalConstArgs, 3-reg return)
routine w_sh_eval_const
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg with_al u64
arg out outbuf
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]

case int_pos src="123" with_al=1 out=zero(24) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case int_neg src="-7" with_al=0 out=zero(24) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case reject_vreg src="v2" with_al=1 out=zero(24) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
case reject_alias src="px" with_al=1 out=zero(24) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
case bad_syntax src=")" with_al=0 out=zero(24) arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
