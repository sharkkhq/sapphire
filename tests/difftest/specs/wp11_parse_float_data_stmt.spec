# Differential test spec for src/core.asm:parse_float_data_stmt
routine w_parse_data_src
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg width u64
arg src cstr
arg is_flt u64
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:32]
case f32_vals width=4 src="1.5, -2.0, inf, -nan, 3\n" is_flt=1 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=1
case f64_vals width=8 src="-0.0, 3.14159, -inf, nan\n" is_flt=1 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=1
case f32_empty_err width=4 src="\n" is_flt=1 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
