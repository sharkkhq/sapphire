# Differential test spec for src/ext.asm:ext_compound_to_binop
routine ext_compound_to_binop
source tests/difftest/fixtures/wp13/portable.asm
ref_aapcs64 tests/difftest/fixtures/wp13/ref_a64.asm

arg tk u64
compare ret0
case tok_0 tk=0
case tok_10 tk=10
case tok_20 tk=20
case tok_30 tk=30
case tok_31 tk=31
case tok_32 tk=32
case tok_33 tk=33
case tok_34 tk=34
case tok_35 tk=35
case tok_36 tk=36
case tok_37 tk=37
case tok_38 tk=38
case tok_39 tk=39
case tok_40 tk=40
case tok_41 tk=41
case tok_42 tk=42
case tok_43 tk=43
case tok_44 tk=44
case tok_45 tk=45
case tok_99 tk=99 expect ret0=0
