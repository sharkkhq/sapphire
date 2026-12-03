# Differential test spec for src/ext.asm:ext_fmt_phys_reg
routine w_fmt_phys_reg
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg dst outbuf
arg arch u64
arg rnum u64
aux st struct
pin_state st
compare ret0
compare mem dst[0:16]
case a64_0 dst=zero(16) arch=1 rnum=0 st=zero(1024) expect ret0=2
case a64_9 dst=zero(16) arch=1 rnum=9 st=zero(1024) expect ret0=2
case a64_10 dst=zero(16) arch=1 rnum=10 st=zero(1024) expect ret0=3
case a64_19 dst=zero(16) arch=1 rnum=19 st=zero(1024) expect ret0=3
case a64_28 dst=zero(16) arch=1 rnum=28 st=zero(1024) expect ret0=3
case a64_30 dst=zero(16) arch=1 rnum=30 st=zero(1024) expect ret0=3
case x64_0 dst=zero(16) arch=0 rnum=0 st=zero(1024) expect ret0=3
case x64_7 dst=zero(16) arch=0 rnum=7 st=zero(1024) expect ret0=3
case x64_8 dst=zero(16) arch=0 rnum=8 st=zero(1024) expect ret0=2
case x64_15 dst=zero(16) arch=0 rnum=15 st=zero(1024) expect ret0=3
