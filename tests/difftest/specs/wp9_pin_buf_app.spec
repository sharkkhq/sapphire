# Differential test spec for src/core_abi.asm:pin_buf_app
routine w_pin_buf_app
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg cur outbuf
arg cap u64
arg src cstr
compare ret0
compare mem cur[0:16]

case normal cur=zero(16) cap=15 src="hello"    expect ret0=5
case trunc  cur=zero(16) cap=4  src="abcdefgh" expect ret0=4
case empty  cur=zero(16) cap=15 src=""         expect ret0=0
