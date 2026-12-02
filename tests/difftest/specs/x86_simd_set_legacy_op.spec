# Differential test spec for src/x86_simd.asm:set_legacy_op
routine set_legacy_op
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg es struct
arg map u64
arg op u64
compare mem es[40:56]

case map1_58 es=zero(128) map=1 op=0x58
case map2_00 es=zero(128) map=2 op=0x00
case map3_44 es=zero(128) map=3 op=0x44
case map1_ae es=zero(128) map=1 op=0xae
