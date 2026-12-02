# Differential test spec for src/core_decl.asm:record_assert (8-arg param record) & validate_asserts
routine w_record_and_validate_assert
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg lhs u64
arg op u64
arg rhs u64
arg nodol u64
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare ret1

# st[80]=DIAG_QUIET=1, st[240]=ST_ACT_REG=-1
case pass_truthy lhs=1 op=0  rhs=0 nodol=0 arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0 expect ret1=0
case fail_falsy  lhs=0 op=0  rhs=0 nodol=1 arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=1 expect ret1=0xffffffffffffffff
case pass_cmp    lhs=5 op=26 rhs=5 nodol=0 arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=0 expect ret1=0
case fail_cmp    lhs=5 op=29 rhs=3 nodol=0 arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(152),u64(-1),zero(264) expect ret0=1 expect ret1=0
