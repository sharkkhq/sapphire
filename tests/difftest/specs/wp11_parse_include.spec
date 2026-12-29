# Differential test spec for src/core.asm:parse_include
routine w_parse_include
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg path cstr
arg out outbuf
aux st struct
pin_state st 2224
compare ret0
compare mem out[0:32]
case missing_file path="/nonexistent/wp11_missing.asm" out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
case bad_modname path="123bad.asm" out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
