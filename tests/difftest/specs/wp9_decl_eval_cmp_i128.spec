# Differential test spec for src/core_decl.asm:eval_cmp_i128
routine eval_cmp_i128
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg alo u64
arg ahi u64
arg op u64
arg blo u64
arg bhi u64
compare ret0

case eq_t  alo=5 ahi=0 op=26 blo=5 bhi=0 expect ret0=1
case eq_f  alo=5 ahi=0 op=26 blo=6 bhi=0 expect ret0=0
case neq_t alo=5 ahi=0 op=27 blo=6 bhi=0 expect ret0=1
case lt_neg alo=0xffffffffffffffff ahi=0xffffffffffffffff op=29 blo=0 bhi=0 expect ret0=1
case le_eq alo=10 ahi=1 op=30 blo=10 bhi=1 expect ret0=1
case gt_t  alo=0 ahi=2 op=31 blo=0xffffffffffffffff bhi=1 expect ret0=1
case ge_f  alo=1 ahi=0 op=32 blo=2 bhi=0 expect ret0=0
