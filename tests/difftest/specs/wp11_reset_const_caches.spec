# Differential test spec for src/core.asm:reset_const_caches
routine reset_const_caches
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

aux syms struct
aux st struct
pin_state st
compare mem syms[72:80]
compare mem syms[200:208]
# Symbol(128B): +0 kind (3=CONST, 0=LABEL), +72 eval_st
case clears_const_only syms=u64(3),zero(64),u64(2),zero(56),u64(0),zero(64),u64(2),zero(56) st=zero(104),u64(@ptr:syms),u64(2),zero(880)
