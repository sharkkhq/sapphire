# Differential test spec for src/core_decl.asm:add_const_int (8-arg param record)
routine w_add_const_int
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg name cstr
arg lo u64
arg hi u64
aux arena outbuf
aux st struct
pin_state st
compare ret0
compare ret1

case ok name="FOO.BAR" lo=123 hi=0 arena=zero(8192) st=u64(@ptr:arena),u64(@ptr:arena+8192),zero(64),u64(1),zero(424) expect ret0=1 expect ret1=0
