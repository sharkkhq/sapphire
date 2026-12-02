# Differential test spec for src/core.asm:parse_data_stmt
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
case bytes_str width=1 src="1, \"hi\", 0\n" is_flt=0 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=1
case cstr_nul width=0 src="\"abc\"\n" is_flt=0 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=1
case qwords width=8 src="10, 20, 30\n" is_flt=0 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=1
case empty_err width=1 src="\n" is_flt=0 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
