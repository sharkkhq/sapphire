# Differential test spec for src/frames.asm:format_tok_span
routine w_format_tok_span
source tests/difftest/fixtures/wp12/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp12/ref_a64.asm

arg src cstr
arg cap u64
arg out outbuf
aux st struct
pin_state st
compare ret0
compare mem out[0:64]
case simple src="foo" cap=64 out=zero(64) st=zero(1024) expect ret0=1
case expr src="(mod.sym + 16) << 2" cap=64 out=zero(64) st=zero(1024) expect ret0=1
case ops src="$ - ~1 & 2 ^ 3 | 4 >> 1 * 5" cap=64 out=zero(64) st=zero(1024) expect ret0=1
case empty src="" cap=64 out=zero(64) st=zero(1024) expect ret0=0
case small_cap src="a + b + c + d" cap=20 out=zero(64) st=zero(1024) expect ret0=0
case bad_tok src="a, b" cap=64 out=zero(64) st=zero(1024) expect ret0=0
