# Differential test spec for src/x86_simd.asm:set_vex
routine set_vex
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg es struct
arg map u64
arg pp u64
arg vl u64
arg vw u64
arg vv u64
compare mem es[32:40]

case vex128_0f     es=zero(128) map=1 pp=0 vl=0 vw=0 vv=0
case vex256_66_38  es=zero(128) map=2 pp=1 vl=1 vw=0 vv=7
case vex256_f3_3a  es=zero(128) map=3 pp=2 vl=1 vw=1 vv=15
case vex_mask_hi   es=zero(32),u64(0x0f),zero(88) map=0xff pp=0xff vl=0xff vw=0xff vv=0xff
