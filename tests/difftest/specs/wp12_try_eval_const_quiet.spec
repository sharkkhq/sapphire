# Differential test spec for src/frames.asm:try_eval_const_quiet
routine w_try_eval_const_quiet
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg src cstr
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:24]
case const_int src="42" out=zero(24) st=zero(1024) expect ret0=1
case const_expr src="(1 << 20) + 0x1234" out=zero(24) st=zero(1024) expect ret0=1
case neg_expr src="-16" out=zero(24) st=zero(1024) expect ret0=1
case unres_sym src="fwd_label + 4" out=zero(24) st=zero(1024) expect ret0=0
