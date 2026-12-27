# Differential test spec for src/core.asm:parse_include_ex
routine w_parse_include_ex
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg path cstr
arg alias cstr
arg is_once u64
arg is_imp u64
arg out outbuf
aux st struct
pin_state st 2208
compare ret0
compare mem out[0:32]
case bad_alias path="ok.asm" alias="bits" is_once=1 is_imp=1 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
case missing_with_alias path="/nonexistent/wp11_ex.asm" alias="my_mod" is_once=1 is_imp=0 out=zero(32) st=zero(16),u64(1),zero(560),u64(1),zero(408) expect ret0=0
