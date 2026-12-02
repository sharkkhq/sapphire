# Differential test spec for src/expr.asm:parse_reloc_op
routine parse_reloc_op
source tests/difftest/fixtures/wp3_portable.asm
ref_aapcs64 tests/difftest/fixtures/wp3_ref_a64.asm

arg name cstr
compare ret0

case lo12        name="lo12"        expect ret0=1
case got         name="got"         expect ret0=2
case got_lo12    name="got_lo12"    expect ret0=3
case tprel_hi12  name="tprel_hi12"  expect ret0=4
case tprel_lo12  name="tprel_lo12"  expect ret0=5
case gotpcrel    name="gotpcrel"    expect ret0=6
case plt         name="plt"         expect ret0=7
case tpoff       name="tpoff"       expect ret0=8
case upper_lo12  name="LO12"        expect ret0=1
case mixed_got   name="GoT_Lo12"    expect ret0=3
case upper_plt   name="PLT"         expect ret0=7
case empty       name=""            expect ret0=0
case unknown     name="hi12"        expect ret0=0
case prefix_only name="got_lo1"     expect ret0=0
