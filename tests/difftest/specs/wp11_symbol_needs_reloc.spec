# Differential test spec for src/core.asm:symbol_needs_reloc
routine symbol_needs_reloc
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg sid u64
arg is_pc u64
aux syms struct
aux st struct
pin_state st
compare ret0
# Symbol(128B): +0 kind (4=EXTERN, 0=LABEL), +104 reg_idx, +112 obj_meta (bit0=exported, bit3=hidden)
case raw_fmt sid=0 is_pc=1 syms=u64(4),zero(120) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(0),u64(0),zero(536) expect ret0=0
case extern_sym sid=0 is_pc=1 syms=u64(4),zero(120) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=1
case abs_reloc sid=0 is_pc=0 syms=u64(0),zero(96),u64(0),u64(0),zero(8) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=1
case same_reg_local sid=0 is_pc=1 syms=u64(0),zero(96),u64(0),u64(0),zero(8) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=0
case same_reg_exp sid=0 is_pc=1 syms=u64(0),zero(96),u64(0),u64(1),zero(8) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=1
case same_reg_hidden sid=0 is_pc=1 syms=u64(0),zero(96),u64(0),u64(9),zero(8) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=0
case diff_reg sid=0 is_pc=1 syms=u64(0),zero(96),u64(1),u64(0),zero(8) st=zero(104),u64(@ptr:syms),u64(1),zero(328),u64(1),u64(0),zero(536) expect ret0=1
