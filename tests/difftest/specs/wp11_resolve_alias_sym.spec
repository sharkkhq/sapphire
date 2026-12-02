# Differential test spec for src/core.asm:resolve_alias_sym
# slot = FNV-1a("alpha", mod 0) & core.SYM_HT_MASK; recompute if SYM_HT_CAP changes
routine w_resolve_alias_sym
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg sid u64
arg slot u64
arg val u64
aux s_tgt cstr
aux syms struct
aux st struct
pin_state st
compare ret0
case non_alias sid=0 slot=0 val=0 s_tgt="alpha" syms=u64(0),u64(@ptr:s_tgt),u64(0),zero(104) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=0
case chain_1hop sid=1 slot=187201 val=1 s_tgt="alpha" syms=u64(0),u64(@ptr:s_tgt),u64(0),zero(104),u64(5),u64(0),u64(0),zero(32),u64(0),zero(16),u64(@ptr:s_tgt),zero(40) st=zero(104),u64(@ptr:syms),zero(888) expect ret0=0
