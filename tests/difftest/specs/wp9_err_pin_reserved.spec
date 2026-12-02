# Differential test spec for src/core_abi.asm:err_pin_reserved
routine w_err_pin_reserved
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg file cstr
arg line u64
arg rnum u64
arg role cstr
arg pname cstr
aux st struct
pin_state st
compare mem st[16:24]
compare stderr

case with_role file="a.asm" line=5  rnum=15 role="s5" pname="state" st=zero(192),u64(1),zero(312)
case no_role   file="b.asm" line=10 rnum=28 role=""   pname="state" st=zero(192),u64(3),zero(312)
