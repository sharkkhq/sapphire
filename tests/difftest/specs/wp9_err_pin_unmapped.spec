# Differential test spec for src/core_abi.asm:err_pin_unmapped
routine err_pin_unmapped
source tests/difftest/fixtures/wp9_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp9_ref_a64.asm

arg file cstr
arg line u64
arg pname cstr
aux st struct
pin_state st
compare mem st[16:24]
compare stderr

# st[80] = ST_DIAG_QUIET (0 = print to stderr), st[192] = ST_ABI
case sysv file="foo.asm" line=12 pname="state" st=zero(192),u64(1),zero(312)
case a64  file="bar.asm" line=99 pname="ctx"   st=zero(192),u64(3),zero(312)
