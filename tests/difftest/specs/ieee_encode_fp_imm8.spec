# Differential test spec for src/ieee.asm:encode_fp_imm8
routine encode_fp_imm8
source tests/difftest/fixtures/wp2_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp2_ref_a64.asm

arg fbits u64
compare ret0
compare ret1
case one_pos   fbits=0x3ff0000000000000 expect ret0=1 expect ret1=0x70
case two_pos   fbits=0x4000000000000000 expect ret0=1 expect ret1=0x00
case neg_1_5   fbits=0xbff8000000000000 expect ret0=1 expect ret1=0xf8
case max_31    fbits=0x403f000000000000 expect ret0=1 expect ret1=0x3f
case min_0125  fbits=0x3fc0000000000000 expect ret0=1 expect ret1=0x40
case bad_zero  fbits=0x0000000000000000 expect ret0=0 expect ret1=0
case bad_frac  fbits=0x3ff0000000000001 expect ret0=0 expect ret1=0
case bad_hi    fbits=0x4040000000000000 expect ret0=0 expect ret1=0
case bad_lo    fbits=0x3fb0000000000000 expect ret0=0 expect ret1=0
