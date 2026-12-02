# Differential test spec for src/core_decl.asm:eval_const_cond
routine w_eval_const_cond
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg src cstr
aux arena outbuf
aux st struct
pin_state st
compare ret0

case truthy  src="42"      arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=1
case falsy   src="0"       arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=0
case cmp_gt  src="10 > 3"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=1
case cmp_lt  src="10 < 3"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=0
case cmp_eq  src="5 == 5"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=1
case cmp_neg src="-5 < 2"  arena=zero(4096) st=u64(@ptr:arena),u64(@ptr:arena+4096),zero(64),u64(1),zero(424) expect ret0=1
