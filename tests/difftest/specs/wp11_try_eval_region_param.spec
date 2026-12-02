# Differential test spec for src/core.asm:try_eval_region_param
routine w_try_eval_region_param
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg ex struct
arg out outbuf
aux s_p cstr
aux def_ex struct
aux rps struct
aux regs struct
aux st struct
pin_state st
compare ret0
compare mem out[0:40]
case not_sym ex=u64(0),zero(56) out=zero(40) s_p="N" def_ex=zero(64) rps=zero(56) regs=zero(224) st=zero(344),u64(@ptr:regs),zero(240),u64(0),zero(400) expect ret0=0
case hit_default ex=u64(2),zero(32),u64(@ptr:s_p),zero(16) out=zero(40) s_p="N" def_ex=u64(0),u64(1),u64(99),u64(0),zero(32) rps=u64(@ptr:s_p),u64(@ptr:def_ex),zero(16),u64(1),zero(16) regs=zero(192),u64(@ptr:rps),u64(1),zero(16) st=zero(344),u64(@ptr:regs),zero(240),u64(0),zero(400) expect ret0=1
