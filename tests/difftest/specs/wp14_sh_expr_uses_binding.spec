# Differential test spec for src/shader.asm:sh_expr_uses_binding
routine w_sh_expr_uses_binding
source tests/difftest/fixtures/wp14_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp14_ref_a64.asm

arg src cstr
arg with_al u64
aux arena outbuf
aux st struct
pin_state st
compare ret0

case int_lit src="42" with_al=1 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
case raw_vreg src="v3" with_al=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case alias_hit src="px" with_al=1 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case alias_no_table src="px" with_al=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
case unary_vreg src="-v1" with_al=0 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case bin_rhs_alias src="1 + px" with_al=1 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=1
case bin_const src="1 + 2 * 3" with_al=1 arena=zero(16384) st=u64(@ptr:arena),u64(@ptr:arena+16384),zero(624) expect ret0=0
