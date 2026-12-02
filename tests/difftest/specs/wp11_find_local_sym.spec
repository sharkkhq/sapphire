# Differential test spec for src/core.asm:find_local_sym
routine w_find_local_sym
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg par u64
arg name cstr
arg slot u64
arg val u64
aux s_lp cstr
aux syms struct
aux st struct
pin_state st
compare ret0
case hit par=5 name=".loop" slot=43320 val=1 s_lp=".loop" syms=u64(1),u64(@ptr:s_lp),u64(0),u64(5),zero(96) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=0
case miss_par par=6 name=".loop" slot=43320 val=1 s_lp=".loop" syms=u64(1),u64(@ptr:s_lp),u64(0),u64(5),zero(96) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=-1
