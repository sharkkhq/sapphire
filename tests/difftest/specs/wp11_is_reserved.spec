# Differential test spec for src/core.asm:is_reserved
routine is_reserved
source tests/difftest/fixtures/wp11/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp11/ref_a64.asm

arg name cstr
aux st struct
pin_state st
compare ret0
case dir_org name="org" st=zero(16),u64(1),zero(976) expect ret0=1
case a64_reg name="x0" st=zero(16),u64(1),zero(976) expect ret0=1
case x86_reg name="rax" st=zero(16),u64(0),zero(976) expect ret0=1
case user_sym name="foo_bar" st=zero(16),u64(1),zero(976) expect ret0=0
