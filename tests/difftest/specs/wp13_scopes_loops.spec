# Differential test spec for src/ext.asm:ext_push_scope/pop_scope/push_loop/pop_loop
routine w_scopes_loops
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg out outbuf
compare ret0
compare mem out[0:48]
case basic out=zero(48) expect ret0=0
