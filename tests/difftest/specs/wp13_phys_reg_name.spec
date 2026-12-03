# Differential test spec for src/ext.asm:ext_phys_reg_name
routine w_phys_reg_name
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg dst outbuf
arg arch u64
arg rnum u64
arg is32 u64
aux st struct
pin_state st
compare ret0
compare mem dst[0:16]
case a64_x0 dst=zero(16) arch=1 rnum=0 is32=0 st=zero(1024) expect ret0=2
case a64_w0 dst=zero(16) arch=1 rnum=0 is32=1 st=zero(1024) expect ret0=2
case a64_x28 dst=zero(16) arch=1 rnum=28 is32=0 st=zero(1024) expect ret0=3
case a64_w28 dst=zero(16) arch=1 rnum=28 is32=1 st=zero(1024) expect ret0=3
case a64_oob dst=zero(16) arch=1 rnum=99 is32=0 st=zero(1024) expect ret0=2
case x64_rax dst=zero(16) arch=0 rnum=0 is32=0 st=zero(1024) expect ret0=3
case x64_eax dst=zero(16) arch=0 rnum=0 is32=1 st=zero(1024) expect ret0=3
case x64_r15 dst=zero(16) arch=0 rnum=15 is32=0 st=zero(1024) expect ret0=3
case x64_r15d dst=zero(16) arch=0 rnum=15 is32=1 st=zero(1024) expect ret0=4
