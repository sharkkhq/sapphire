# Differential test spec for src/ieee.asm:u64_to_fp_bits
routine u64_to_fp_bits
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg val u64
arg is_f32 u64
arg sign u64
compare ret0
case z_pos64   val=0                  is_f32=0 sign=0 expect ret0=0x0000000000000000
case z_neg64   val=0                  is_f32=0 sign=1 expect ret0=0x8000000000000000
case z_neg32   val=0                  is_f32=1 sign=1 expect ret0=0x80000000
case one_f64   val=1                  is_f32=0 sign=0 expect ret0=0x3ff0000000000000
case neg42_f32 val=42                 is_f32=1 sign=1 expect ret0=0xc2280000
case max64_f64 val=0xffffffffffffffff is_f32=0 sign=0 expect ret0=0x43f0000000000000
case max64_f32 val=0xffffffffffffffff is_f32=1 sign=0 expect ret0=0x5f800000
case tie_even  val=0x0020000000000001 is_f32=0 sign=0
case tie_odd   val=0x0020000000000003 is_f32=0 sign=0
case tie32_ev  val=0x01000001         is_f32=1 sign=0
case tie32_od  val=0x01000003         is_f32=1 sign=0
