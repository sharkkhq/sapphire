# Differential test spec for src/frames.asm:parse_a64_dreg
routine parse_a64_dreg
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg nm cstr
compare ret0
case d0 nm="d0" expect ret0=0
case d8 nm="d8" expect ret0=8
case d31 nm="d31" expect ret0=31
case D15 nm="D15" expect ret0=15
case d32 nm="d32" expect ret0=-1
case d00 nm="d00" expect ret0=-1
case d01 nm="d01" expect ret0=-1
case x0 nm="x0" expect ret0=-1
case empty nm="" expect ret0=-1
case d_only nm="d" expect ret0=-1
