# Differential test spec for src/frames.asm:is_portable_save_role
routine is_portable_save_role
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg nm cstr
compare ret0
case lr nm="lr" expect ret0=1
case lr2 nm="lr2" expect ret0=0
case s0 nm="s0" expect ret0=1
case s5 nm="s5" expect ret0=1
case s6 nm="s6" expect ret0=0
case t0 nm="t0" expect ret0=1
case t1 nm="t1" expect ret0=1
case t2 nm="t2" expect ret0=0
case arg0 nm="arg0" expect ret0=1
case arg5 nm="arg5" expect ret0=1
case arg6 nm="arg6" expect ret0=0
case ret0 nm="ret0" expect ret0=1
case ret1 nm="ret1" expect ret0=1
case ret2 nm="ret2" expect ret0=0
case fs0 nm="fs0" expect ret0=0
case empty nm="" expect ret0=0
