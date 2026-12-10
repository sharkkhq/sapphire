# Differential test spec for streq
# New portable fixture (tests/difftest/fixtures/streq.asm) vs original src/sys.asm:streq

routine streq
source tests/difftest/fixtures/streq.asm
ref_aapcs64 tests/difftest/ref/sys_a64.asm:streq

arg a cstr
arg b cstr
compare ret0

case both_empty     a=""              b=""              expect ret0=1
case empty_vs_a     a=""              b="a"             expect ret0=0
case a_vs_empty     a="a"             b=""              expect ret0=0
case eq_sapphire      a="Sapphire"        b="Sapphire"        expect ret0=1
case diff_case      a="Sapphire"        b="sapphire"        expect ret0=0
case diff_last      a="Sapphire"        b="Kyogrf"        expect ret0=0
case prefix_a       a="Kyo"           b="Sapphire"        expect ret0=0
case prefix_b       a="Sapphire"        b="Kyo"           expect ret0=0
case high_eq        a=hex(80ff01fe)   b=hex(80ff01fe)   expect ret0=1
case high_diff      a=hex(80ff01fe)   b=hex(80ff01ff)   expect ret0=0
case long_eq        a=repeat(0x7a,80) b=repeat(0x7a,80) expect ret0=1

generate count=24 seed=1337 max_len=64
