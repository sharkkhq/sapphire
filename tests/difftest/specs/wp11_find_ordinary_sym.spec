# Differential test spec for src/core.asm:find_ordinary_sym
# slot = FNV-1a("alpha", mod 0) & core.SYM_HT_MASK; recompute if SYM_HT_CAP changes
routine w_find_ordinary_sym
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg mod u64
arg name cstr
arg slot u64
arg val u64
aux s_alpha cstr
aux syms struct
aux st struct
pin_state st
compare ret0
case hit mod=0 name="alpha" slot=187201 val=1 s_alpha="alpha" syms=u64(0),u64(@ptr:s_alpha),u64(0),zero(104) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=0
case miss_mod mod=1 name="alpha" slot=187201 val=1 s_alpha="alpha" syms=u64(0),u64(@ptr:s_alpha),u64(0),zero(104) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=-1
case miss_empty mod=0 name="beta" slot=0 val=0 s_alpha="alpha" syms=u64(0),u64(@ptr:s_alpha),u64(0),zero(104) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=-1
