# Differential test spec for src/ext.asm:ext_buf_app
routine w_buf_app
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg dst outbuf
arg cap u64
arg s1 cstr
arg s2 cstr
compare ret0
compare mem dst[0:32]
case basic dst=zero(32) cap=31 s1="abi." s2="arg0" expect ret0=8
case trunc dst=zero(32) cap=5 s1="hello" s2="world" expect ret0=5
case empty1 dst=zero(32) cap=31 s1="" s2=":32" expect ret0=3
case empty_both dst=zero(32) cap=31 s1="" s2="" expect ret0=0
case zero_cap dst=zero(32) cap=0 s1="abc" s2="def" expect ret0=0
