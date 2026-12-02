# Differential test spec for src/lexer.asm:hex_val
routine hex_val
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg ch u64
compare ret0
case d0     ch='0' expect ret0=0
case d9     ch='9' expect ret0=9
case la     ch='a' expect ret0=10
case lf     ch='f' expect ret0=15
case uA     ch='A' expect ret0=10
case uF     ch='F' expect ret0=15
case slash  ch='/' expect ret0=-1
case colon  ch=':' expect ret0=-1
case lg     ch='g' expect ret0=-1
case uG     ch='G' expect ret0=-1
case nul    ch=0   expect ret0=-1
case high   ch=0xff expect ret0=-1
