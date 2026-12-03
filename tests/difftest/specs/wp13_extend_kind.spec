# Differential test spec for src/ext.asm:ext_extend_kind
routine ext_extend_kind
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg nm cstr
compare ret0
compare ret1
case s8 nm="sext8" expect ret0=8 expect ret1=1
case s16 nm="sext16" expect ret0=16 expect ret1=1
case s32 nm="sext32" expect ret0=32 expect ret1=1
case z8 nm="zext8" expect ret0=8 expect ret1=0
case z16 nm="zext16" expect ret0=16 expect ret1=0
case z32 nm="zext32" expect ret0=0 expect ret1=0
case other nm="mov" expect ret0=0 expect ret1=0
