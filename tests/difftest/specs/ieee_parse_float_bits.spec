# Differential test spec for src/ieee.asm:parse_float_bits
routine parse_float_bits
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg s cstr
arg is_f32 u64
compare ret0
compare ret1
case f64_zero      s="0.0"                      is_f32=0 expect ret0=0x0000000000000000 expect ret1=1
case f64_neg_zero  s="-0.0"                     is_f32=0 expect ret0=0x8000000000000000 expect ret1=1
case f64_one       s="1.0"                      is_f32=0 expect ret0=0x3ff0000000000000 expect ret1=1
case f64_tenth     s="0.1"                      is_f32=0 expect ret0=0x3fb999999999999a expect ret1=1
case f64_pi        s="3.14159265358979323846"   is_f32=0 expect ret0=0x400921fb54442d18 expect ret1=1
case f64_submin    s="4.9406564584124654e-324"  is_f32=0 expect ret0=0x0000000000000001 expect ret1=1
case f64_max       s="1.7976931348623157e+308"  is_f32=0 expect ret0=0x7fefffffffffffff expect ret1=1
case f64_ovf       s="1e400"                    is_f32=0 expect ret0=0x7ff0000000000000 expect ret1=1
case f64_udf       s="-1e-400"                  is_f32=0 expect ret0=0x8000000000000000 expect ret1=1
case f64_hex       s="0x1.8p+1"                 is_f32=0 expect ret0=0x4008000000000000 expect ret1=1
case f64_hex_max   s="0x1.fffffffffffffp+1023"  is_f32=0 expect ret0=0x7fefffffffffffff expect ret1=1
case f32_neg15     s="-1.5"                     is_f32=1 expect ret0=0xbfc00000         expect ret1=1
case f32_submin    s="1.401298464e-45"          is_f32=1 expect ret0=0x00000001         expect ret1=1
case f32_hex_neg   s="-0x1.fffffep+127"         is_f32=1 expect ret0=0xff7fffff         expect ret1=1
case bad_empty     s=""                         is_f32=0 expect ret0=0                  expect ret1=0
case bad_dot2      s="1.2.3"                    is_f32=0 expect ret0=0                  expect ret1=0
case bad_exp       s="1.0e"                     is_f32=0 expect ret0=0                  expect ret1=0
case bad_hex       s="0x1.5"                    is_f32=0 expect ret0=0                  expect ret1=0
