# Differential test spec for src/core_decl.asm:is_cmp_op
routine is_cmp_op
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg kind u64
compare ret0

# TOK_EQEQ=26, TOK_NEQ=27, TOK_LT=29, TOK_LE=30, TOK_GT=31, TOK_GE=32
case eqeq  kind=26 expect ret0=1
case neq   kind=27 expect ret0=1
case lt    kind=29 expect ret0=1
case le    kind=30 expect ret0=1
case gt    kind=31 expect ret0=1
case ge    kind=32 expect ret0=1
case at    kind=28 expect ret0=0
case ident kind=2  expect ret0=0
