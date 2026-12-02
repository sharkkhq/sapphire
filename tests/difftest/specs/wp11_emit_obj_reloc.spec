# Differential test spec for src/core.asm:emit_obj_reloc
routine emit_obj_reloc
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg offset u64
arg r_type u64
arg sym_idx u64
arg addend u64
aux rels struct
aux regs struct
aux st struct
pin_state st
compare mem regs[160:168]
compare mem rels[0:64]
case raw_noop offset=16 r_type=2 sym_idx=5 addend=8 rels=zero(64) regs=zero(152),u64(@ptr:rels),u64(0),zero(64) st=zero(344),u64(@ptr:regs),zero(96),u64(0),u64(0),zero(536)
case obj_append offset=32 r_type=275 sym_idx=7 addend=-4 rels=zero(64) regs=zero(152),u64(@ptr:rels),u64(1),zero(64) st=zero(344),u64(@ptr:regs),zero(96),u64(1),u64(0),zero(536)
