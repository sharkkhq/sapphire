# Differential test spec for strlen
# Portable fixture vs original src/sys.asm:strlen (reference mode)

routine strlen
source tests/fixtures/portable/strlen.asm
ref_aapcs64 tests/difftest/ref/sys_a64.asm:strlen

arg s cstr
compare ret0

case empty          s=""                       expect ret0=0
case single_char    s="A"                      expect ret0=1
case sapphire         s="Sapphire"                 expect ret0=8
case high_bytes     s=hex(8061ff62)            expect ret0=4
case all_0xff       s=repeat(0xff,17)          expect ret0=17
case long_255       s=repeat(0x41,255)         expect ret0=255
case embedded_nul   s="abc\0def"               expect ret0=3

generate count=24 seed=42 max_len=96
