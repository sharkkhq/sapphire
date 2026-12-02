# Differential test spec for src/x86_simd.asm:tbl_expect_msz
routine tbl_expect_msz
source tests/difftest/fixtures/wp17_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp17_ref_a64.asm

arg packed u64
arg is256 u64
compare ret0

case def_128       packed=0 is256=0
case def_256       packed=0 is256=1
case def_hsrc_128  packed=0x20000000 is256=0
case def_hsrc_256  packed=0x20000000 is256=1
case msz6_128      packed=0xc00000000 is256=0
case msz6_256      packed=0xc00000000 is256=1
case msz3_4b       packed=0x600000000 is256=0
case msz4_8b_hsrc  packed=0x820000000 is256=1
case msz2_2b_hsrc  packed=0x420000000 is256=1
case msz5_16b      packed=0xa00000000 is256=0
