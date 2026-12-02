# Differential test spec for src/x86_simd.asm:set_mand_pp
routine set_mand_pp
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg es struct
arg pp u64
compare mem es[24:32]

case pp0_none es=zero(128) pp=0
case pp1_66   es=zero(128) pp=1
case pp2_f3   es=zero(128) pp=2
case pp3_f2   es=zero(24),u64(0x10),zero(96) pp=3
