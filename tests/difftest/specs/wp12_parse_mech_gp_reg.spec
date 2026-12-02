# Differential test spec for src/frames.asm:parse_mech_gp_reg
routine w_parse_mech_gp_reg
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg arch u64
arg nm cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]
case a64_x0 arch=1 nm="x0" out=zero(24) st=zero(1024) expect ret0=1
case a64_x30 arch=1 nm="x30" out=zero(24) st=zero(1024) expect ret0=1
case a64_x31 arch=1 nm="x31" out=zero(24) st=zero(1024) expect ret0=0
case a64_w9 arch=1 nm="w9" out=zero(24) st=zero(1024) expect ret0=1
case a64_w09 arch=1 nm="w09" out=zero(24) st=zero(1024) expect ret0=0
case a64_v0 arch=1 nm="v0" out=zero(24) st=zero(1024) expect ret0=0
case x64_rax arch=0 nm="rax" out=zero(24) st=zero(1024) expect ret0=1
case x64_r15 arch=0 nm="r15" out=zero(24) st=zero(1024) expect ret0=1
case x64_eax arch=0 nm="eax" out=zero(24) st=zero(1024) expect ret0=1
case x64_r15d arch=0 nm="r15d" out=zero(24) st=zero(1024) expect ret0=1
case x64_xmm0 arch=0 nm="xmm0" out=zero(24) st=zero(1024) expect ret0=0
