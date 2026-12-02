# Differential test spec for src/core_abi.asm:err_pin_alias_conflict
routine err_pin_alias_conflict
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg file cstr
arg line u64
arg pname cstr
aux st struct
pin_state st
compare mem st[16:24]
compare stderr

case basic file="a.asm" line=7 pname="state" st=zero(512)
