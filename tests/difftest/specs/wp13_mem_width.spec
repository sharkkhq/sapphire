# Differential test spec for src/ext.asm:ext_mem_width
routine ext_mem_width
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg nm cstr
compare ret0
compare ret1
case m8 nm="mem8" expect ret0=1 expect ret1=0
case m16 nm="mem16" expect ret0=2 expect ret1=0
case m32 nm="mem32" expect ret0=4 expect ret1=0
case m64 nm="mem64" expect ret0=8 expect ret1=0
case sm8 nm="smem8" expect ret0=1 expect ret1=1
case sm16 nm="smem16" expect ret0=2 expect ret1=1
case sm32 nm="smem32" expect ret0=4 expect ret1=1
case sm64 nm="smem64" expect ret0=0 expect ret1=0
case other nm="foo" expect ret0=0 expect ret1=0
