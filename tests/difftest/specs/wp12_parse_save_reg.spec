# Differential test spec for src/frames.asm:parse_save_reg
routine w_parse_save_reg
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg arch u64
arg nm cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:16]
case a64_x19 arch=1 nm="x19" out=zero(16) st=zero(1024) expect ret0=19
case a64_x30 arch=1 nm="x30" out=zero(16) st=zero(1024) expect ret0=30
case a64_x31 arch=1 nm="x31" out=zero(16) st=zero(1024) expect ret0=-1
case a64_d8 arch=1 nm="d8" out=zero(16) st=zero(1024) expect ret0=8
case a64_bad arch=1 nm="foo" out=zero(16) st=zero(1024) expect ret0=-1
case x64_rbx arch=0 nm="rbx" out=zero(16) st=zero(1024) expect ret0=3
case x64_rsp arch=0 nm="rsp" out=zero(16) st=zero(1024) expect ret0=-1
case x64_r15 arch=0 nm="r15" out=zero(16) st=zero(1024) expect ret0=15
case x64_xmm6 arch=0 nm="xmm6" out=zero(16) st=zero(1024) expect ret0=6
case x64_bad arch=0 nm="eax" out=zero(16) st=zero(1024) expect ret0=-1
